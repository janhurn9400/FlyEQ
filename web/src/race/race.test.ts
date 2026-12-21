import { describe as suite, expect, it } from 'vitest';
import fixture from '../../../shared/fixtures/flycc-ios-2026-12-03.json';
import statusPushes from '../../../shared/fixtures/status-pushes.json';
import {
  RaceStream,
  RaceType,
  buildSetSetting,
  checkOutgoing,
  decode,
  describe,
  encode,
  fromHex,
  hex,
  requestInfo,
  requestNvkey,
  requestSettings,
} from './index';

suite('framing', () => {
  it('decodes and re-encodes every captured frame', () => {
    for (const f of fixture.frames) {
      const raw = fromHex(f.hex);
      const p = decode(raw);
      expect(hex(p.payload)).toBe(hex(fromHex(f.payload)));
      expect(`0x${p.id.toString(16).padStart(4, '0').toUpperCase()}`).toBe(f.id);
      expect(hex(encode(p.type, p.id, p.payload))).toBe(hex(raw));
    }
  });

  it('reassembles frames split across and packed into notifications', () => {
    const a = fromHex(fixture.frames[1].hex);
    const b = fromHex(fixture.frames[3].hex);
    const all = new Uint8Array([...a, ...b]);
    const s = new RaceStream();
    const items = [...s.feed(all.slice(0, 5)), ...s.feed(all.slice(5, a.length + 3)), ...s.feed(all.slice(a.length + 3))];
    expect(items.map((i) => i.kind)).toEqual(['race', 'race']);
  });

  it('flushes an incomplete frame when a new header arrives', () => {
    const s = new RaceStream();
    const a = encode(RaceType.RSP, 0x2100, new Uint8Array(30));
    const items = [...s.feed(a.slice(0, 10)), ...s.feed(encode(RaceType.RSP, 0x2100, [0x0d, 0x04, 0x00]))];
    expect(items.map((i) => i.kind)).toEqual(['incomplete', 'race']);
  });
});

suite('flycc vendor channel', () => {
  it('builds the read requests exactly like Flycc', () => {
    const [info, settings, nvkey] = fixture.readRequests;
    expect(hex(requestInfo())).toBe(hex(fromHex(info.hex)));
    expect(hex(requestSettings())).toBe(hex(fromHex(settings.hex)));
    expect(hex(requestNvkey(0x1002))).toBe(hex(fromHex(nvkey.hex)));
  });

  it('builds set-setting frames exactly like Flycc', () => {
    for (const c of fixture.setSetting) {
      expect(hex(buildSetSetting(c.setting, c.value)), `${c.time} ${c.settingName}`).toBe(hex(fromHex(c.hex)));
    }
  });

  it('rejects unknown settings and values', () => {
    expect(() => buildSetSetting(0x77, 1)).toThrow();
    expect(() => buildSetSetting(0x09, 9)).toThrow();
  });

  it('decodes the battery status push', () => {
    for (const s of fixture.statusPush) {
      const d = describe(decode(fromHex(s.hex)));
      expect(d.battery).toBeDefined();
      expect(d.battery!.left.percent).toBe(s.expect.leftPercent);
      expect(d.battery!.right.percent).toBe(s.expect.rightPercent);
      expect(d.battery!.left.charging).toBe(s.expect.leftCharging);
      expect(d.battery!.lidOpen).toBe(s.expect.lidOpen);
      expect(d.battery!.case.percent).toBe(s.expect.caseRaw & 0x7f);
      expect(d.battery!.case.charging).toBe((s.expect.caseRaw & 0x80) !== 0);
    }
  });

  it('describes every captured frame without throwing', () => {
    for (const f of fixture.frames) {
      expect(describe(decode(fromHex(f.hex))).summary.length).toBeGreaterThan(0);
    }
  });

  it('shows the EQ preset from settings index 10 (0x50 + preset)', () => {
    const live = '055b290000210a0100000201020201025400010101010164642001000100000000ffffff01ffff0100ffff00ff';
    expect(describe(decode(fromHex(live))).summary).toContain('EQ Preset = Ultra Bass');
  });

  it('reads the firmware version string from NVKEY 0xFC06', () => {
    const f = fixture.frames.find((x) => x.dir === 'RX' && x.payload.startsWith('0d00563331'));
    expect(describe(decode(fromHex(f!.hex))).summary).toContain('V310.1.705.59');
  });
});

suite('outgoing guard', () => {
  it('allows the read requests', () => {
    for (const r of fixture.readRequests) expect(checkOutgoing(fromHex(r.hex)).ok, r.command).toBe(true);
  });

  it('allows only the approved writes (Noise Control, EQ preset)', () => {
    for (const c of fixture.setSetting) {
      expect(checkOutgoing(fromHex(c.hex)).ok, `${c.time} ${c.settingName}`).toBe(c.setting === 0x09 || c.setting === 0x0a);
    }
    expect(checkOutgoing(encode(RaceType.CMD, 0x2100, [0x0f, 0x0a, 0, 0, 5])).ok).toBe(false); // bad EQ value
    expect(checkOutgoing(buildSetSetting(0x09, 2)).ok).toBe(true);
    expect(checkOutgoing(encode(RaceType.CMD, 0x2100, [0x0f, 0x09, 0, 0, 5])).ok).toBe(false); // bad value
    expect(checkOutgoing(encode(RaceType.CMD, 0x2100, [0x0f, 0x09, 0, 0, 2, 0])).ok).toBe(false); // extra byte
  });

  it('blocks every other write', () => {
    expect(checkOutgoing(encode(RaceType.CMD, 0x0a01, [0x03, 0xf2, 0x41])).ok).toBe(false); // NVKEY write
    expect(checkOutgoing(fromHex('01 02 03')).ok).toBe(false);
  });
});

// Milestone 0 relies on decoding the earbuds' status push over whatever transport
// delivers it (Web Serial RFCOMM or Web Bluetooth). These are the AB1571AM pushes
// from the shared fixture; the AB1562E event-0x01 noise-in-status variant is not
// decoded yet (follow-up, see docs/web-control-scope.md).
suite('status pushes (shared fixture)', () => {
  const dec = (h: string) => describe(decode(fromHex(h)));

  it('decodes the AB1571AM noise-off and the battery push', () => {
    expect(dec('055b050000210d0801').setting).toEqual({ id: 0x09, value: 1 });
    const battery = dec('055b080000210d004f5e0000').battery;
    expect(battery?.left.percent).toBe(94);
    expect(battery?.right.percent).toBe(79);
    expect(battery?.lidOpen).toBe(false);
  });

  it('never throws on any captured status push', () => {
    for (const p of statusPushes.pushes) expect(dec(p.hex).summary.length).toBeGreaterThan(0);
  });
});
