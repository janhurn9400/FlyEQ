#!/bin/zsh
# CLI write test of the settings from the Flycc Android capture (2026-12-05): each one is backed up, set,
# read back and restored by race_cli.py set-option.
cd ${0:A:h}
for t in "press-left 50" "press-right 50" "press-timing 17" "wind-sensitivity 1" "end-call 1"; do
  echo "==== $t"
  .venv/bin/python race_cli.py set-option ${=t} --hold 4 --yes 2>&1 | grep -E "Index|Geänderte|Backup|Test |Abgelehnt|ERR"
done
