export const DISCOVERY_PORT = 47821;
const HEADER_SIZE = 40;
const MAX_HOSTS = 64;

export interface NearbyHost {
  id: string;
  name: string;
  address: string;
  port: number;
  form: number;
}

// 与 rc-net 的 parse_query 兼容：未建立本机身份前不发送公钥。
export function discoveryQuery(): ArrayBuffer {
  const data = new ArrayBuffer(5);
  new Uint8Array(data).set([0x52, 0x43, 0x44, 0x31, 1]);
  return data;
}

// UDP 应答未经认证。标识仅用于本次去重，不能直接导入可信设备。
export class DiscoveryResults {
  private hosts: Map<string, NearbyHost> = new Map<string, NearbyHost>();
  private decode: (bytes: Uint8Array) => string;

  constructor(decode: (bytes: Uint8Array) => string) {
    this.decode = decode;
  }

  accept(data: ArrayBuffer, address: string): NearbyHost | undefined {
    if (this.hosts.size >= MAX_HOSTS || data.byteLength < HEADER_SIZE) {
      return undefined;
    }
    const bytes = new Uint8Array(data);
    if (bytes[0] !== 0x52 || bytes[1] !== 0x43 || bytes[2] !== 0x44 || bytes[3] !== 0x31 || bytes[4] !== 2) {
      return undefined;
    }
    const port = (bytes[37] << 8) | bytes[38];
    const end = HEADER_SIZE + bytes[39];
    if (port === 0 || bytes[39] > 64 || end > bytes.length) {
      return undefined;
    }
    let id = '';
    for (let i = 5; i < 37; i++) {
      id += bytes[i].toString(16).padStart(2, '0');
    }
    if (this.hosts.has(id)) {
      return undefined;
    }
    const raw = end === HEADER_SIZE ? '' : this.decode(bytes.slice(HEADER_SIZE, end));
    const name = raw.replace(/[\u0000-\u001f\u007f-\u009f\u2028-\u202e\u2066-\u2069]/g, ' ').trim();
    const host: NearbyHost = {
      id: id, name: name, address: address, port: port, form: end < bytes.length ? bytes[end] : 0
    };
    this.hosts.set(id, host);
    return host;
  }
}
