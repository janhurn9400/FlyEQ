#!/usr/bin/env python3
"""Checks that the flap of the soft case touches neither the headband, the ear cups nor the case on its way, and never leans back.

Side view only (y down, z to the viewer), in the case's own place. Reads the baked meshes; run it after every change to
smartcase.h, the headphones or the flap's way in CaseScene (Swift and Kotlin), whose numbers are repeated in `pose` and `meeting`.
"""
import math
import struct
import sys
from pathlib import Path

MODELS = Path(__file__).resolve().parents[2] / "shared/assets/models"
FLAP = (8, 33.45, 40.2, 33.45, 44)  # as in BudsModel.metal and model.vert
BASE = (21, -56.2)
SEAT = 7  # the case rests this much lower than the headphones
HALF = 2.2  # half the flap's thickness
REACH = 11


def load(name):
    data = (MODELS / f"{name}.mesh").read_bytes()
    for i in range(struct.unpack_from("<i", data)[0]):
        v = struct.unpack_from("<6h2BH", data, 12 + i * 16)
        yield v[0] / 64, v[1] / 64, v[2] / 64, v[7]


def curve(base, first, second, curl, step=3):
    """The middle line of the flap, the same folding as `roll` in the shaders."""
    y, z = BASE
    points = [(y, z)]
    for length, fold in zip(FLAP, (0, first, (first + second) / 5, second, 0)):
        n = max(1, round(length / step))
        turn = (fold + curl * length / sum(FLAP)) / n
        for _ in range(n):
            base += turn / 2
            y -= math.cos(base) * length / n
            z += math.sin(base) * length / n
            base += turn / 2
            points.append((y, z))
    return points


def field(points):
    """Distance to the nearest point, on a grid of 1."""
    near = {}
    for y, z in {(round(y), round(z)) for y, z in points}:
        for a in range(-REACH, REACH + 1):
            for b in range(-REACH, REACH + 1):
                key, d = (y + a, z + b), math.hypot(a, b)
                if d < near.get(key, REACH):
                    near[key] = d
    return near


def step(t, a=0.0, b=1.0):
    t = min(max((t - a) / (b - a), 0), 1)
    return t * t * (3 - 2 * t)


def pose(way):
    """`flap` in CaseScene."""
    s = step(way, 0.55, 1)
    u = 1 - s
    poses = (-0.26, 0, 0.2, 0.42), (-0.01, 0.14, 1.14, 1.45), (-0.01, 1.06, 1.03, 0.16), (0, 1.309, 1.309, 0)
    return tuple(sum(w * p[k] for w, p in zip((u ** 3, 3 * u * u * s, 3 * u * s * s, s ** 3), poses)) for k in range(4))


def smoother(t, a, b):
    t = min(max((t - a) / (b - a), 0), 1)
    return t ** 3 * (10 - 15 * t + 6 * t * t)


def meeting(way):
    """Where a point (y, z) of the headphones is for someone who sits in the case: `near`, `lean` in CaseScene."""
    near = smoother(way, 0, 0.8)
    lean = 1 - step(near, 0.42, 0.883)
    a = math.radians(14 * lean)

    def place(y, z):
        y, z = y - SEAT - 650 * (1 - near) - 70, z + 8 * lean + 20
        return y * math.cos(a) + z * math.sin(a) + 70, z * math.cos(a) - y * math.sin(a) - 20
    return place


def turned(points, way):
    """The ear cups on their hinges (`hinge` and `lean` in CaseScene), those behind or in front of the flap."""
    s, c, a = math.sin(0.4962), math.cos(0.4962), math.radians(90 * step(smoother(way, 0, 0.8), 0.42, 0.883))
    for x, y, z in points:
        along, across = (x + 113) * s + (y - 17) * c, (x + 113) * c - (y - 17) * s
        across, z = across * math.cos(a) + z * math.sin(a), z * math.cos(a) - across * math.sin(a)
        x = -113 + along * s + across * c
        if abs(x) < 82:
            yield 17 + along * c - across * s, z


def gap(near, points):
    return min(near.get((round(y), round(z)), REACH) for y, z in points) - HALF


def main():
    phones = list(load("headphones"))
    # Headband and rods as wide as the flap and a little more; the flap grows out of the case at its base.
    band = [(y, z) for x, y, z, part in phones if part in (3, 7, 8) and abs(x) < 82][::2]
    cups = [(x, y, z) for x, y, z, part in phones if part in (5, 6)][::2]
    case = field([(y, z) for x, y, z, _ in load("smart_case") if abs(x) < 78 and y < 70])
    worst, ahead, back = {}, None, 0
    settled = None
    for i in range(101):
        way = 0.01 * i
        points = curve(*pose(way))
        if way < 0.805 or settled is None:
            place = meeting(way)
            settled = field([place(*p) for p in band]), field([place(y, z) for y, z in turned(cups, way)])
        for name, g in (("headband", gap(settled[0], points)), ("ear cups", gap(settled[1], points[6:])), ("case", gap(case, points[6:]))):
            worst[name] = min(worst.get(name, (REACH, 0)), (g, way))
        # The tip goes forward all the time until it is in front of the case.
        tip = points[-1][1]
        if ahead is not None and ahead < 25:
            back = max(back, ahead - tip)
        ahead = max(tip, ahead if ahead is not None else tip)
    for name, (g, way) in worst.items():
        print(f"{name}: {g:.1f} units at the closest, {way:.2f} of the way")
    print(f"tip: goes back by {back:.1f}")
    sys.exit(0 if min(g for g, _ in worst.values()) >= 0 and back < 0.1 else 1)


if __name__ == "__main__":
    main()
