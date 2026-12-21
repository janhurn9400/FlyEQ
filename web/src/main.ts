import { RACE_SERVICE, RaceTransport, TransportEvents } from './ble';
import { SerialTransport } from './serial';
import { BudLevel, describe, hex, id16, requestInfo, requestSettings, typeName } from './race';

type Dir = 'TX' | 'RX' | 'INFO' | 'ERR';

interface LogEntry {
  time: string; // ISO
  dir: Dir;
  type?: string;
  id?: string;
  summary: string;
  hex?: string;
}

// Both transports expose the same surface; the UI drives whichever is active.
interface Link {
  readonly connected: boolean;
  readonly deviceName: string;
  disconnect(): Promise<void>;
  send(frame: Uint8Array): Promise<void>;
}

const $ = <T extends HTMLElement>(id: string) => document.getElementById(id) as T;
const logBody = $('log');
const statusPill = $('status');
const btn = {
  connectSerial: $<HTMLButtonElement>('connectSerial'),
  connect: $<HTMLButtonElement>('connect'),
  connectAll: $<HTMLButtonElement>('connectAll'),
  readStatus: $<HTMLButtonElement>('readStatus'),
  disconnect: $<HTMLButtonElement>('disconnect'),
  export: $<HTMLButtonElement>('export'),
  clear: $<HTMLButtonElement>('clear'),
};

const entries: LogEntry[] = [];

function clock(d: Date): string {
  return d.toLocaleTimeString('en-GB', { hour12: false }) + '.' + String(d.getMilliseconds()).padStart(3, '0');
}

function addLog(e: Omit<LogEntry, 'time'>): void {
  const now = new Date();
  const entry: LogEntry = { time: now.toISOString(), ...e };
  entries.push(entry);
  const tr = document.createElement('tr');
  tr.className = e.dir;
  const cells: [string, string][] = [
    ['time', clock(now)],
    ['dir', e.dir === 'INFO' ? '' : e.dir === 'ERR' ? 'Error' : e.dir],
    ['', e.type ?? ''],
    ['', e.id ?? ''],
    ['', e.summary],
    ['hex', e.hex ?? ''],
  ];
  for (const [cls, text] of cells) {
    const td = document.createElement('td');
    if (cls) td.className = cls;
    td.textContent = text;
    tr.appendChild(td);
  }
  logBody.appendChild(tr);
  tr.scrollIntoView({ block: 'nearest' });
}

const info = (summary: string) => addLog({ dir: 'INFO', summary });
const error = (summary: string) => addLog({ dir: 'ERR', summary });

function fmtLevel(l: BudLevel): string {
  return `${l.percent} %${l.charging ? ' ⚡' : ''}`;
}

const events: TransportEvents = {
  info,
  tx(frame) {
    const d = describe({ type: frame[1], id: frame[4] | (frame[5] << 8), payload: frame.slice(6), raw: frame });
    addLog({ dir: 'TX', type: typeName(frame[1]), id: id16(frame[4] | (frame[5] << 8)), summary: d.summary, hex: hex(frame) });
  },
  rx(item) {
    if (item.kind !== 'race') {
      addLog({ dir: 'RX', summary: item.kind === 'junk' ? 'Not a RACE frame' : 'Incomplete frame', hex: hex(item.bytes) });
      return;
    }
    const p = item.packet;
    const d = describe(p);
    addLog({ dir: 'RX', type: typeName(p.type), id: id16(p.id), summary: d.summary, hex: hex(p.raw) });
    if (d.battery) {
      $('batL').textContent = fmtLevel(d.battery.left);
      $('batR').textContent = fmtLevel(d.battery.right);
      $('batC').textContent = `${fmtLevel(d.battery.case)} · ${d.battery.lidOpen ? 'open' : 'closed'}`;
      $('batTime').textContent = `Last updated: ${clock(new Date())}.`;
    }
  },
  disconnected() {
    info('Disconnected.');
    setConnected(false);
  },
};

const bleLink = new RaceTransport(events);
const serialLink = new SerialTransport(events);
let active: Link | null = null;

function setConnected(on: boolean): void {
  statusPill.textContent = on && active ? `Connected: ${active.deviceName}` : 'Not connected';
  statusPill.classList.toggle('on', on);
  btn.connectSerial.disabled = on || !SerialTransport.supported();
  btn.connect.disabled = on || !RaceTransport.supported();
  btn.connectAll.disabled = on || !RaceTransport.supported();
  btn.disconnect.disabled = !on;
  btn.readStatus.disabled = !on;
  if (!on) active = null;
}

async function connectSerial(): Promise<void> {
  try {
    await serialLink.connect();
    active = serialLink;
    setConnected(true);
  } catch (e) {
    handleConnectError(e);
  }
}

async function connectBle(showAll: boolean): Promise<void> {
  try {
    await bleLink.connect(showAll);
    active = bleLink;
    setConnected(true);
  } catch (e) {
    handleConnectError(e);
    if (e instanceof Error && /unsupported device/i.test(e.message)) {
      info(
        'Chrome picked the device as Classic Bluetooth (audio), not BLE. In the list pick the BLE entry — usually "AirohaBLE" or an entry without the headphone name.',
      );
    }
  }
}

function handleConnectError(e: unknown): void {
  const msg = e instanceof Error ? e.message : String(e);
  if (e instanceof DOMException && e.name === 'NotFoundError') info('No device selected.');
  else error(`Connect failed: ${msg}`);
  setConnected(false);
}

async function readStatus(): Promise<void> {
  // Read-only: the same sequence Flycc sends on connect — device info, then
  // settings (which starts the 0D status push with battery and noise control).
  // Neither changes any setting on the earbuds.
  if (!active) return;
  try {
    await active.send(requestInfo());
    await new Promise((r) => setTimeout(r, 150));
    await active.send(requestSettings());
  } catch (e) {
    error(e instanceof Error ? e.message : String(e));
  }
}

function exportLog(): void {
  const lines = entries.map((e) => JSON.stringify(e)).join('\n') + '\n';
  const blob = new Blob([lines], { type: 'application/x-ndjson' });
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = `flyeq-log-${new Date().toISOString().replace(/[:.]/g, '-')}.jsonl`;
  a.click();
  URL.revokeObjectURL(a.href);
}

btn.connectSerial.onclick = () => connectSerial();
btn.connect.onclick = () => connectBle(false);
btn.connectAll.onclick = () => connectBle(true);
btn.disconnect.onclick = () => active?.disconnect();
btn.readStatus.onclick = () => readStatus();
btn.export.onclick = exportLog;
btn.clear.onclick = () => {
  entries.length = 0;
  logBody.replaceChildren();
};

// Browser gating. Web Serial (RFCOMM) is the primary path and the only one that
// needs no workaround on macOS; Web Bluetooth (BLE) is a fallback.
const hasSerial = SerialTransport.supported();
const hasBle = RaceTransport.supported();
btn.connectSerial.disabled = !hasSerial;
btn.connect.disabled = !hasBle;
btn.connectAll.disabled = !hasBle;
if (!hasSerial && !hasBle) {
  $('unsupported').hidden = false;
} else {
  if (hasSerial) info('Ready. Web Serial (RFCOMM) available.');
  else info('Web Serial not available in this browser — only Web Bluetooth (BLE) fallback.');
  if (hasBle) info(`Web Bluetooth (BLE) available. RACE service: ${RACE_SERVICE}`);
}
