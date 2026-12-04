// RACE framing: | 0x05 | type | length u16 LE | id u16 LE | payload |
// length = 2 + payload.length. See docs/protocol.md.

export const RACE_START = 0x05;

export const RaceType = {
  CMD: 0x5a,
  RSP: 0x5b,
  CMD_NR: 0x5c,
  IND: 0x5d,
} as const;

const TYPE_NAMES: Record<number, string> = {
  0x5a: 'CMD',
  0x5b: 'RSP',
  0x5c: 'CMD_NR',
  0x5d: 'IND',
};

export interface RacePacket {
  type: number;
  id: number;
  payload: Uint8Array;
  raw: Uint8Array;
}

export function typeName(type: number): string {
  return TYPE_NAMES[type] ?? `0x${type.toString(16).padStart(2, '0').toUpperCase()}`;
}

export function hex(bytes: Uint8Array | number[]): string {
  return Array.from(bytes, (b) => b.toString(16).padStart(2, '0').toUpperCase()).join(' ');
}

export function fromHex(s: string): Uint8Array {
  const clean = s.replace(/[^0-9a-fA-F]/g, '');
  if (clean.length % 2) throw new Error(`odd hex length: ${s}`);
  const out = new Uint8Array(clean.length / 2);
  for (let i = 0; i < out.length; i++) out[i] = parseInt(clean.slice(i * 2, i * 2 + 2), 16);
  return out;
}

export function id16(id: number): string {
  return `0x${id.toString(16).padStart(4, '0').toUpperCase()}`;
}

export function encode(type: number, id: number, payload: Uint8Array | number[] = []): Uint8Array {
  const p = payload instanceof Uint8Array ? payload : Uint8Array.from(payload);
  const len = 2 + p.length;
  if (len > 0xffff) throw new Error('payload too long');
  const out = new Uint8Array(4 + len);
  out[0] = RACE_START;
  out[1] = type;
  out[2] = len & 0xff;
  out[3] = len >> 8;
  out[4] = id & 0xff;
  out[5] = id >> 8;
  out.set(p, 6);
  return out;
}

function isKnownType(t: number): boolean {
  return t in TYPE_NAMES;
}

/** True if `b` starts with a plausible RACE header. */
export function looksLikeRace(b: Uint8Array): boolean {
  return b.length >= 6 && b[0] === RACE_START && isKnownType(b[1]) && (b[2] | (b[3] << 8)) >= 2;
}

/** Decode exactly one complete frame. Throws if it is not one. */
export function decode(raw: Uint8Array): RacePacket {
  if (!looksLikeRace(raw)) throw new Error(`not a RACE frame: ${hex(raw)}`);
  const len = raw[2] | (raw[3] << 8);
  if (raw.length !== 4 + len) throw new Error(`length mismatch: header ${len}, got ${raw.length - 4}`);
  return {
    type: raw[1],
    id: raw[4] | (raw[5] << 8),
    payload: raw.slice(6),
    raw: raw.slice(),
  };
}

export type StreamItem =
  | { kind: 'race'; packet: RacePacket }
  | { kind: 'junk' | 'incomplete'; bytes: Uint8Array };

/**
 * Reassembles RACE frames from a stream of notification values: one value may
 * hold several frames, one frame may span several values.
 */
export class RaceStream {
  private buf = new Uint8Array(0);

  feed(chunk: Uint8Array): StreamItem[] {
    const out: StreamItem[] = [];
    // A fresh header while a frame is incomplete: the old one is lost.
    if (this.buf.length && looksLikeRace(chunk)) {
      out.push({ kind: 'incomplete', bytes: this.buf });
      this.buf = new Uint8Array(0);
    }
    const merged = new Uint8Array(this.buf.length + chunk.length);
    merged.set(this.buf);
    merged.set(chunk, this.buf.length);
    let b = merged;

    while (b.length) {
      if (b[0] !== RACE_START) {
        let next = b.indexOf(RACE_START, 1);
        if (next < 0) next = b.length;
        out.push({ kind: 'junk', bytes: b.slice(0, next) });
        b = b.slice(next);
        continue;
      }
      if (b.length < 6) break;
      const len = b[2] | (b[3] << 8);
      if (!isKnownType(b[1]) || len < 2) {
        out.push({ kind: 'junk', bytes: b.slice(0, 1) });
        b = b.slice(1);
        continue;
      }
      if (b.length < 4 + len) break;
      out.push({ kind: 'race', packet: decode(b.slice(0, 4 + len)) });
      b = b.slice(4 + len);
    }
    this.buf = b;
    return out;
  }

  reset(): void {
    this.buf = new Uint8Array(0);
  }
}
