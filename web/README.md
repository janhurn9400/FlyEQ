# FlyEQ web — Milestone 0 (connect proof)

A minimal, **read-only** browser page to prove the web transports from
[`docs/web-control-scope.md`](../docs/web-control-scope.md) actually reach our earbuds.
It shares the protocol core (`src/race/`: framing, decode, allowlist) with RaceKit and
`android/race`, tested against the same `shared/fixtures/`.

> This is a connect proof, not the product. It sends nothing except the two read-only
> requests Flycc itself sends on connect (device info + settings); every outgoing frame
> still passes the allowlist in `src/race/guard.ts`. No setting is changed, no write command.

## Two transports

- **Serial (RFCOMM)** — the primary path. Web Serial opens the Airoha RACE SPP service class
  `00000000-0000-0000-0099-aabbccddeeff` (the same UUID FlyEQ uses on Android). Needs
  **Chrome / Edge / Brave 117+** on desktop, or Chrome / Edge on Android.
- **Bluetooth (BLE)** — a fallback. Web Bluetooth GATT to the RACE service
  `5052494d-2dab-0341-6972-6f6861424c45`. Can stall on macOS for some units.

Safari and Firefox support neither; the relevant buttons stay disabled there.

## Run it

```bash
cd web
npm install
npm run dev
```

Then open the printed `http://localhost:5173` in Chrome, Edge or Brave. Web Serial / Web
Bluetooth need a secure context — `localhost` counts, a `file://` path does not.

Before connecting, **fully quit Flycc** (the buds allow only one control connection). On macOS,
grant Chrome the Bluetooth permission (System Settings → Privacy & Security → Bluetooth).

1. Click **Connect (Serial · RFCOMM)** and pick the earbuds in the browser picker.
2. Click **Read status (read-only)** — battery (L/R/case) and noise control should appear, and
   the raw + decoded frames show in the packet log.
3. **Export log** saves the session as `.jsonl` for sharing a result.

If Serial fails to find the buds, try **Connect (Bluetooth · BLE)** (or "show all devices").

## What a successful proof looks like

The packet log fills with `RX` RACE frames and the battery tiles update. That confirms
**AB1571AM is reachable over Web Serial** (the open question in the scope) and that our decode
works unchanged in the browser. Report back which transport worked and on which OS/browser.

## Build & test

```bash
npm test     # vitest against shared/fixtures
npm run build # tsc --noEmit + vite build (output in dist/, .gitignored)
```
