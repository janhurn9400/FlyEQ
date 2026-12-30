#!/usr/bin/env python3
"""Sends made-up pop-up signals into the Android emulator's simulated Bluetooth (netsim), for the floating
"FlyEQ Pop-up Test" button of the debug build. Nothing leaves this computer and no real Bluetooth is used.

    python3 tools/popup_beacons.py

The button connects through the emulator's developer connection (`adb reverse`) and sends one line of JSON:
{"signals": ["070F00…", "071901…"], "seconds": 10}. An empty list switches the signals off.
"""
import json, os, re, shutil, socketserver, subprocess, threading, time

PORT = 8737
SDK = os.environ.get("ANDROID_HOME") or os.path.expanduser("~/Library/Android/sdk")
NETSIM = shutil.which("netsim") or os.path.join(SDK, "emulator", "netsim")
ADB = shutil.which("adb") or os.path.join(SDK, "platform-tools", "adb")
PREFIX = "flyeq-tester-"
lock = threading.Lock()
timer = None


def netsim(*args):
    return subprocess.run([NETSIM, *args], capture_output=True, text=True, timeout=10)


def silence():
    for i in range(4):
        netsim("beacon", "remove", f"{PREFIX}{i}")


def check(request):
    """Only Apple proximity signals of a sensible size: the arguments go to another program."""
    signals, seconds = request["signals"], int(request.get("seconds", 10))
    if len(signals) > 4 or not 1 <= seconds <= 30:
        raise ValueError("too many signals or too long")
    for s in signals:
        if not re.fullmatch(r"07(?:[0-9A-F]{2}){4,26}", s):
            raise ValueError("not a pop-up signal")
    return signals, seconds


def send(signals, seconds):
    global timer
    with lock:
        if timer:
            timer.cancel()
        silence()
        for i, s in enumerate(signals):
            r = netsim("beacon", "create", "ble", f"{PREFIX}{i}", f"{PREFIX}chip{i}", "--address", f"02:00:00:00:10:0{i}",
                       "--advertise-mode", "200", "--manufacturer-data", "4C00" + s)
            if r.returncode:
                silence()
                raise RuntimeError(r.stderr.strip() or "netsim failed")
        if signals:
            timer = threading.Timer(seconds, lambda: send([], 1))
            timer.daemon = True
            timer.start()


def keep_reachable():
    """The app's port 8737 leads here, also after the emulator was restarted. `-e`: the emulator only, never a phone."""
    while True:
        subprocess.run([ADB, "-e", "reverse", f"tcp:{PORT}", f"tcp:{PORT}"], capture_output=True)
        time.sleep(5)


class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        try:
            signals, seconds = check(json.loads(self.rfile.readline(4096)))
            send(signals, seconds)
            answer = "ok"
        except Exception as e:  # the button shows it
            answer = f"error: {e}"
        print(answer, flush=True)
        self.wfile.write((answer + "\n").encode())


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


if __name__ == "__main__":
    if not os.path.exists(NETSIM):
        raise SystemExit("netsim not found: set ANDROID_HOME")
    with Server(("127.0.0.1", PORT), Handler) as server:  # this computer only
        threading.Thread(target=keep_reachable, daemon=True).start()
        print(f"Ready on port {PORT}. Ctrl+C ends it.", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass
        finally:
            silence()
