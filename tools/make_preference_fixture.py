#!/usr/bin/env python3
"""Writes shared/fixtures/preference-search.json: answer sequences for "Find my sound" and what the search must do.

The pairs and results come from an independent Python version of the search (below), so the Swift and Kotlin
implementations are checked against it rather than against each other. Rules (see RaceKit/PreferenceSearch.swift):
every comparison is the current setting (first) against one change (second). Per control: 0 against +6; if 0 won,
0 against +3; then 0 against -6; if 0 won, 0 against -3. Once a full 6 dB step won, 6 against 3 ("no difference"
keeps 6). "No difference" against a full step ends the control at 0. Controls are interleaved (fewest answers
first, ties bass, vocals, treble). "skip" (hard to hear right now) sets a control's comparison aside once: it counts as
an answer for the order and comes again unchanged; a second skip of that control counts as "same". Then the first two comparisons that moved a control are played again; a different
answer halves that control toward 0; a skipped check keeps it.

Level matching: loudness = power mean of the curve weighted with K-weighting (ITU-R BS.1770 pre-filter as analog
curves) times a music-like spectrum (pink, first-order roll-off above 4 kHz), on PEQFit's 96-point grid; the louder
side of a pair is trimmed down to the quieter one (rounded to 0.01 dB).
"""
import json
import math
from pathlib import Path

AXES = 3
CHECKS = 2
SKIPS = 1


def run(answers):
    tone = [0.0, 0.0, 0.0]
    # (kind, sign): kind is "full" (0 vs 6), "gentle" (0 vs 3), "refine" (6 vs 3) or "done"
    stage = [("full", 1)] * AXES
    count = [0] * AXES
    skips = [SKIPS] * AXES
    moves = []  # (pair, answer)
    checks = []
    pairs = []

    def current():
        open_axes = [a for a in range(AXES) if stage[a][0] != "done"]
        if open_axes:
            axis = min(open_axes, key=lambda a: (count[a], a))
            kind, sign = stage[axis]
            change = {"full": 6, "gentle": 3, "refine": 3}[kind] * sign
            second = list(tone)
            second[axis] = float(change)
            return (axis, list(tone), second, False)
        if len(checks) < min(CHECKS, len(moves)):
            axis, first, second, _ = moves[len(checks)][0]
            return (axis, first, second, True)
        return None

    for a in answers:
        p = current()
        assert p is not None, "more answers than comparisons"
        pairs.append(p)
        axis, first, second, is_check = p
        if is_check:
            ok = a == "skip" or moves[len(checks)][1] == a
            checks.append(ok)
            if not ok:
                tone[axis] = float(math.trunc(tone[axis] / 2))
            continue
        count[axis] += 1
        if a == "skip":
            if skips[axis] > 0:
                skips[axis] -= 1
                continue
            a = "same"
        kind, sign = stage[axis]
        if kind == "full":
            if a == "second":
                tone[axis] = 6.0 * sign
                stage[axis] = ("refine", sign)
                moves.append((p, a))
            elif a == "first":
                stage[axis] = ("gentle", sign)
            else:
                stage[axis] = ("done", 0)
        elif kind == "gentle":
            if a == "second":
                tone[axis] = 3.0 * sign
                stage[axis] = ("done", 0)
                moves.append((p, a))
            elif sign > 0:
                stage[axis] = ("full", -1)
            else:
                stage[axis] = ("done", 0)
        elif kind == "refine":
            if a == "second":
                tone[axis] = 3.0 * sign
            stage[axis] = ("done", 0)
    assert current() is None, "search not finished"
    return pairs, tone, checks


CASES = [
    ("no difference anywhere", ["same", "same", "same"]),
    # The report that led to "current against one change": overdone bass on one side, "less" on the other.
    # Keeping what plays must end at 0, not at -6.
    ("bass already right: keeps what plays",
     ["first", "same", "same", "first", "first", "first"]),
    ("more bass, refined to 3; neutral vocals; less treble, consistent",
     ["second", "same", "first", "second", "first", "first", "second", "second", "second"]),
    ("+6 too much, +3 wanted",
     ["first", "same", "same", "second", "second"]),
    ("bass answered differently the second time",
     ["second", "second", "same", "first", "first", "first", "second"]),
    ("less bass, more treble, no difference between 6 and 3",
     ["first", "same", "second", "first", "same", "second", "same", "second", "second"]),
    ("only one preference, so only one check", ["same", "same", "second", "first", "first"]),
    # A quiet passage during the bass comparison: set aside, vocals and treble first, then bass again.
    ("bass hard to hear, asked again later",
     ["skip", "same", "same", "second", "second", "second"]),
    ("skipped twice: the second skip counts as no difference",
     ["skip", "same", "same", "skip"]),
    ("a skipped check keeps the answer", ["second", "same", "same", "first", "skip"]),
]


GRID = [20 * 1000 ** (i / 95) for i in range(96)]


def weight(f):
    x, q = f / 38.13547, 0.500327
    high_pass = 10 * math.log10(x ** 4 / ((1 - x * x) ** 2 + (x / q) ** 2))
    y = (f / 1681.97) ** 2
    shelf = 3.99984 * y / (1 + y)
    music = -10 * math.log10(1 + (f / 4000) ** 2)
    return 10 ** ((high_pass + shelf + music) / 10)


def loudness(curve):
    w = [weight(f) for f in GRID]
    return 10 * math.log10(sum(a * 10 ** (g / 10) for a, g in zip(w, curve)) / sum(w))


def trims(first, second):
    d = loudness(first) - loudness(second)
    r = lambda v: round(v * 100) / 100
    return (r(-d), 0.0) if d > 0 else (0.0, r(d))


def bell(center, gain, width_oct):
    return [gain * math.exp(-0.5 * (math.log2(f / center) / width_oct) ** 2) for f in GRID]


LOUDNESS = [
    ("flat +2", [2.0] * 96),
    ("bass bell +6", bell(60, 6, 1.2)),
    ("mids bell +6", bell(1000, 6, 1.5)),
    ("treble bell +6", bell(8000, 6, 1.2)),
    ("sub-bass only +6", [6.0 if f < 40 else 0.0 for f in GRID]),
    ("treble bell -6", bell(8000, -6, 1.2)),
]


def main():
    flat = [0.0] * 96
    level = []
    for name, curve in LOUDNESS:
        t = trims(curve, flat)
        level.append({"name": name, "curve": [round(g, 6) for g in curve], "loudness": round(loudness(curve), 6),
                      "trims": list(t)})
        print(f"{name}: loudness {loudness(curve):.3f}, trims {t}")
    cases = []
    for name, answers in CASES:
        pairs, tone, checks = run(answers)
        cases.append({
            "name": name,
            "answers": answers,
            "pairs": [[axis, first, second, check] for axis, first, second, check in pairs],
            "tone": tone,
            "checks": checks,
        })
        print(f"{name}: {len(pairs)} pairs, tone {tone}, checks {checks}")
    out = {
        "about": "PreferenceSearch (Find my sound), generated by tools/make_preference_fixture.py: answers in "
                 "logic order (first = keep the current setting, second = take the change, same, skip = hard to "
                 "hear, ask later), sides all unswapped. pairs: [axis, first, second, isCheck] in the order they are played. "
                 "Tone = bass, vocals, treble in dB.",
        "cases": cases,
        "loudness": level,
    }
    path = Path(__file__).resolve().parent.parent / "shared/fixtures/preference-search.json"
    path.write_text(json.dumps(out, indent=1) + "\n")


if __name__ == "__main__":
    main()
