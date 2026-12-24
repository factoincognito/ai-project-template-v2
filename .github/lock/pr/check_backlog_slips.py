#!/usr/bin/env python3
"""Refuse an open backlog entry whose measure is not made and that has no due date.

Process P-8 § 7 (4): "Where the session does not make the measure in the session, the entry of
(2)(d) is open with `due YYYY-MM-DD` (Process P-9 § 2 (4))". From the template's
tools/check-backlog-slips.sh; merge-pr.sh runs it on a backlog that a PR changes.

Usage: python3 -I check_backlog_slips.py FILE NAME PREFIX...
NAME is what the messages call the file; PREFIX is the start of the IDs of its entries, such as
PO or PBI.

An entry starts at a line `- **[MARKER] PREFIX-<id>**`, MARKER one of NOW, NEXT, LATER, BLOCKED
and DONE, and runs to the next such line or the next `## ` heading. A line inside a fenced code
block is never read; a fence that is never closed is a problem, since nothing after it is judged.
A DONE entry is not judged. An open entry is judged when a line of it says that its measure is
"not made" or "persisted", in any case:
- after the bold label `**Measure.**` anywhere in a line;
- after the plain label `Measure.` at the start of a line, an indent and a list marker apart (an
  entry may quote it in the middle of a line);
- after `Measure,` anywhere in a line, but not right after a quotation mark or a backtick.
It must then have a due date, a calendar date, where tools/due-dates/due.py looks for one: in the
notes, the parenthesis after the ID. That tool lists what is due, so a date it does not read would
never come up. The notes, the dates and the fences are read with its code.

Exit status: 0 every entry is right, or there is none; 1 an entry or a fence is wrong, one line on
stderr for each; 2 a wrong call, or a file that cannot be read.
"""

import importlib.util
import re
import sys
from pathlib import Path

NOT_MADE = r"[ \t]+(not[ \t]+made|persisted)(?![a-z0-9])"
MEASURE = [re.compile(start + NOT_MADE, re.IGNORECASE) for start in (
    r"\*\*measure\.\*\*",
    r"^[ \t]*(?:(?:[-*+]|[0-9]+[.)])[ \t]+)?measure\.",
    r"(?<![\"`a-z0-9])measure,",
)]


def load_due():
    path = Path(__file__).resolve().parents[1] / "due-dates" / "due.py"
    spec = importlib.util.spec_from_file_location("due", path)
    module = importlib.util.module_from_spec(spec)
    sys.modules["due"] = module
    spec.loader.exec_module(module)
    return module


def problems_of(text, prefixes, due):
    """(problems, entries, judged) of a backlog."""
    start = re.compile(r"- \*\*\[(NOW|NEXT|LATER|BLOCKED|DONE)\] ((?:" + "|".join(prefixes) + r")-[^*\s]+)\*\*")
    problems, entries, judged = [], 0, 0
    entry = None  # (ID, line, whether it has a due date) of an open entry not yet judged
    fence = None  # (line, character, length)
    for number, line in enumerate(text.split("\n"), start=1):
        if fence:
            closing = due.FENCE_CLOSE.match(line)
            if closing and closing.group(1)[0] == fence[1] and len(closing.group(1)) >= fence[2]:
                fence = None
            continue
        opening = due.FENCE_OPEN.match(line)
        if opening:
            fence = (number, opening.group(1)[0], len(opening.group(1)))
            continue
        if line.startswith("## "):
            entry = None
            continue
        found = start.match(line)
        if found:
            entries += 1
            dates = (token.rstrip(due.TRAILING) for token in due.DUE.findall(due.notes_of(line[found.end():])))
            entry = (found.group(2), number, any(due.parse_date(d) for d in dates))
            if found.group(1) == "DONE":
                entry = None
        if entry is None:
            continue
        said = next((m for m in (pattern.search(line) for pattern in MEASURE) if m), None)
        if said:
            judged += 1
            if not entry[2]:
                kind = "Persisted" if said.group(1).lower() == "persisted" else "Not made"
                problems.append(f'{entry[0]} (line {entry[1]}): the measure is "{kind}" and the notes of '
                                'the entry have no valid "due YYYY-MM-DD"')
            entry = None
    if fence:
        problems.append(f"line {fence[0]}: a code fence is never closed; nothing after it is judged")
    return problems, entries, judged


def main(argv):
    prefixes = argv[3:]
    if not prefixes or not all(re.fullmatch(r"[A-Z][A-Z0-9]*", prefix) for prefix in prefixes):
        sys.stderr.write("usage: check_backlog_slips.py FILE NAME PREFIX...\n")
        return 2
    name = argv[2]
    try:
        due = load_due()
        text = Path(argv[1]).read_bytes().decode("utf-8", "replace")
    except Exception as error:
        sys.stderr.write(f"check-backlog-slips: {name}: cannot read: {type(error).__name__}: {error}\n")
        return 2
    problems, entries, judged = problems_of(text, prefixes, due)
    for problem in problems:
        sys.stderr.write(f"check-backlog-slips: {problem}\n")
    if problems:
        sys.stderr.write(f'check-backlog-slips: problems: {len(problems)}; an open slip entry needs '
                         '"due YYYY-MM-DD" in its notes (Process P-9 § 2 (4))\n')
        return 1
    print(f"check-backlog-slips: ok: {name} ({entries} entries, {judged} judged)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
