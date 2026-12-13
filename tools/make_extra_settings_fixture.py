#!/usr/bin/env python3
"""Writes shared/fixtures/extra-settings.json: settings arrays and what ExtraSetting.read must show for them.

Read-only settings from Flycc's 0A array (ids and names from AirReps Studio, MIT, which cites Flycc's SettingFragment).
The expected values come from this independent Python version, so RaceKit and android/race are checked against it
rather than against each other. Two arrays are real (AB1571AM S705 from the Flycc iOS capture, Max V3 TB H25 from the
tester's report), the rest are made up to reach every branch.
"""
import json
from pathlib import Path

PRESS_AND_HOLD = ["Voice Control", "ANC / Transparency", "ANC / Off / Transparency", "Off / Transparency / Adaptive",
                  "Off / Adaptive / ANC", "Transparency / Adaptive / ANC", "Off / Transparency", "Off / Adaptive",
                  "Off / ANC", "Transparency / Adaptive", "Adaptive / ANC", "Off / Transparency / Adaptive / ANC"]
DOUBLE_TAP = ["Voice Control", "Play / Pause", "Next Track", "Previous Track", "Off"]
TRIPLE_TAP = ["Off", "ANC / Transparency", "ANC / Off / Transparency"]
FIVE_TAPS = ["Off", "Low-latency mode on/off"]
ANC_BUTTON = ["ANC / Off", "Transparency / Off", "ANC / Transparency", "ANC / Off / Transparency"]
CROWN = ["Back to Front", "Front to Back"]

# (key, index), in the order the apps list them.
SETTINGS = [("doubleTapLeft", 4), ("doubleTapRight", 5), ("pressAndHoldLeft", 6), ("pressAndHoldRight", 7),
            ("tripleTapLeft", 12), ("tripleTapRight", 13), ("fiveTapsLeft", 14), ("fiveTapsRight", 15),
            ("touchWhileWorn", 30), ("inEarSensitivityLeft", 31), ("inEarSensitivityRight", 32),
            ("heySiri", 2), ("connectionPopup", 3), ("caseChime", 23), ("headGestures", 34), ("multipoint", 36),
            ("multipointSwitching", 21), ("adaptiveANC", 28), ("vividTransparency", 29),
            ("digitalCrown", 24), ("ancButton", 25)]
STEM = {"doubleTapLeft", "doubleTapRight", "pressAndHoldLeft", "pressAndHoldRight", "tripleTapLeft", "tripleTapRight",
        "inEarSensitivityRight"}


def named(lst, v):
    return lst[v] if v < len(lst) else f"value {v}"


def decode(key, v):
    if key.startswith("doubleTap"): return named(DOUBLE_TAP, v)
    if key.startswith("pressAndHold"): return named(PRESS_AND_HOLD, v)
    if key.startswith("tripleTap"): return named(TRIPLE_TAP, v)
    if key.startswith("fiveTaps"): return named(FIVE_TAPS, v)
    if key == "ancButton": return named(ANC_BUTTON, v)
    if key == "digitalCrown": return CROWN[v] if v <= 1 else f"value {v}"
    if key == "connectionPopup": return "On" if v == 0 else "Off"
    if key in ("heySiri", "caseChime", "touchWhileWorn"): return {1: "On", 0: "Off"}.get(v, f"value {v}")
    if key in ("adaptiveANC", "vividTransparency"): return "On" if v else "Off"
    if key.startswith("inEarSensitivity"): return f"{v} %" if v <= 100 else None
    if key == "headGestures":
        return "Off" if not v & 0x10 else ("On, shake to accept" if v & 0x0F == 1 else "On, nod to accept")
    if key == "multipoint": return {1: "On", 2: "Off"}.get(v)
    if key == "multipointSwitching": return {0: "Smart", 1: "Normal"}.get(v)
    raise KeyError(key)


def read(settings, info):
    s = bytes.fromhex(settings)
    if len(s) <= 10 or s[0] != 0x0A or s[3] > 1:
        return []
    project = flags1 = flags2 = None
    if info:
        i = bytes.fromhex(info)
        if len(i) >= 3 and i[0] == 0x09:
            project, flags1 = i[1], i[2]
            if len(i) > 7 and (i[1] != 0 or i[7] != 0):
                flags2 = i[7]
    is_max = project in (0x80, 0x81)

    def allows(key):
        if key in ("digitalCrown", "ancButton"): return is_max
        if key in STEM: return not is_max
        if key.startswith("fiveTaps"): return not is_max and (flags1 is None or flags1 & 0x10 != 0)
        if key == "heySiri": return flags1 is None or flags1 & 0x01 != 0
        if key == "connectionPopup": return flags2 is None or flags2 & 0x10 != 0
        if key == "multipointSwitching": return flags2 is None or flags2 & 0x04 != 0
        return True

    out = []
    for key, idx in SETTINGS:
        if len(s) <= idx or s[idx] == 0xFF or not allows(key):
            continue
        text = decode(key, s[idx])
        if text is not None:
            out.append([key, text])
    return out


def made_up(values, length=40):
    """A Flycc-shaped array: 0A, wear detection on, everything else 0xFF unless given."""
    b = [0xFF] * length
    b[0], b[1], b[10] = 0x0A, 1, 0x52
    for i, v in values.items():
        b[i] = v
    return bytes(b).hex()


def main():
    cases = [
        ("AB1571AM (Pro 2 V5.3 TB, S705), the maintainer's buds, Flycc iOS capture 2026-12-03",
         "0a0100000201020201035200010101010164642001000100000000ffffff01ffff0200ffff00ff", "0991ad636321001b005c5e0105"),
        ("Max V3 TB (H25), tester's report 2026-12-11",
         "0a010000020102020101300001010101014b4b000100010100020005ffff01", "0981af636305005c004f5e0000"),
        ("Made up, no info answer: only the 0xFF rule, unnamed values, every branch",
         made_up({2: 0, 3: 1, 4: 0xFF, 5: 11, 6: 10, 7: 5, 12: 1, 13: 2, 14: 2, 15: 1, 21: 1, 23: 1, 24: 3, 28: 0,
                  29: 7, 30: 0x55, 31: 0xC8, 32: 17, 34: 0x11, 36: 1}), None),
        ("Made up, nod to accept, multipoint off and an unknown multipoint byte hiding the row",
         made_up({2: 1, 3: 0, 34: 0x12, 36: 2, 21: 5}), "0991ad636321001f"),
        ("Made up, one-mic Max (H20) with five taps allowed by flags1 but hidden on headphones",
         "0a01000101010303010130000101010101646400010001010001010301000032ff12020000", "098011636305000c"),
        ("Not the Flycc layout (pop-up byte 5)", "0a0100050201020201035200", None),
    ]
    out = {
        "_comment": "Read-only Flycc settings (RaceKit ExtraSetting.read, android/race ExtraSettings.read): settings array + "
                    "0x2100/09 info answer -> [key, text] in display order. Generated by tools/make_extra_settings_fixture.py.",
        "cases": [{"label": l, "settings": s, "info": i, "expect": read(s, i)} for l, s, i in cases],
    }
    path = Path(__file__).resolve().parent.parent / "shared/fixtures/extra-settings.json"
    path.write_text(json.dumps(out, indent=1, ensure_ascii=False) + "\n")
    for c in out["cases"]:
        print(c["label"], c["expect"])


if __name__ == "__main__":
    main()
