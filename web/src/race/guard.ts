// Safety gate for everything the app sends (CLAUDE.md "Harte Regeln").
// Only frames listed here may leave the app. Write commands get added one by
// one, after they were confirmed by capture and approved by the user.

import { RaceType, decode, hex, looksLikeRace } from './frame';
import { ID_NVKEY_READ, ID_TARGETS, ID_VENDOR, VendorSub } from './flycc';

/** WRITE allowlist: setting id -> allowed values. Mirror of APPROVED_SETTINGS in tools/race_cli.py. */
export const APPROVED_SETTINGS: Record<number, number[]> = {
  0x09: [1, 2, 3, 4], // Noise Control, approved + verified 2026-12-03
  0x0a: [0, 1, 2, 3, 4], // EQ preset, approved 2026-12-03
};

export interface GuardResult {
  ok: boolean;
  reason: string;
}

/** Read-only requests Flycc itself sends on connect. */
export function checkOutgoing(frame: Uint8Array): GuardResult {
  if (!looksLikeRace(frame)) return { ok: false, reason: `kein RACE-Frame: ${hex(frame)}` };
  let p;
  try {
    p = decode(frame);
  } catch (e) {
    return { ok: false, reason: String(e) };
  }
  if (p.type !== RaceType.CMD) return { ok: false, reason: 'nur CMD (0x5A) erlaubt' };

  if (p.id === ID_TARGETS && p.payload.length === 0) return { ok: true, reason: 'Ziele lesen' };
  if (p.id === ID_NVKEY_READ && p.payload.length === 4) return { ok: true, reason: 'NVKEY lesen' };
  if (p.id === ID_VENDOR) {
    const sub = p.payload[0];
    if (sub === VendorSub.SETTINGS && p.payload.length === 1) return { ok: true, reason: 'Einstellungen lesen' };
    if (sub === VendorSub.INFO && p.payload.length === 7) return { ok: true, reason: 'Geräteinfo lesen' };
    // WRITE, approved 2026-12-03: Noise Control only, values 1-4, byte layout as Flycc.
    const d = p.payload;
    // 0x0A EQ preset, values 0-4, approved 2026-12-03.
    const allowed = APPROVED_SETTINGS[d[1]];
    if (d.length === 5 && sub === VendorSub.SET && d[2] === 0 && d[3] === 0 && allowed && allowed.includes(d[4])) {
      return { ok: true, reason: `Setting 0x${d[1].toString(16)} setzen (freigegeben)` };
    }
  }
  return { ok: false, reason: `nicht freigegeben: ${hex(frame)}` };
}
