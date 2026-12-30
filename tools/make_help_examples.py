#!/usr/bin/env python3
"""Writes the example sentences of the help search (shared/help-examples.json) into RaceKit."""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
examples = json.loads((ROOT / "shared/help-examples.json").read_text())["examples"]
lines = [f"{topic}\t{text}" for topic, texts in examples.items() for text in texts]
assert not any(c in line for line in lines for c in '\\\n"#') and len(set(lines)) == len(lines)
(ROOT / "RaceKit/Sources/RaceKit/HelpExamples.swift").write_text(
    "// Written by tools/make_help_examples.py from shared/help-examples.json.\n\n"
    'let helpExamples = """\n' + "\n".join(lines) + '\n"""\n')
print(len(lines), "sentences")
