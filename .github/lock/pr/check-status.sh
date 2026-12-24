#!/usr/bin/env bash
# Checks that a STATUS.md keeps the format the initiative dashboard reads (Process P-9 § 6
# (2)): the title "# Status", a "Last update: YYYY-MM-DD" line with a date, and the headings
# Phase, Current focus, Next step and Blockers, each exactly once and in that order, written
# exactly so. Headings after Blockers are allowed. From the template's tools/check-status.sh.
# Usage: bash tools/pr/check-status.sh FILE [NAME]     NAME is what the messages call the file
# Exit status: 0 the format is right; 1 it is not, or the file cannot be read, with every
# problem on stderr; 2 a wrong call. merge-pr.sh runs it on a STATUS.md that a PR changes.
set -euo pipefail

HEADINGS=("Phase" "Current focus" "Next step" "Blockers")

if [ $# -lt 1 ] || [ $# -gt 2 ]; then
  echo "usage: check-status.sh FILE [NAME]" >&2
  exit 2
fi
NAME="${2:-$1}"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

PROBLEMS=0
problem() {
  echo "check-status: $NAME: $1" >&2
  PROBLEMS=$((PROBLEMS + 1))
}

check_file() {
  local file="$1" text="$WORK/text" h n line date last=0 complete=true in_order=true
  if [ ! -f "$file" ] || [ ! -r "$file" ]; then
    problem "cannot read"
    return
  fi
  tr -d '\r' <"$file" >"$text"
  grep -qx '# Status' "$text" || problem 'missing title "# Status"'
  date="$(sed -n 's/^Last update: \([0-9]\{4\}-[0-9]\{2\}-[0-9]\{2\}\)$/\1/p' "$text" | head -n 1)"
  if [ -n "$date" ]; then
    python3 -I -c 'import datetime, sys; datetime.date.fromisoformat(sys.argv[1])' "$date" 2>/dev/null ||
      problem "\"Last update: $date\" is not a date of the calendar"
  elif grep -qxF "Last update: YYYY-MM-DD" "$text"; then
    problem 'placeholder date "YYYY-MM-DD" is still there: set the date'
  else
    problem 'missing "Last update: YYYY-MM-DD" line'
  fi
  for h in "${HEADINGS[@]}"; do
    n="$(grep -cxF -- "## $h" "$text" || true)"
    if [ "$n" -eq 0 ]; then
      problem "missing heading \"## $h\""
      complete=false
    elif [ "$n" -gt 1 ]; then
      problem "heading \"## $h\" appears $n times"
      complete=false
    else
      line="$(grep -nxF -- "## $h" "$text" | cut -d: -f1)"
      [ "$line" -gt "$last" ] || in_order=false
      last="$line"
    fi
  done
  # Order is judged only when every heading is there once.
  if [ "$complete" = true ] && [ "$in_order" = false ]; then
    problem "headings out of order: want Phase, Current focus, Next step, Blockers"
  fi
}

check_file "$1"

if [ "$PROBLEMS" -ne 0 ]; then
  echo "check-status: $PROBLEMS problem(s); the format is in Process P-9 § 6 (2)" >&2
  exit 1
fi
echo "check-status: ok: $NAME"
