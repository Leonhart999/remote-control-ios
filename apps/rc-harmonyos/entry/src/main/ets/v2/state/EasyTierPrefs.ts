import type { EasyTierPeer, EasyTierRoom } from '../model/Models';

export interface EasyTierPublicPeer {
  readonly id: string;
  readonly uri: string;
  readonly label_zh: string;
  readonly label_en: string;
}

type Reply = Record<string, Object | null>;

export class RoomRpc {
  private readonly dispatch: (command: Reply) => Reply;
  constructor(dispatch: (command: Reply) => Reply) { this.dispatch = dispatch; }

  private checked(command: Reply): Reply {
    const reply = this.dispatch(command);
    if (reply['ok'] !== true) { throw new Error(String(reply['field'] ?? 'rpc')); }
    return reply;
  }

  publicPeers(): EasyTierPublicPeer[] {
    return this.checked({ 'op': 'public_peers' })['peers'] as EasyTierPublicPeer[];
  }

  decode(code: string): EasyTierRoom | null {
    const reply = this.dispatch({ 'op': 'decode_room', 'code': code });
    const room = reply['room'] as EasyTierRoom | null;
    // An older bundled core can reply OK with compact n/s/p. Never migrate that as RoomSpec.
    return reply['ok'] === true && typeof room?.secure_mode === 'boolean' ? room : null;
  }

  parsePeers(lines: string[]): EasyTierPeer[] {
    return this.checked({ 'op': 'parse_room_peers', 'peers': lines })['peers'] as EasyTierPeer[];
  }

  parseRelayPeer(input: string): EasyTierPeer | undefined {
    const line = input.trim();
    return line ? this.parsePeers([line])[0] : undefined;
  }

  normalize(room: EasyTierRoom): EasyTierRoom {
    const normalized = this.checked({ 'op': 'normalize_room', 'room': room })['room'] as EasyTierRoom;
    if (room.relay_peer != null && (normalized.relay_peer == null || peerLine(normalized.relay_peer) !== peerLine(room.relay_peer))) {
      throw new Error('relay_peer.mismatch');
    }
    return normalized;
  }

  encode(room: EasyTierRoom): string {
    return this.checked({ 'op': 'encode_room', 'room': room })['code'] as string;
  }
}

export function peerLine(peer: EasyTierPeer): string {
  return peer.public_key === null ? peer.uri : `${peer.uri}#pubkey=${peer.public_key}`;
}

export function preservedPrefsFields(
  preservedFields?: ReadonlyMap<string, Object>,
  legacyEasyTierCode?: string,
): Record<string, Object> {
  const out: Record<string, Object> = {};
  if (preservedFields !== undefined) {
    preservedFields.forEach((value: Object, key: string): void => {
      if (key !== 'easyTierCode') {
        out[key] = value;
      }
    });
  }
  if (legacyEasyTierCode !== undefined) {
    out['easyTierCode'] = legacyEasyTierCode;
  }
  return out;
}

export interface EasyTierRecord {
  encrypted: string;
  legacy?: string;
  enabled: boolean;
}

export interface EasyTierStorage {
  readRoomPrefs(): EasyTierRecord;
  writeRoomPrefs(encrypted: string | undefined, enabled: boolean | undefined, removeLegacy: boolean): Promise<void>;
}

export async function restoreRoom(
  store: EasyTierStorage,
  seal: (json: string) => Promise<string>,
  open: (encrypted: string) => Promise<string>,
  decode: (value: string) => EasyTierRoom | null,
): Promise<EasyTierRoom | null> {
  const record = store.readRoomPrefs();
  const value = record.encrypted ? await open(record.encrypted) : record.legacy?.trim() ?? '';
  if (!record.encrypted && !value) {
    if (record.legacy !== undefined) { await store.writeRoomPrefs(undefined, undefined, true); }
    return null;
  }
  const room = decode(value);
  if (room === null) { throw new Error('Invalid saved EasyTier room'); }
  const json = JSON.stringify(room);
  if (!record.encrypted || value !== json) {
    await store.writeRoomPrefs(await seal(json), undefined, false);
    const saved = store.readRoomPrefs().encrypted;
    if (!saved || await open(saved) !== json) { throw new Error('EasyTier read-back failed'); }
  }
  if (record.legacy !== undefined) {
    await store.writeRoomPrefs(undefined, undefined, true);
  }
  return room;
}
