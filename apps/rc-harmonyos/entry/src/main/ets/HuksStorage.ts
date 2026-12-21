import { util } from '@kit.ArkTS';
import { fileIo } from '@kit.CoreFileKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { huks } from '@kit.UniversalKeystoreKit';

// Binary format: version || 96-bit nonce || ciphertext || 128-bit GCM tag.
// The alias (including the format version and purpose) is also authenticated.
const VERSION = 1;
const NONCE_SIZE = 12;
const TAG_SIZE = 16;
const HEADER_SIZE = 1 + NONCE_SIZE;
const MAX_PAYLOAD = 32 * 1024;
// Only an explicit first-write intent may resume key generation. A truncated
// record, including an empty temporary file, is not a fresh install.
const FIRST_WRITE = new Uint8Array([0x52, 0x43, 0x00]);
const ENCRYPT = huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT;
const DECRYPT = huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT;

export async function randomBytes(length: number): Promise<Uint8Array> {
  const bytes = (await cryptoFramework.createRandom().generateRandom(length)).data;
  if (bytes.length !== length) throw new Error('Secure random source unavailable');
  return bytes;
}

export function encodeText(text: string): Uint8Array {
  return util.TextEncoder.create('utf-8').encodeInto(text);
}

export function decodeText(bytes: Uint8Array): string {
  return util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(bytes);
}

export function sameBytes(a: Uint8Array, b: Uint8Array): boolean {
  return a.length === b.length && a.every((byte: number, i: number) => byte === b[i]);
}

export async function readBytes(path: string, limit: number): Promise<Uint8Array> {
  const file = await fileIo.open(path, fileIo.OpenMode.READ_ONLY | fileIo.OpenMode.NOFOLLOW);
  try {
    const stat = await fileIo.stat(file.fd);
    if (!stat.isFile() || stat.size <= 0 || stat.size > limit) throw new Error('Invalid protected file size');
    const buffer = new ArrayBuffer(stat.size);
    if (await fileIo.read(file.fd, buffer) !== stat.size) throw new Error('Incomplete protected file');
    return new Uint8Array(buffer);
  } finally {
    await fileIo.close(file);
  }
}

async function syncDirectory(dir: string): Promise<void> {
  const file = await fileIo.open(dir, fileIo.OpenMode.READ_ONLY | fileIo.OpenMode.DIR);
  try {
    await fileIo.fsync(file.fd);
  } finally {
    await fileIo.close(file);
  }
}

async function stage(path: string, bytes: Uint8Array): Promise<void> {
  const file = await fileIo.open(path, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE |
    fileIo.OpenMode.TRUNC | fileIo.OpenMode.NOFOLLOW);
  try {
    if (await fileIo.write(file.fd, bytes.buffer) !== bytes.length) {
      throw new Error('Incomplete protected write');
    }
    await fileIo.fsync(file.fd);
  } finally {
    await fileIo.close(file);
  }
}

export class HuksStorage {
  private alias: string;
  private level: huks.HuksParam;
  private name: string;
  private queue: Promise<void> = Promise.resolve();

  constructor(name: string, level: huks.HuksAuthStorageLevel) {
    this.name = name + '.huks';
    this.alias = 'rc.' + name + '.v1';
    this.level = { tag: huks.HuksTag.HUKS_TAG_AUTH_STORAGE_LEVEL, value: level };
  }

  // API 12 has no HUKS_TAG_KEY_OVERRIDE=false. Serialize check + creation,
  // migration and read/modify/write together, including across app instances.
  run<T>(dir: string, work: () => Promise<T>): Promise<T> {
    const task = this.queue.then(async (): Promise<T> => {
      const lock = await fileIo.open(`${dir}/${this.name}.lock`, fileIo.OpenMode.READ_WRITE |
        fileIo.OpenMode.CREATE | fileIo.OpenMode.NOFOLLOW);
      try {
        await lock.lock(true);
        return await work();
      } finally {
        try { lock.unlock(); } catch {}
        await fileIo.close(lock);
      }
    });
    this.queue = task.then(() => {}, () => {});
    return task;
  }

  private parameters(purpose: number): huks.HuksParam[] {
    return [
      this.level,
      { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
      { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
      { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: purpose },
      { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE },
      { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
    ];
  }

  private async crypt(data: Uint8Array, nonce: Uint8Array, tag?: Uint8Array): Promise<Uint8Array> {
    const properties = this.parameters(tag ? DECRYPT : ENCRYPT);
    properties.push({ tag: huks.HuksTag.HUKS_TAG_NONCE, value: nonce });
    properties.push({ tag: huks.HuksTag.HUKS_TAG_ASSOCIATED_DATA, value: encodeText(this.alias) });
    if (tag) properties.push({ tag: huks.HuksTag.HUKS_TAG_AE_TAG, value: tag });
    const session = await huks.initSession(this.alias, { properties: properties });
    try {
      // Single-shot finish: no plaintext is exposed before the tag is checked.
      const result = await huks.finishSession(session.handle, { properties: properties, inData: data });
      if (!result.outData || result.outData.length !== data.length + (tag ? 0 : TAG_SIZE)) {
        throw new Error('Invalid HUKS output');
      }
      return result.outData;
    } catch (error) {
      try { await huks.abortSession(session.handle, { properties: [] }); } catch {}
      throw error;
    }
  }

  private async decrypt(path: string): Promise<Uint8Array> {
    const bytes = await readBytes(path, HEADER_SIZE + MAX_PAYLOAD + TAG_SIZE);
    if (bytes.length <= HEADER_SIZE + TAG_SIZE || bytes[0] !== VERSION) {
      throw new Error('Invalid protected record');
    }
    return this.crypt(bytes.slice(HEADER_SIZE, -TAG_SIZE), bytes.slice(1, HEADER_SIZE), bytes.slice(-TAG_SIZE));
  }

  // null means no committed or recoverable record. Never try the legacy data
  // or create a new alias when an existing protected record fails to open.
  async load(dir: string, names: string[]): Promise<Uint8Array | null> {
    const path = `${dir}/${this.name}`;
    if (names.includes(this.name)) return this.decrypt(path);
    if (names.includes(this.name + '.tmp')) {
      const tmp = path + '.tmp';
      if ((await fileIo.lstat(tmp)).size === FIRST_WRITE.length &&
        sameBytes(await readBytes(tmp, FIRST_WRITE.length), FIRST_WRITE)) return null;
      const recovered = await this.decrypt(path + '.tmp');
      try {
        await fileIo.rename(path + '.tmp', path);
        await syncDirectory(dir);
        return recovered;
      } catch (error) {
        recovered.fill(0);
        throw error;
      }
    }
    if (await huks.hasKeyItem(this.alias, { properties: [this.level] })) {
      throw new Error('Missing protected record');
    }
    return null;
  }

  async save(dir: string, plain: Uint8Array, first: boolean): Promise<void> {
    if (!plain.length || plain.length > MAX_PAYLOAD) throw new Error('Invalid protected payload size');
    const path = `${dir}/${this.name}`;
    const tmp = path + '.tmp';
    if (first) {
      await stage(tmp, FIRST_WRITE);
      await syncDirectory(dir);
      if (!await huks.hasKeyItem(this.alias, { properties: [this.level] })) {
        await huks.generateKeyItem(this.alias, { properties: this.parameters(ENCRYPT | DECRYPT) });
      }
    }
    const nonce = await randomBytes(NONCE_SIZE);
    const encrypted = await this.crypt(plain, nonce);
    const bytes = new Uint8Array(HEADER_SIZE + encrypted.length);
    bytes[0] = VERSION;
    bytes.set(nonce, 1);
    bytes.set(encrypted, HEADER_SIZE);
    await stage(tmp, bytes);
    const checked = await this.decrypt(tmp);
    try {
      if (!sameBytes(plain, checked)) throw new Error('Protected write verification failed');
    } finally {
      checked.fill(0);
    }
    await fileIo.rename(tmp, path);
    await syncDirectory(dir);
  }
}
