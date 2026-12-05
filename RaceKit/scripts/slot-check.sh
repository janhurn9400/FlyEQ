#!/bin/zsh
# Device check of the Swift slot path (racekit-demo): preset select with slots present, save/reset on slot 4, back to slot 2.
cd ${0:A:h}/..
for a in "eq hifi" "slot-test 4" "slot-select 2" "status"; do
  echo "==== $a"
  .build/debug/racekit-demo ${=a} 2>&1 | grep -E "^Platz|EQ-Auswahl|EQ-Preset|Fehler|gespeichert|flach|aktiv"
done
