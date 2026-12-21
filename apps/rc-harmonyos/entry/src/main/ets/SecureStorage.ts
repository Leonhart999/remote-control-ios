import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { fileIo } from '@kit.CoreFileKit';
import { huks } from '@kit.UniversalKeystoreKit';
import * as core from 'libentry.so';
import { decodeText, encodeText, HuksStorage, randomBytes, readBytes, sameBytes } from './HuksStorage';
import { UnlockVaultMeta } from './Remote';

const IDENTITY = new HuksStorage('device.key', huks.HuksAuthStorageLevel.HUKS_AUTH_STORAGE_LEVEL_CE);
const VAULT = new HuksStorage('unlock.vault', huks.HuksAuthStorageLevel.HUKS_AUTH_STORAGE_LEVEL_ECE);
const ET_ROOM = new HuksStorage('easytier.room', huks.HuksAuthStorageLevel.HUKS_AUTH_STORAGE_LEVEL_CE);
const LEGACY_VAULT = 'rc_unlock_vault';
const LEGACY_KEY = 'entries_v1';

async function legacyVault(context: common.Context): Promise<string | null> {
  const store = await preferences.getPreferences(context, { name: LEGACY_VAULT });
  if (!await store.has(LEGACY_KEY)) return null;
  const text = await store.get(LEGACY_KEY, '');
  if (typeof text !== 'string' || !text) throw new Error('Unreadable legacy vault');
  return text;
}

async function checkNewInstall(context: common.Context): Promise<void> {
  // listMeta can migrate and delete Preferences during startup. Take the same
  // lock and a fresh directory snapshot so we cannot miss both copies.
  await VAULT.run(context.filesDir, async (): Promise<void> => {
    const names = await fileIo.listFile(context.filesDir);
    if (names.some((name: string) => name.startsWith('store.json') || name === 'unlock.vault.huks' ||
      name === 'unlock.vault.huks.tmp') || await legacyVault(context) !== null) {
      throw new Error('Missing device identity');
    }
  });
}

function validSeed(seed: Uint8Array): boolean {
  return seed.length === 32 && seed.some((byte: number) => byte !== 0);
}

async function openIdentity(context: common.Context, tablet: boolean): Promise<string> {
  const dir = context.filesDir;
  const names = await fileIo.listFile(dir);
  let seed = await IDENTITY.load(dir, names);
  try {
    if (seed && !validSeed(seed)) throw new Error('Invalid protected identity');
    const legacy = ['device.key', 'device.key.tmp'].filter((name: string) => names.includes(name));
    const first = !seed;
    for (const name of legacy) {
      const raw = await readBytes(`${dir}/${name}`, 32);
      try {
        if (!validSeed(raw) || (seed && !sameBytes(raw, seed))) throw new Error('Invalid legacy identity');
        if (!seed) seed = raw.slice();
      } finally {
        raw.fill(0);
      }
    }
    if (!seed) {
      // A restored contacts file without its key is not a new installation.
      await checkNewInstall(context);
      seed = await randomBytes(32);
      if (!validSeed(seed)) throw new Error('Secure random source unavailable');
    }
    if (first) await IDENTITY.save(dir, seed, true);
    // A failure between publish and unlink leaves both files. On retry, only
    // remove the old copy after authenticating and comparing the same seed.
    for (const name of legacy) await fileIo.unlink(`${dir}/${name}`);
    return await core.initSecure(dir, tablet, seed);
  } finally {
    if (seed) seed.fill(0);
  }
}

export async function initSecureCore(context: common.Context, tablet: boolean): Promise<string> {
  try {
    return await IDENTITY.run(context.filesDir, () => openIdentity(context, tablet));
  } catch {
    return 'Could not open the protected device identity. Unlock this device and retry.';
  }
}

export interface UnlockVaultEntry extends UnlockVaultMeta {
  secret: string;
}

type Entries = Record<string, UnlockVaultEntry>;

function validHost(id: string): boolean {
  return !!id && id !== '__proto__' && id !== 'prototype' && id !== 'constructor' && !id.includes('\0');
}

function parseVault(text: string): Entries {
  const entries = JSON.parse(text) as Entries;
  if (!entries || typeof entries !== 'object' || Array.isArray(entries)) throw new Error('Invalid vault');
  for (const id of Object.keys(entries)) {
    const entry = entries[id];
    if (!validHost(id) || !entry || entry.hostId !== id || typeof entry.secret !== 'string' ||
      !entry.secret || entry.secret.includes('\0') || typeof entry.isPin !== 'boolean' ||
      typeof entry.autoUnlock !== 'boolean' || !Number.isSafeInteger(entry.updatedAt) || entry.updatedAt < 0) {
      throw new Error('Invalid vault record');
    }
  }
  return entries;
}

async function saveVault(dir: string, entries: Entries, first: boolean): Promise<void> {
  const bytes = encodeText(JSON.stringify(entries));
  try {
    await VAULT.save(dir, bytes, first);
  } finally {
    bytes.fill(0);
  }
}

export class UnlockVault {
  private static async transaction<T>(context: common.Context, action: (entries: Entries) => T,
    write: boolean = false): Promise<T> {
    const dir = context.filesDir;
    try {
      return await VAULT.run(dir, async (): Promise<T> => {
        const data = await VAULT.load(dir, await fileIo.listFile(dir));
        let entries: Entries = {};
        if (data) {
          try {
            entries = parseVault(decodeText(data));
          } finally {
            data.fill(0);
          }
        }
        const legacy = await legacyVault(context);
        if (legacy !== null) {
          const original = parseVault(legacy);
          if (!data) {
            entries = original;
            await saveVault(dir, entries, true);
          } else if (JSON.stringify(entries) !== JSON.stringify(original)) {
            throw new Error('Conflicting vault records');
          }
          // The old Preferences file is dedicated to entries_v1. Delete it
          // only after the new file has been synced, read back and verified.
          await preferences.deletePreferences(context, LEGACY_VAULT);
        }
        const before = write ? JSON.stringify(entries) : '';
        const result = action(entries);
        if (write && before !== JSON.stringify(entries)) await saveVault(dir, entries, !data && legacy === null);
        return result;
      });
    } catch {
      // Never propagate parser diagnostics containing a credential to the UI.
      throw new Error('Protected unlock credentials are unavailable');
    }
  }

  static async save(context: common.Context, hostId: string, secret: string, isPin: boolean,
    autoUnlock: boolean): Promise<boolean> {
    if (!validHost(hostId) || !secret || secret.includes('\0')) return false;
    return UnlockVault.transaction(context, (all: Entries): boolean => {
      all[hostId] = { hostId: hostId, secret: secret, isPin: isPin, autoUnlock: autoUnlock, updatedAt: Date.now() };
      return true;
    }, true);
  }

  static get(context: common.Context, hostId: string): Promise<UnlockVaultEntry | null> {
    return UnlockVault.transaction(context, (all: Entries): UnlockVaultEntry | null => {
      return Object.keys(all).includes(hostId) ? all[hostId] : null;
    });
  }

  static setAuto(context: common.Context, hostId: string, autoUnlock: boolean): Promise<boolean> {
    return UnlockVault.transaction(context, (all: Entries): boolean => {
      if (!Object.keys(all).includes(hostId)) return false;
      all[hostId].autoUnlock = autoUnlock;
      all[hostId].updatedAt = Date.now();
      return true;
    }, true);
  }

  static remove(context: common.Context, hostId: string): Promise<boolean> {
    return UnlockVault.transaction(context, (all: Entries): boolean => {
      delete all[hostId];
      return true;
    }, true);
  }

  static listMeta(context: common.Context): Promise<UnlockVaultMeta[]> {
    return UnlockVault.transaction(context, (all: Entries): UnlockVaultMeta[] => {
      const meta: UnlockVaultMeta[] = [];
      for (const id of Object.keys(all)) {
        const e = all[id];
        meta.push({ hostId: id, isPin: e.isPin, autoUnlock: e.autoUnlock, updatedAt: e.updatedAt });
      }
      return meta;
    });
  }
}

export class EasyTierRoomStore {
  static async load(context: common.Context): Promise<string> {
    const dir = context.filesDir;
    try {
      return await ET_ROOM.run(dir, async (): Promise<string> => {
        const data = await ET_ROOM.load(dir, await fileIo.listFile(dir));
        if (!data) return '';
        try {
          const parsed = JSON.parse(decodeText(data)) as Record<string, string>;
          return typeof parsed?.code === 'string' ? parsed.code : '';
        } finally {
          data.fill(0);
        }
      });
    } catch {
      return '';
    }
  }

  static async save(context: common.Context, code: string): Promise<boolean> {
    const dir = context.filesDir;
    try {
      return await ET_ROOM.run(dir, async (): Promise<boolean> => {
        const names = await fileIo.listFile(dir);
        const existing = await ET_ROOM.load(dir, names);
        if (existing) existing.fill(0);
        const bytes = encodeText(JSON.stringify({ code: code }));
        try {
          await ET_ROOM.save(dir, bytes, !existing);
          return true;
        } finally {
          bytes.fill(0);
        }
      });
    } catch {
      return false;
    }
  }
}
