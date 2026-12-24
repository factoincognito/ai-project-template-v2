#!/usr/bin/env python3
"""List the backlog entries that are due soon or overdue (Process P-1 § 4 (5)).

Usage: python3 tools/due-dates/due.py [--root DIR] [--today YYYY-MM-DD] [--days N | --windows] [PATH ...]

Reads the product office's BACKLOG.md and the BACKLOG.md of each projects/ folder
(under --root, the repository root by default), plus each PATH given, which is
shown as it was given. An entry is a line `- **[MARKER] ID**` (Process P-9 § 2 (1))
with any upper-case marker except DONE, outside a fenced code block (a fence
closes only with the same character, at least as long, and nothing else on its
line). Its due date is `due YYYY-MM-DD` (ASCII digits) in its notes, the
parenthesis that follows the ID; a date elsewhere in the entry is not a due date.
An entry with several due dates counts with the earliest. A `due` followed by
a token that starts with a digit but is not a calendar date YYYY-MM-DD (such as
2026-13-45, 2026-11-2, 2026/11/24 or digits of another script) is shown with
"invalid date", not dropped; "due" followed by words is not a due date. An
entry indented in a list is read too (the backlog format reads column 0 only):
a false line is seen, a missed one is not. Lines end at "\n".
--days is a whole number from 0 to 3660, in ASCII digits.

Output: the entries due within N days of today (7 and the system date by default)
or overdue, one line `ID | date | file:line`, or "none"; then every file
searched, so the list is copied and not recalled. Exit 0; 2 for a bad argument or
a file that cannot be read, with nothing on standard output.

--windows (PO-213) replaces --days: the entries in four groups, each with its lines
or "none": overdue, due in 0 to 13 days of today, due in 14 to 27 days, and those
whose due date is not a calendar date; an entry due later is in no group.
"""
import argparse
import re
import sys
from datetime import date, timedelta
from pathlib import Path
from typing import NamedTuple

ENTRY = re.compile(r"^\s*- \*\*\[([A-Z]+)\] (\S+?)\*\*")
# `due` and a token that starts with a digit (of any script), without its closing punctuation.
DUE = re.compile(r"\bdue\s+(\d\S*)")
TRAILING = ".,;:)"
FENCE_OPEN = re.compile(r"^\s*(`{3,}|~{3,})")
FENCE_CLOSE = re.compile(r"^\s*(`{3,}|~{3,})\s*$")
ISO = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2}")
MAX_DAYS = 3660
DEFAULT_DAYS = 7  # the reach of the list without --days
WINDOWS_END = 27  # the last day of the second group of --windows


class Entry(NamedTuple):
    id: str
    due: str
    line: int
    invalid: bool


def notes_of(rest):
    """The text inside the parenthesis that opens `rest`, or "" if it does not open one.

    Parentheses nest; a parenthesis that never closes runs to the end of the line.
    """
    rest = rest.lstrip()
    if not rest.startswith("("):
        return ""
    depth = 0
    for position, char in enumerate(rest):
        if char == "(":
            depth += 1
        elif char == ")":
            depth -= 1
            if depth == 0:
                return rest[1:position]
    return rest[1:]


def parse_date(text):
    """The date of `text` (YYYY-MM-DD, ASCII digits), or None if it is not a calendar date."""
    if not ISO.fullmatch(text):
        return None
    try:
        return date(int(text[0:4]), int(text[5:7]), int(text[8:10]))
    except ValueError:
        return None


def open_entries(text):
    """Every open entry of `text` that has a due date: the earliest, or the first invalid one."""
    found = []
    fence = None  # (character, length) of the open fence
    # Split on "\n" only: splitlines() also splits at form feed and Unicode separators,
    # which shifts line numbers and cuts an entry's notes in two.
    for number, line in enumerate(text.split("\n"), start=1):
        if fence:
            closing = FENCE_CLOSE.match(line)
            if closing and closing.group(1)[0] == fence[0] and len(closing.group(1)) >= fence[1]:
                fence = None
            continue
        opening = FENCE_OPEN.match(line)
        if opening:
            fence = (opening.group(1)[0], len(opening.group(1)))
            continue
        match = ENTRY.match(line)
        if not match or match.group(1) == "DONE":
            continue
        tokens = [t.rstrip(TRAILING) for t in DUE.findall(notes_of(line[match.end():]))]
        invalid = [t for t in tokens if parse_date(t) is None]
        if invalid:
            found.append(Entry(match.group(2), invalid[0], number, True))
        elif tokens:
            found.append(Entry(match.group(2), min(tokens), number, False))
    return found


def find_due(text, today, days):
    """The entries of `text` that are due within `days` days of `today`, or overdue."""
    limit = today + timedelta(days=days)
    return [e for e in open_entries(text) if e.invalid or parse_date(e.due) <= limit]


def find_windows(text, today):
    """The entries of `text` in groups: overdue, due in 0 to 13 days, in 14 to 27 days, invalid date."""
    groups = {"overdue": [], "0-13": [], "14-27": [], "invalid": []}
    for entry in open_entries(text):
        if entry.invalid:
            groups["invalid"].append(entry)
            continue
        days = (parse_date(entry.due) - today).days
        if days < 0:
            groups["overdue"].append(entry)
        elif days <= 13:
            groups["0-13"].append(entry)
        elif days <= 27:
            groups["14-27"].append(entry)
    return groups


def iso_date(text):
    if parse_date(text) is None:
        raise argparse.ArgumentTypeError(f"{text!r} is not a date YYYY-MM-DD")
    return parse_date(text)


def day_count(text):
    days = int(text) if re.fullmatch(r"[0-9]+", text) else -1
    if not 0 <= days <= MAX_DAYS:
        raise argparse.ArgumentTypeError(f"{text!r} is not a whole number from 0 to {MAX_DAYS}")
    return days


def fail(message):
    print(f"due.py: {message}", file=sys.stderr)
    return 2


def main(argv=None):
    parser = argparse.ArgumentParser(description="List backlog entries due soon or overdue.")
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--today", type=iso_date, default=None)
    reach = parser.add_mutually_exclusive_group()
    # default=None, not 7: before Python 3.13 argparse treats an explicit value equal to the
    # default as absent, so "--windows --days 7" would pass the mutual exclusion.
    reach.add_argument("--days", type=day_count, default=None)
    reach.add_argument("--windows", action="store_true")
    parser.add_argument("paths", nargs="*", type=Path)
    args = parser.parse_args(argv)
    if args.days is None:
        args.days = DEFAULT_DAYS
    today = args.today or date.today()
    days = WINDOWS_END if args.windows else args.days
    try:
        today + timedelta(days=days)
    except OverflowError:
        return fail(f"--today {today.isoformat()} leaves no room for {days} days")

    root_backlog = args.root / "BACKLOG.md"
    if not root_backlog.is_file():
        return fail(f"{root_backlog} does not exist")
    files = [("BACKLOG.md", root_backlog)]
    files += [(f"projects/{p.parent.name}/BACKLOG.md", p)
              for p in sorted((args.root / "projects").glob("*/BACKLOG.md"))]
    files += [(str(p), p) for p in args.paths]

    lines = []
    groups = {key: [] for key in ("overdue", "0-13", "14-27", "invalid")}
    for name, path in files:
        try:
            text = path.read_text(encoding="utf-8")
        except (OSError, UnicodeDecodeError) as error:
            return fail(f"cannot read {name}: {error}")
        if args.windows:
            for key, found in find_windows(text, today).items():
                groups[key] += [f"{e.id} | {e.due} | {name}:{e.line}" for e in found]
            continue
        for entry in find_due(text, today, args.days):
            row = f"{entry.id} | {entry.due} | {name}:{entry.line}"
            lines.append(row + (" | invalid date" if entry.invalid else ""))

    if args.windows:
        def span(first, last):
            return f"{(today + timedelta(days=first)).isoformat()} to {(today + timedelta(days=last)).isoformat()}"
        print(f"Due, in groups from {today.isoformat()}:")
        for heading, key in (("Overdue:", "overdue"),
                             (f"Due in 0 to 13 days ({span(0, 13)}):", "0-13"),
                             (f"Due in 14 to 27 days ({span(14, 27)}):", "14-27"),
                             ("Not a calendar date:", "invalid")):
            print(heading)
            print("\n".join(groups[key]) if groups[key] else "none")
    else:
        print(f"Due within {args.days} days of {today.isoformat()}, or overdue:")
        print("\n".join(lines) if lines else "none")
    print("Files searched:")
    print("\n".join(name for name, _ in files))
    return 0


if __name__ == "__main__":
    sys.exit(main())
