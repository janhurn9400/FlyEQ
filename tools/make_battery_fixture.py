#!/usr/bin/env python3
"""Writes shared/fixtures/battery-history.json: battery logs and what BatteryHistory must make of them.

The expected values come from an independent Python version of the algorithm (below), so the Swift and Kotlin
implementations are checked against it rather than against each other. Rules (see RaceKit/BatteryHistory.swift):
drain counts between level changes, only from 95 % down; stretches break on charging, a missing level, a gap over
15 minutes, a rising level or a noise mode change; a rate needs at least 20 % of drain.
"""
import json
from pathlib import Path

MAX_GAP = 15 * 60
SAG = 95
MIN_PERCENT = 20
HEARTBEAT = 10 * 60
WEEK = 7 * 24 * 3600
T0 = 1_796_000_000  # a fixed start, Dec 2026

ANC, OFF, TRANSPARENCY = 2, 1, 3


def lvl(s, side):
    return s.get({"left": "l", "right": "r", "case": "c"}[side])


def chg(s, side):
    return s.get({"left": "lc", "right": "rc", "case": "cc"}[side], False)


def drains(samples, side):
    out = []
    first = last = level = noise = prev_t = None

    def close():
        nonlocal first, last, level
        if first and last and last[1] < first[1] and last[0] > first[0]:
            out.append({"start": first[0], "end": last[0], "percent": first[1] - last[1], "noise": noise})
        first = last = level = None

    for s in samples:
        gap = prev_t is not None and s["t"] - prev_t > MAX_GAP
        prev_t = s["t"]
        now = lvl(s, side)
        if now is None or chg(s, side):
            close()
            continue
        if gap or s.get("n") != noise or (level is not None and now > level):
            close()
            noise = s.get("n")
        if level is not None and now < level and now <= SAG:
            if first is None:
                first = (s["t"], now)
            else:
                last = (s["t"], now)
        level = now
    close()
    return out


def mpp(samples, side, noise=None, since=float("-inf"), until=float("inf")):
    ds = [d for d in drains(samples, side) if since < d["end"] <= until and (noise is None or d["noise"] == noise)]
    pct = sum(d["percent"] for d in ds)
    if pct < MIN_PERCENT:
        return None
    return sum((d["end"] - d["start"]) / 60 for d in ds) / pct


def rate(samples, side, noise):
    if noise is not None:
        r = mpp(samples, side, noise)
        if r is not None:
            return r
    return mpp(samples, side)


def main_noise(samples, side):
    pct = {}
    for d in drains(samples, side):
        if d["noise"] is not None:
            pct[d["noise"]] = pct.get(d["noise"], 0) + d["percent"]
    if not pct:
        return None
    return max(pct, key=lambda k: (pct[k], -k))


def weekly(samples, side):
    if not samples:
        return []
    start, end = samples[0]["t"], samples[-1]["t"]
    noise = main_noise(samples, side)
    out, t = [], start
    while t <= end:
        r = mpp(samples, side, noise, t, t + WEEK)
        if r is not None:
            out.append([t, r * 100 / 60])
        t += WEEK
    return out


def health(samples, side):
    w = weekly(samples, side)
    if not w or w[-1][0] - w[0][0] < 14 * 24 * 3600:
        return None
    return w[-1][1] / w[0][1] - 1


def cycles(samples, side):
    charged, prev, prev_t = 0, None, None
    for s in samples:
        now = lvl(s, side)
        if now is not None and prev is not None and now > prev and chg(s, side) and s["t"] - prev_t <= MAX_GAP:
            charged += now - prev
        prev, prev_t = now, s["t"]
    return charged / 100


def full_charge(samples, side):
    r = mpp(samples, side, main_noise(samples, side))
    if r is None:
        r = mpp(samples, side)
    return None if r is None else r * 100 / 60


def remaining(samples, left, right, noise):
    times = []
    for side, level in (("left", left), ("right", right)):
        if level is not None:
            r = rate(samples, side, noise)
            if r is not None:
                times.append(level * r * 60)
    return min(times) if times else None


# --- logs --------------------------------------------------------------------------------------------------------

def listen(t, minutes_left, minutes_right, frm, to, noise, case=80, step=60):
    """Both buds draining from `frm` to `to`, one sample a minute, each at its own pace."""
    out, ll, rl, tl, tr = [], frm, frm, t, t
    while ll > to or rl > to:
        if t - tl >= minutes_left * 60 and ll > to:
            ll -= 1
            tl = t
        if t - tr >= minutes_right * 60 and rl > to:
            rl -= 1
            tr = t
        out.append({"t": t, "l": ll, "r": rl, "c": case, "n": noise})
        t += step
    return out, t


def charge(t, frm, to, case=70, step=60):
    out = []
    for level in range(frm, to + 1):
        out.append({"t": t, "l": level, "r": level, "c": case, "lc": True, "rc": True, "n": ANC})
        t += step
    return out, t


def steady():
    s, _ = listen(T0, 6, 5, 100, 50, ANC)
    return s


def mixed():
    """ANC then transparency, a gap, a charge, a sample without the left bud."""
    a, t = listen(T0, 6, 6, 100, 70, ANC)
    b, t = listen(t, 4, 4, 70, 55, TRANSPARENCY)
    t += 40 * 60  # disconnected
    c, t = listen(t, 6, 6, 55, 40, ANC)
    d, t = charge(t, 40, 90)
    e = [{"t": t, "r": 90, "c": 60, "n": ANC}]
    f, t = listen(t + 60, 5, 5, 90, 60, ANC)
    return a + b + c + d + e + f


def aging():
    """Four weeks: the same ANC listening every few days, the battery lasting a little less each time."""
    out, t = [], T0
    pace = [7.2, 7.0, 6.8, 6.6, 6.5, 6.4, 6.3, 6.2, 6.1, 6.0, 5.9, 5.8]
    for i, p in enumerate(pace):
        s, t = listen(T0 + i * 3 * 24 * 3600, p, p * 0.9, 100, 40, ANC, step=180)
        out += s
        c, _ = charge(t + 3600, 40, 100, step=180)
        out += c
    return out


def recorded():
    """What `record` keeps from a raw push stream: repeats within the heartbeat are dropped."""
    raw = [
        {"t": T0, "l": 80, "r": 80, "c": 50, "n": ANC},
        {"t": T0 + 1, "l": 80, "r": 80, "c": 50, "n": ANC},
        {"t": T0 + 60, "l": 80, "r": 79, "c": 50, "n": ANC},
        {"t": T0 + 120, "l": 80, "r": 79, "c": 50, "n": ANC},
        {"t": T0 + 120 + HEARTBEAT, "l": 80, "r": 79, "c": 50, "n": ANC},
        {"t": T0 + 130 + HEARTBEAT, "l": 80, "r": 79, "c": 50, "n": OFF},
        {"t": T0 + 100, "l": 70, "r": 70, "c": 50, "n": ANC},  # older than the last: ignored
        {"t": T0 + 200 + HEARTBEAT},                           # nothing reported: ignored
    ]
    kept = []
    for s in raw:
        if s.get("l") is None and s.get("r") is None and s.get("c") is None:
            continue
        if kept:
            last = kept[-1]
            if s["t"] < last["t"]:
                continue
            same = all(s.get(k) == last.get(k) for k in ("l", "r", "c", "n")) and all(
                s.get(k, False) == last.get(k, False) for k in ("lc", "rc", "cc"))
            if same and s["t"] - last["t"] < HEARTBEAT:
                continue
        kept.append(s)
    return raw, [s["t"] for s in kept]


def expect(samples, now):
    sides = ("left", "right")
    return {
        "drains": {side: drains(samples, side) for side in sides},
        "minutesPerPercent": {side: mpp(samples, side) for side in sides},
        "minutesPerPercentANC": {side: mpp(samples, side, ANC) for side in sides},
        "fullCharge": {side: full_charge(samples, side) for side in sides},
        "health": {side: health(samples, side) for side in sides},
        "weekly": {side: weekly(samples, side) for side in sides},
        "cycles": {side: cycles(samples, side) for side in sides},
        "remaining": {"left": now[0], "right": now[1], "noise": now[2],
                      "seconds": remaining(samples, now[0], now[1], now[2])},
    }


def main():
    cases = []
    for name, samples, now in (
        ("steady", steady(), (50, 40, ANC)),
        ("mixed", mixed(), (60, 60, TRANSPARENCY)),
        ("aging", aging(), (100, 100, ANC)),
    ):
        cases.append({"name": name, "samples": samples, "expect": expect(samples, now)})
    raw, kept = recorded()
    out = {
        "_comment": "Generated by tools/make_battery_fixture.py; do not edit by hand.",
        "cases": cases,
        "record": {"pushes": raw, "keptTimes": kept},
    }
    path = Path(__file__).resolve().parent.parent / "shared/fixtures/battery-history.json"
    path.write_text(json.dumps(out, separators=(",", ":")) + "\n")
    for c in cases:
        e = c["expect"]
        print(c["name"], len(c["samples"]), "samples, mpp", e["minutesPerPercent"], "health", e["health"],
              "cycles", e["cycles"], "remaining", e["remaining"]["seconds"])


if __name__ == "__main__":
    main()
