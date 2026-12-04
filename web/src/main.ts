import { RACE_SERVICE, RaceTransport } from './ble';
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

const $ = <T extends HTMLElement>(id: string) => document.getElementById(id) as T;
const logBody = $('log');
const statusPill = $('status');
const btn = {
  connect: $<HTMLButtonElement>('connect'),
  connectAll: $<HTMLButtonElement>('connectAll'),
  readStatus: $<HTMLButtonElement>('readStatus'),
  disconnect: $<HTMLButtonElement>('disconnect'),
  export: $<HTMLButtonElement>('export'),
  clear: $<HTMLButtonElement>('clear'),
};

const entries: LogEntry[] = [];

function clock(d: Date): string {
  return d.toLocaleTimeString('de-DE', { hour12: false }) + '.' + String(d.getMilliseconds()).padStart(3, '0');
}

function addLog(e: Omit<LogEntry, 'time'>): void {
  const now = new Date();
  const entry: LogEntry = { time: now.toISOString(), ...e };
  entries.push(entry);
  const tr = document.createElement('tr');
  tr.className = e.dir;
  const cells: [string, string][] = [
    ['time', clock(now)],
    ['dir', e.dir === 'INFO' ? '' : e.dir === 'ERR' ? 'Fehler' : e.dir],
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

function setConnected(on: boolean): void {
  statusPill.textContent = on ? `Verbunden: ${transport.deviceName}` : 'Nicht verbunden';
  statusPill.classList.toggle('on', on);
  btn.connect.disabled = on;
  btn.connectAll.disabled = on;
  btn.disconnect.disabled = !on;
  btn.readStatus.disabled = !on;
}

const transport = new RaceTransport({
  info,
  tx(frame) {
    const d = describe({ type: frame[1], id: frame[4] | (frame[5] << 8), payload: frame.slice(6), raw: frame });
    addLog({ dir: 'TX', type: typeName(frame[1]), id: id16(frame[4] | (frame[5] << 8)), summary: d.summary, hex: hex(frame) });
  },
  rx(item) {
    if (item.kind !== 'race') {
      addLog({ dir: 'RX', summary: item.kind === 'junk' ? 'Kein RACE-Frame' : 'Unvollständiger Frame', hex: hex(item.bytes) });
      return;
    }
    const p = item.packet;
    const d = describe(p);
    addLog({ dir: 'RX', type: typeName(p.type), id: id16(p.id), summary: d.summary, hex: hex(p.raw) });
    if (d.battery) {
      $('batL').textContent = fmtLevel(d.battery.left);
      $('batR').textContent = fmtLevel(d.battery.right);
      $('batC').textContent = `${fmtLevel(d.battery.case)} · ${d.battery.lidOpen ? 'offen' : 'zu'}`;
      $('batTime').textContent = `Zuletzt aktualisiert: ${clock(new Date())}.`;
    }
  },
  disconnected() {
    info('Verbindung getrennt.');
    setConnected(false);
  },
});

async function connect(showAll: boolean): Promise<void> {
  try {
    await transport.connect(showAll);
    setConnected(true);
  } catch (e) {
    const msg = e instanceof Error ? e.message : String(e);
    if (e instanceof DOMException && e.name === 'NotFoundError') info('Keine Auswahl getroffen.');
    else error(`Verbinden fehlgeschlagen: ${msg}`);
    if (/unsupported device/i.test(msg)) {
      info('Chrome hat das Gerät als klassisches Bluetooth (Audio) gewählt, nicht als BLE. In der Liste den BLE-Eintrag wählen: meist „AirohaBLE“ oder ein Eintrag ohne bzw. mit anderem Namen, nicht der Kopfhörer-Name.');
    }
    setConnected(false);
  }
}

async function readStatus(): Promise<void> {
  // Same read sequence as Flycc: device info, then settings (starts status push).
  try {
    await transport.send(requestInfo());
    await new Promise((r) => setTimeout(r, 150));
    await transport.send(requestSettings());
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

btn.connect.onclick = () => connect(false);
btn.connectAll.onclick = () => connect(true);
btn.disconnect.onclick = () => transport.disconnect();
btn.readStatus.onclick = () => readStatus();
btn.export.onclick = exportLog;
btn.clear.onclick = () => {
  entries.length = 0;
  logBody.replaceChildren();
};

if (!RaceTransport.supported()) {
  $('unsupported').hidden = false;
  btn.connect.disabled = true;
  btn.connectAll.disabled = true;
} else {
  info(`Bereit. RACE-Service: ${RACE_SERVICE}`);
}
