# FlyEQ for Windows

Native Windows app (C#, WinUI 3, Windows App SDK). Same protocol and behaviour as the Android app; the transport is
Bluetooth RFCOMM/SPP like Flycc Android (`00000000-0000-0000-0099-AABBCCDDEEFF`).

**Status: first version, not released.** Tested in demo mode and, through the Mac bridge, with real AB1571AM buds (battery, settings, noise control) in a Windows 11 ARM VM.
RFCOMM on a real PC has not been tried yet.

| Folder | What |
|---|---|
| `RaceCore/` | Protocol (.NET 9 library), a port of `android/race`: framing, Flycc settings, allowlist (`OutgoingGuard`), session, Airoha PEQ, EQ fit, slots, custom EQs, mock buds, TCP bridge client |
| `RaceCore.Tests/` | xUnit tests against `shared/fixtures/` (the Airoha PEQ vectors bit-exact) |
| `FlyEQ/` | The app: overview (battery, noise control), equalizer (presets, custom EQs live over `0x0E03`), settings, notification area icon with a flyout |

## Build

Needs the .NET 9 SDK on Windows (no Visual Studio). The app is unpackaged and self-contained, so the output folder runs as is.

```bash
cd windows/RaceCore.Tests && dotnet test
```

```bash
cd windows/FlyEQ && dotnet build -c Release -r win-arm64 -p:Platform=ARM64
```

```bash
cd windows/FlyEQ && dotnet build -c Release -r win-x64 -p:Platform=x64
```

Both builds work from either machine type.

## Run

| Argument | Effect |
|---|---|
| `-demo` | Simulated buds, no Bluetooth |
| `-bridge <host[:port]>` | Use the Mac bridge (default port 47100) |
| `-tray` | Start in the notification area only |
| `-page equalizer\|settings`, `-editor`, `-flyout` | Open a page, the editor of the first custom EQ, or the flyout (screenshots, testing) |

Without arguments the connection chosen in Settings is used (Bluetooth by default). Data lives in `%LOCALAPPDATA%\FlyEQ`.

## Testing against real buds from a Mac (Parallels)

A VM has no Bluetooth of its own, so the Mac lends its connection:

```bash
cd RaceKit && swift run racekit-demo bridge
```

Run it in Terminal (it needs Terminal's Bluetooth permission), with the buds connected to the Mac and Flycc closed.
It listens only on the Parallels host-only address (`bridge100`, usually `10.211.55.2`), never on every interface,
and checks every frame from the VM with `OutgoingGuard` before it reaches the buds. In the VM start
`FlyEQ.exe -bridge 10.211.55.2`, or pick "Mac bridge" in Settings.

## Not yet

RFCOMM on real hardware, saving to the buds' slots (the session supports it, the UI doesn't offer it yet), sharing,
hearing test, Find My Sound, battery history, diagnostics, German localization, single instance, release builds in CI.
