#!/usr/bin/env python3
"""Print the parts of a PR description that a reviewer is given (PO-239, Process P-3 § 2 (2)).

Usage: python3 -I tools/review-input/description.py OWNER/REPO NUMBER

It prints the test coverage tables (each table whose header has a cell with the word
"test") and the red run (each heading or bold line that starts "Red run", with the fenced
blocks under it and the lines that link a CI run); Process P-2 § 3 (4) gives this form to
the author. For a part it does not find it prints a line that says what it looked for: the
part may be there in another form. Exit 0: both parts found; 1: a part was not found; 2: a
wrong argument, or the description could not be read.
"""

import re
import subprocess
import sys

SLUG = re.compile(r"[A-Za-z0-9._-]+/[A-Za-z0-9._-]+")
FENCE = re.compile(r"^\s*(`{3,}|~{3,})")
HEADING = re.compile(r"^\s*(?:#{1,6}\s|(?:[-*+]\s+)?\*\*)")
RED = re.compile(r"^\s*(?:#{1,6}\s+(?:\*\*)?|(?:[-*+]\s+)?\*\*)red run\b", re.IGNORECASE)
CI_RUN = re.compile(r"https://github\.com/[^/\s]+/[^/\s]+/actions/runs/\d+")
SECONDS = 60
TABLE_FORM = 'test coverage table (a table whose header has a cell with the word "test")'
RED_FORM = ('red run (a heading or bold line that starts "Red run", with a fenced block or the '
            "link of a CI run under it)")


def marked(text):
    """(line, whether it is part of a fenced block, its fence lines included)."""
    fence = None
    for line in text.splitlines():
        found = FENCE.match(line)
        if fence is None:
            fence = found.group(1) if found else None
            yield line, found is not None
        else:
            if found and found.group(1).startswith(fence) and not line.strip().strip(fence[0]):
                fence = None
            yield line, True


def tables(text):
    """The tables outside fenced blocks whose header row has a cell with the word test."""
    result, rows = [], []
    for line, fenced in [*marked(text), ("", False)]:
        if not fenced and line.lstrip().startswith("|"):
            rows.append(line)
            continue
        if rows and re.search(r"\btests?\b", rows[0], re.IGNORECASE):
            result.append("\n".join(rows))
        rows = []
    return result


def red_runs(text):
    """Each red run: its heading line, the fenced blocks under it and its CI run links."""
    result, current = [], None
    for line, fenced in marked(text):
        if not fenced and HEADING.match(line):
            current = [line] if RED.match(line) else None
            if current:
                result.append(current)
        elif current is not None and (fenced or CI_RUN.search(line)):
            current.append(line)
    return ["\n".join(lines) for lines in result
            if len(lines) > 1 or CI_RUN.search(lines[0])]


def main(argv):
    if len(argv) != 3 or not SLUG.fullmatch(argv[1]) or not re.fullmatch(r"[0-9]+", argv[2]):
        sys.stderr.write("usage: description.py OWNER/REPO NUMBER\n")
        return 2
    try:
        done = subprocess.run(
            ["gh", "api", f"repos/{argv[1]}/pulls/{argv[2]}", "--jq", '.body // ""'],
            capture_output=True, encoding="utf-8", errors="replace", timeout=SECONDS)
    except (OSError, subprocess.TimeoutExpired) as error:
        sys.stderr.write(f"description.py: cannot run gh: {type(error).__name__}\n")
        return 2
    if done.returncode:
        sys.stderr.write(f"description.py: cannot read the PR: {done.stderr.strip()}\n")
        return 2
    code = 0
    for parts, name in ((tables(done.stdout), TABLE_FORM), (red_runs(done.stdout), RED_FORM)):
        if parts:
            print("\n\n".join(parts) + "\n")
        else:
            print(f"Not found: a {name}.\n")
            code = 1
    return code


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(main(sys.argv))
