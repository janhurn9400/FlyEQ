// Web Serial transport for the Airoha RACE protocol over a Classic Bluetooth
// RFCOMM/SPP service (Chrome / Edge / Brave 117+, desktop and Android).
//
// This is the "Milestone 0" path from docs/web-control-scope.md: the primary
// desktop transport. It opens the SAME SPP service-class UUID that FlyEQ already
// uses for its Android RFCOMM transport, so the RACE-over-SPP path is proven
// inside FlyEQ — we only add a browser way to reach it. Read-only by default:
// nothing is sent unless the UI asks, and every outgoing frame passes the guard.

import { RaceStream, checkOutgoing, hex } from './race';
import type { TransportEvents } from './ble';

// Airoha RACE over RFCOMM/SPP. Identical to FlyEQ Android and AirReps Studio's
// Web Serial path (a custom service class, allowed by Chrome 117+).
export const AIROHA_RACE_SPP_UUID = '00000000-0000-0000-0099-aabbccddeeff';
const BAUD_RATE = 115200;

export class SerialTransport {
  private port?: SerialPort;
  private reader?: ReadableStreamDefaultReader<Uint8Array>;
  private stream = new RaceStream();
  private open = false;
  private closedNotified = false;

  constructor(private ev: TransportEvents) {}

  static supported(): boolean {
    return typeof navigator !== 'undefined' && !!navigator.serial;
  }

  get connected(): boolean {
    return this.open;
  }

  get deviceName(): string {
    return 'Serial (RFCOMM)';
  }

  async connect(): Promise<void> {
    this.closedNotified = false;
    // Only earbuds advertising the Airoha RACE SPP service class show up in the
    // picker; the allow-list lets Chrome open that custom service class.
    this.port = await navigator.serial.requestPort({
      filters: [{ bluetoothServiceClassId: AIROHA_RACE_SPP_UUID }],
      allowedBluetoothServiceClassIds: [AIROHA_RACE_SPP_UUID],
    });
    this.ev.info(`Port selected. Opening at ${BAUD_RATE} baud …`);
    await this.port.open({ baudRate: BAUD_RATE });
    this.open = true;
    this.stream.reset();
    this.ev.info('Port open. Listening …');
    void this.readLoop();
  }

  /** Sends one frame. Only frames the guard allows ever leave the app. */
  async send(frame: Uint8Array): Promise<void> {
    const g = checkOutgoing(frame);
    if (!g.ok) throw new Error(`Blocked: ${g.reason}`);
    if (!this.port?.writable) throw new Error('Port is not writable');
    const writer = this.port.writable.getWriter();
    try {
      await writer.write(frame.slice());
    } finally {
      writer.releaseLock();
    }
    this.ev.tx(frame);
  }

  async disconnect(): Promise<void> {
    this.open = false;
    try {
      await this.reader?.cancel();
    } catch {
      /* already gone */
    }
    try {
      await this.port?.close();
    } catch {
      /* already closed */
    }
    this.notifyClosed();
  }

  private async readLoop(): Promise<void> {
    if (!this.port?.readable) {
      this.ev.info('Port is not readable.');
      this.notifyClosed();
      return;
    }
    this.reader = this.port.readable.getReader();
    try {
      for (;;) {
        const { value, done } = await this.reader.read();
        if (done) break;
        if (!value || !value.length) continue;
        const chunk = value instanceof Uint8Array ? value : new Uint8Array(value);
        const items = this.stream.feed(chunk);
        if (!items.length) this.ev.info(`Fragment received, waiting for the rest: ${hex(chunk)}`);
        for (const item of items) this.ev.rx(item, chunk);
      }
    } catch (e) {
      this.ev.info(`Read ended: ${e instanceof Error ? e.message : String(e)}`);
    } finally {
      try {
        this.reader?.releaseLock();
      } catch {
        /* lock already released */
      }
      this.reader = undefined;
      this.notifyClosed();
    }
  }

  private notifyClosed(): void {
    if (this.closedNotified) return;
    this.closedNotified = true;
    this.open = false;
    this.port = undefined;
    this.ev.disconnected();
  }
}
