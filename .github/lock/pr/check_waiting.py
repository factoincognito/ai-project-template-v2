#!/usr/bin/env python3
"""Refuse a line of "Waiting for Adam" that lacks Clead's recommendation or the entry.

Process P-9 § 3 (1): every open item that needs Adam is one line in that section of the product
office's BACKLOG.md, "with Clead's recommendation and the item that holds the detail" (PO-202).
merge-pr.sh runs it on a backlog that a PR changes. A backlog without the section, or with no list
item in it, as in every other project, has nothing to judge.

Usage: python3 -I check_waiting.py FILE PREFIX...
PREFIX is the start of the IDs of entries, such as PO or PBI, of every project: the entry may stand
in the backlog of any of them.

The section runs from the heading "## Waiting for Adam" to the next "## " heading. An item is a line
with a list mark at the margin, and the indented lines below it. It has the recommendation where it
says "Clead recommends" or "Clead's recommendation", and the entry where it holds an ID. Whether the
recommendation is a good one, and the entry the right one, is for the reader.

Exit status: 0 no item lacks a part; 1 one does, one line on stdout for each; 2 a wrong call, or a
file that cannot be read.
"""

import re
import sys
from pathlib import Path

HEADING = "## Waiting for Adam"
RECOMMENDATION = re.compile(r"\bClead(?:['’]s)?\s+recommend")
SHOWN = 60  # the characters of an item that a message shows


def items(text):
    """[line number, text] of each item of the section."""
    found, inside, item = [], False, None
    for number, line in enumerate(text.split("\n"), start=1):
        line = line.rstrip("\r")
        if line.startswith("## "):
            inside, item = line.rstrip() == HEADING, None
        elif inside and re.match(r"[-*+] ", line):
            item = [number, line[2:]]
            found.append(item)
        elif item and line.strip():
            if line[0].isspace():
                item[1] += "\n" + line
            else:
                item = None
    return found


def problems_of(text, prefixes):
    entry = re.compile(r"(?<![A-Za-z0-9])(?:" + "|".join(prefixes) + r")-(?:[A-Za-z0-9]+\.)?[0-9]+[a-z]?(?![A-Za-z0-9])")
    problems = []
    for number, item in items(text):
        lacks = []
        if not RECOMMENDATION.search(item):
            lacks.append('no "Clead recommends"')
        if not entry.search(item):
            lacks.append("no ID of an entry")
        if lacks:
            start = item.split("\n")[0]
            start = start[:SHOWN] + "…" if len(start) > SHOWN else start
            problems.append(f'line {number} ("{start}"): {" and ".join(lacks)}')
    return problems


def main(argv):
    prefixes = argv[2:]
    if not prefixes or not all(re.fullmatch(r"[A-Z][A-Z0-9]*", prefix) for prefix in prefixes):
        sys.stderr.write("usage: check_waiting.py FILE PREFIX...\n")
        return 2
    try:
        text = Path(argv[1]).read_bytes().decode("utf-8", "replace")
    except OSError as error:
        sys.stderr.write(f"check_waiting.py: cannot read {argv[1]}: {type(error).__name__}: {error}\n")
        return 2
    problems = problems_of(text, prefixes)
    sys.stdout.buffer.write("".join(f"{problem}\n" for problem in problems).encode("utf-8"))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
