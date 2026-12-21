#!/usr/bin/env bash
# Checks that an open backlog entry whose measure is not made carries a due
# date (Process P-8 § 7 (4): "Where the session does not make the measure in
# the session, the entry is open with `due YYYY-MM-DD`"; the form of the date
# is Process P-9 § 2 (4)). A slip entry with "Measure. Not made." and no due
# date was added in #605 and nothing refused it (audit finding F28).
#
# An entry starts at a line `- **[MARKER] PBI-<id>**`, MARKER one of NOW, NEXT,
# LATER, BLOCKED, DONE, and runs to the next such line or the next `## `
# heading. A line inside a fenced code block (``` or ~~~) is never an entry
# line, a heading or text of an entry; a fence that is never closed is a
# problem, since nothing after it would be judged.
# A DONE entry is not judged. An open entry is judged when its text holds a
# measure that is not made, in either form, `Not made` or `Persisted` in any
# case after the label: the bold label `**Measure.**` anywhere in a line, the
# entry line itself included (an entry written as one line has it in the
# middle), or the plain label `Measure.` at the start of a line, after
# indentation and an optional list marker (it is not read in the middle of a
# line, where an entry may quote it). The entry must then hold
# `due YYYY-MM-DD` anywhere in its text, a real calendar date (month 01 to 12,
# a day the month has, February 29 in leap years only), the word `due` not part
# of a longer word and the date not part of a longer number. An entry with no
# such measure is not judged.
#
# Usage: bash tools/check-backlog-slips.sh [FILE]
#   FILE defaults to docs/BACKLOG.md in the repository this script is in.
# Exit status: 0 every entry is right, or the file has no entries; 1 an entry
# or a fence is wrong, one line on stderr for each offending entry (its ID, its
# line number, what is missing); 2 a usage error, or a FILE that cannot be
# read: a read that could not be made is never a pass.
#
# Template-only: tools/ is not in bootstrap/manifest.txt. Run by the build job
# of .github/workflows/ci.yml; its tests (tools/test-check-backlog-slips.sh)
# run in the Bootstrapper workflow.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"

usage() {
  echo "usage: bash tools/check-backlog-slips.sh [FILE]" >&2
  exit 2
}

cannot_read() {
  echo "check-backlog-slips: $1: cannot read" >&2
  exit 2
}

if [ $# -gt 1 ]; then
  usage
fi
case "${1-}" in
  -*) usage ;;
esac
if [ $# -eq 1 ]; then
  file="$1"
else
  file="$ROOT/docs/BACKLOG.md"
fi
if [ ! -f "$file" ] || [ ! -r "$file" ]; then
  cannot_read "$file"
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# A read that fails half way is a failure of the check, not a pass.
tr -d '\r' <"$file" >"$WORK/text" || cannot_read "$file"

# The program reads the text and prints one line for each problem; the counts
# go to the file named by `stats`. The date and word tests are written out in
# awk, with no interval expressions and no gawk extensions, so that any awk
# runs them.
LC_ALL=C awk -v stats="$WORK/stats" '
function leap(y) { return (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 }

# real(d): d is YYYY-MM-DD and a day of the calendar.
function real(d,   m, dd, dim) {
  m = substr(d, 6, 2) + 0
  dd = substr(d, 9, 2) + 0
  if (m < 1 || m > 12) return 0
  dim = substr("312831303130313130313031", 2 * m - 1, 2) + 0
  if (m == 2 && leap(substr(d, 1, 4) + 0)) dim = 29
  return dd >= 1 && dd <= dim
}

# has_due(line): the line holds "due YYYY-MM-DD" with a real date, "due" not
# the end of a longer word and the date not the start of a longer number.
function has_due(line,   off, s, pos, before, after) {
  off = 0
  s = line
  while (match(s, /due [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/)) {
    pos = off + RSTART
    before = (pos > 1) ? substr(line, pos - 1, 1) : ""
    after = substr(line, pos + 14, 1)
    if (before !~ /[[:alnum:]]/ && after !~ /[0-9]/ && real(substr(line, pos + 4, 10))) return 1
    off += RSTART
    s = substr(s, RSTART + 1)
  }
  return 0
}

# measure(line): "Not made" or "Persisted" when the line holds the bold label
# anywhere, or starts with the plain label, and says so; else "".
function measure(line,   t, found) {
  t = tolower(line)
  found = match(t, /\*\*measure\.\*\*[ \t]+(not[ \t]+made|persisted)([^a-z0-9]|$)/)
  if (!found) found = match(t, /^[ \t]*([-*+][ \t]+|[0-9]+[.)][ \t]+)?measure\.[ \t]+(not[ \t]+made|persisted)([^a-z0-9]|$)/)
  if (found) {
    t = substr(t, RSTART, RLENGTH)
    return (t ~ /persisted/) ? "Persisted" : "Not made"
  }
  return ""
}

# flush(): judges the entry that has just ended.
function flush() {
  if (id != "") {
    if (open && kind != "") judged++
    if (open && kind != "" && !due) {
      printf "check-backlog-slips: %s (line %d): the measure is \"%s\" and the entry has no valid \"due YYYY-MM-DD\"\n", id, eline, kind
      bad++
    }
  }
  id = ""
}

{
  line = $0
  if (fence != "") {
    if (line ~ /^[ \t]*(```|~~~)/ && substr(line, match(line, /[`~]/), 1) == fence) fence = ""
    next
  }
  if (line ~ /^[ \t]*(```|~~~)/) {
    fence = substr(line, match(line, /[`~]/), 1)
    fence_line = NR
    next
  }
  if (line ~ /^## /) {
    flush()
    next
  }
  if (match(line, /^- \*\*\[(NOW|NEXT|LATER|BLOCKED|DONE)\] PBI-[^* \t]+\*\*/)) {
    flush()
    head = substr(line, RSTART, RLENGTH)
    id = head
    sub(/^- \*\*\[[A-Z]+\] /, "", id)
    sub(/\*\*$/, "", id)
    marker = head
    sub(/^- \*\*\[/, "", marker)
    sub(/\].*$/, "", marker)
    open = (marker != "DONE")
    eline = NR
    kind = measure(line)
    due = has_due(line)
    entries++
    next
  }
  if (id != "") {
    if (kind == "") kind = measure(line)
    if (!due && has_due(line)) due = 1
  }
}

END {
  flush()
  if (fence != "") {
    printf "check-backlog-slips: line %d: a code fence is never closed; nothing after it is judged\n", fence_line
    bad++
  }
  printf "%d %d %d\n", entries + 0, judged + 0, bad + 0 > stats
}
' "$WORK/text" >"$WORK/problems" || cannot_read "$file"

read -r entries judged bad <"$WORK/stats" || cannot_read "$file"

if [ "$bad" -ne 0 ]; then
  cat "$WORK/problems" >&2
  echo "check-backlog-slips: problems: $bad; an open slip entry needs \"due YYYY-MM-DD\" in its notes (Process P-9 § 2 (4))" >&2
  exit 1
fi
echo "check-backlog-slips: ok: $file ($entries entries, $judged judged)"
