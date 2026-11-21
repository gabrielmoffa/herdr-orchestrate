#!/usr/bin/env bash
# Fake claude: fake-agent.sh <auto|deaf> <pane> <inbox>
# Appends each stdin line to <inbox>. auto: report working, sleep FAKE_TURN, report idle.
mode=$1 pane=$2 inbox=$3
while IFS= read -r line; do
  printf '%s\n' "$line" >> "$inbox"
  [ "$mode" = auto ] || continue
  herdr pane report-agent "$pane" --source fake --agent claude --state working >/dev/null 2>&1
  sleep "${FAKE_TURN:-1}"
  herdr pane report-agent "$pane" --source fake --agent claude --state idle >/dev/null 2>&1
done
