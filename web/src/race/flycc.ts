// Flycc vendor channel inside RACE id 0x2100 (AB1571AM, see docs/protocol.md).
// Sources: iOS capture 2026-12-03 + sonabud PROTOCOL.md section 11.

import { RacePacket, RaceType, encode, hex, id16, typeName } from './frame';

export const ID_VENDOR = 0x2100;
export const ID_NVKEY_READ = 0x0a00;
export const ID_TARGETS = 0x0d00;

export const RACE_ID_NAMES: Record<number, string> = {
  0x0a00: 'NVKEY lesen',
  0x0d00: 'Ziele',
  0x0e30: '0x0E30 (unbekannt)',
  0x2100: 'Flycc',
};

export const VendorSub = {
  INFO: 0x09,
  SETTINGS: 0x0a,
  STATUS: 0x0d,
  CHALLENGE: 0x0e,
  SET: 0x0f,
} as const;

export interface SettingDef {
  name: string;
  values?: Record<number, string>;
}

const ON_OFF = { 0: 'aus', 1: 'an' };

export const SETTINGS: Record<number, SettingDef> = {
  0x01: { name: 'Ohrerkennung', values: ON_OFF },
  0x08: { name: 'ANC-Filter', values: { 1: 'Traffic/Indoor', 2: 'Original', 3: 'Meditation' } },
  0x09: { name: 'Noise Control', values: { 1: 'Aus', 2: 'ANC', 3: 'Transparenz', 4: 'Adaptiv' } },
  0x0a: {
    name: 'EQ-Preset',
    values: { 0: 'SL EQ', 1: 'Pure Voice', 2: 'Electric Sound', 3: 'HiFi', 4: 'Ultra Bass' },
  },
  0x0b: { name: 'Gaming-Modus', values: ON_OFF },
  0x10: { name: 'Windgeräusch-Reduktion', values: ON_OFF },
  0x14: { name: 'Head Tracking', values: { 1: 'aus', 2: 'getrackt', 3: 'fix' } },
  0x21: { name: 'Conversation Awareness', values: ON_OFF },
};

export function settingLabel(id: number, value?: number): string {
  const def = SETTINGS[id];
  const name = def?.name ?? `Setting 0x${id.toString(16).padStart(2, '0')}`;
  if (value === undefined) return name;
  const v = def?.values?.[value];
  return `${name} = ${v ?? value}`;
}

// ---- read-only requests (exactly what Flycc sends on connect) -------------

/** 0x2100 / 09: device/project info. Flycc on iOS sends prj = 0x45. */
export function requestInfo(prj = 0x45): Uint8Array {
  return encode(RaceType.CMD, ID_VENDOR, [VendorSub.INFO, 0x44, prj, 0x56, 0x49, 0x43, prj]);
}

/** 0x2100 / 0A: read all settings. Starts the 0D status stream. */
export function requestSettings(): Uint8Array {
  return encode(RaceType.CMD, ID_VENDOR, [VendorSub.SETTINGS]);
}

/** 0x0A00: read an NVKEY (read only). */
export function requestNvkey(key: number, maxLen = 1000): Uint8Array {
  return encode(RaceType.CMD, ID_NVKEY_READ, [key & 0xff, key >> 8, maxLen & 0xff, maxLen >> 8]);
}

// ---- write request (pure builder, NOT wired to the UI yet) ---------------

/** 0x2100 / 0F: set a setting. Byte layout as sent by Flycc on iOS. */
export function buildSetSetting(setting: number, value: number): Uint8Array {
  if (!(setting in SETTINGS)) throw new Error(`unknown setting 0x${setting.toString(16)}`);
  const def = SETTINGS[setting];
  if (def.values && !(value in def.values)) throw new Error(`invalid value ${value} for ${def.name}`);
  return encode(RaceType.CMD, ID_VENDOR, [VendorSub.SET, setting, 0x00, 0x00, value]);
}

// ---- decoding -------------------------------------------------------------

export interface BudLevel {
  percent: number;
  charging: boolean;
}

export interface Battery {
  right: BudLevel;
  left: BudLevel;
  caseRaw: number;
  case: BudLevel;
  lidOpen: boolean;
}

export interface Decoded {
  summary: string;
  battery?: Battery;
  setting?: { id: number; value: number };
  settingsArray?: Uint8Array;
}

function level(b: number): BudLevel {
  return { percent: b & 0x7f, charging: (b & 0x80) !== 0 };
}

function ascii(b: Uint8Array): string | null {
  if (!b.length) return null;
  for (const c of b) if (c < 0x20 || c > 0x7e) return null;
  return String.fromCharCode(...b);
}

function decodeVendor(p: RacePacket): Decoded {
  const d = p.payload;
  const sub = d[0];
  const isCmd = p.type === RaceType.CMD || p.type === RaceType.CMD_NR;
  switch (sub) {
    case VendorSub.STATUS: {
      const event = d[1];
      if ((event === 0x00 || event === 0x05) && d.length >= 6) {
        const battery: Battery = {
          right: level(d[2]),
          left: level(d[3]),
          caseRaw: d[4],
          case: level(d[4]),
          lidOpen: (d[5] & 0x80) !== 0,
        };
        const fmt = (l: BudLevel) => `${l.percent} %${l.charging ? ' ⚡' : ''}`;
        return {
          summary: `Status: L ${fmt(battery.left)}, R ${fmt(battery.right)}, Case ${fmt(battery.case)}, Deckel ${battery.lidOpen ? 'offen' : 'zu'}`,
          battery,
        };
      }
      if (event === 0x08 && d.length >= 3) {
        return { summary: `Status: ${settingLabel(0x09, d[2])}`, setting: { id: 0x09, value: d[2] } };
      }
      if (event === 0x07 && d.length >= 3) {
        return { summary: `Status: ${settingLabel(0x0b, d[2])}`, setting: { id: 0x0b, value: d[2] } };
      }
      return { summary: `Status-Event 0x${(event ?? 0).toString(16).padStart(2, '0')}` };
    }
    case VendorSub.SET: {
      const id = d[1];
      if (isCmd && d.length >= 5) {
        const value = d[4] | ((d[5] ?? 0) << 8);
        return { summary: `Setzen: ${settingLabel(id, value)}`, setting: { id, value } };
      }
      const ok = d[2] === 0x01;
      return { summary: `Setzen ${settingLabel(id)}: ${ok ? 'OK' : `Status ${hex(d.slice(2))}`}` };
    }
    case VendorSub.SETTINGS:
      if (isCmd) return { summary: 'Einstellungen lesen' };
      return {
        summary: `Einstellungen (${d.length - 1} Byte): ${settingLabel(0x09, d[9])}, ${settingLabel(0x08, d[8])}${
          (d[10] & 0xf0) === 0x50 ? `, ${settingLabel(0x0a, d[10] & 0x0f)}` : ''
        }`,
        settingsArray: d.slice(),
      };
    case VendorSub.INFO:
      return { summary: isCmd ? 'Geräteinfo abfragen' : 'Geräteinfo' };
    case VendorSub.CHALLENGE:
      return { summary: isCmd ? 'Challenge (Flycc)' : 'Challenge-Antwort' };
    default:
      return { summary: `Flycc-Sub 0x${(sub ?? 0).toString(16).padStart(2, '0')}` };
  }
}

export function describe(p: RacePacket): Decoded {
  if (p.id === ID_VENDOR && p.payload.length) return decodeVendor(p);
  if (p.id === ID_NVKEY_READ) {
    const d = p.payload;
    if (p.type === RaceType.CMD && d.length >= 2) {
      return { summary: `NVKEY 0x${(d[0] | (d[1] << 8)).toString(16).padStart(4, '0').toUpperCase()} lesen` };
    }
    const text = ascii(d.slice(2));
    return { summary: `NVKEY-Wert (${Math.max(0, d.length - 2)} Byte)${text ? `: "${text}"` : ''}` };
  }
  const name = RACE_ID_NAMES[p.id];
  return { summary: name ? `${name} ${typeName(p.type)}` : `${id16(p.id)} ${typeName(p.type)}` };
}
