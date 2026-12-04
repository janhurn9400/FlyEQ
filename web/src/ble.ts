// Web Bluetooth transport for the RACE GATT service.

import { RaceStream, StreamItem, checkOutgoing, hex } from './race';

export const RACE_SERVICE = '5052494d-2dab-0341-6972-6f6861424c45';

export interface TransportEvents {
  info(text: string): void;
  rx(item: StreamItem, raw: Uint8Array): void;
  tx(frame: Uint8Array): void;
  disconnected(): void;
}

function props(c: BluetoothRemoteGATTCharacteristic): string {
  const p = c.properties;
  return (
    [
      p.read && 'read',
      p.write && 'write',
      p.writeWithoutResponse && 'writeNoResp',
      p.notify && 'notify',
      p.indicate && 'indicate',
    ]
      .filter(Boolean)
      .join(', ') || '–'
  );
}

export class RaceTransport {
  private device?: BluetoothDevice;
  private rxChar?: BluetoothRemoteGATTCharacteristic;
  private txChar?: BluetoothRemoteGATTCharacteristic;
  private stream = new RaceStream();

  constructor(private ev: TransportEvents) {}

  static supported(): boolean {
    return typeof navigator !== 'undefined' && !!navigator.bluetooth;
  }

  get connected(): boolean {
    return !!this.device?.gatt?.connected && !!this.rxChar;
  }

  get deviceName(): string {
    return this.device?.name ?? '?';
  }

  async connect(showAll: boolean): Promise<void> {
    const options: RequestDeviceOptions = showAll
      ? { acceptAllDevices: true, optionalServices: [RACE_SERVICE] }
      : { filters: [{ services: [RACE_SERVICE] }, { namePrefix: 'Airoha' }], optionalServices: [RACE_SERVICE] };
    this.device = await navigator.bluetooth.requestDevice(options);
    this.device.addEventListener('gattserverdisconnected', this.onDisconnected);
    this.ev.info(`Gerät gewählt: ${this.device.name ?? '(ohne Namen)'} (id ${this.device.id}, Modus: ${showAll ? 'alle Geräte' : 'Filter'}). Verbinde GATT …`);

    const server = await this.device.gatt!.connect();
    const service = await server.getPrimaryService(RACE_SERVICE);
    const chars = await service.getCharacteristics();
    for (const c of chars) this.ev.info(`Characteristic ${c.uuid} [${props(c)}]`);

    this.rxChar = chars.find((c) => c.properties.notify || c.properties.indicate);
    this.txChar = chars.find((c) => c.properties.writeWithoutResponse || c.properties.write);
    if (!this.rxChar) throw new Error('Keine Notify-Characteristic im RACE-Service gefunden');
    this.ev.info(`RX = ${this.rxChar.uuid}, TX = ${this.txChar?.uuid ?? 'keine'}`);

    this.stream.reset();
    this.rxChar.addEventListener('characteristicvaluechanged', this.onValue);
    await this.rxChar.startNotifications();
    this.ev.info('Notifications aktiv. Höre zu …');
  }

  /** Sends one frame. Only frames the guard allows ever leave the app. */
  async send(frame: Uint8Array): Promise<void> {
    const g = checkOutgoing(frame);
    if (!g.ok) throw new Error(`Blockiert: ${g.reason}`);
    if (!this.txChar) throw new Error('Keine TX-Characteristic');
    const buf = frame.slice().buffer as ArrayBuffer;
    if (this.txChar.properties.writeWithoutResponse) await this.txChar.writeValueWithoutResponse(buf);
    else await this.txChar.writeValueWithResponse(buf);
    this.ev.tx(frame);
  }

  async disconnect(): Promise<void> {
    try {
      await this.rxChar?.stopNotifications();
    } catch {
      /* already gone */
    }
    this.device?.gatt?.disconnect();
  }

  private onValue = (e: Event) => {
    const v = (e.target as BluetoothRemoteGATTCharacteristic).value!;
    const raw = new Uint8Array(v.buffer, v.byteOffset, v.byteLength).slice();
    const items = this.stream.feed(raw);
    if (!items.length) this.ev.info(`Fragment empfangen, warte auf Rest: ${hex(raw)}`);
    for (const item of items) this.ev.rx(item, raw);
  };

  private onDisconnected = () => {
    this.rxChar = undefined;
    this.txChar = undefined;
    this.ev.disconnected();
  };
}
