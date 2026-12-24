#!/usr/bin/env bash
# Tests of the PR description check (.github/scripts/pr-description-check.sh).
# Usage: test-pr-description-check.sh [path-to-check-script]
# Each case runs the check on a title, a body and the changed paths of a throwaway git
# repository (no network, no remote), and compares the exit code, the number of
# `::error::` lines and phrases of the output with what the case expects. The script
# path argument is for trying a changed copy of the check (a mutation).
set -uo pipefail

CHECK_ARG="${1:-.github/scripts/pr-description-check.sh}"
CHECK="$(cd "$(dirname "$CHECK_ARG")" && pwd)/$(basename "$CHECK_ARG")"
[ -f "$CHECK" ] || {
  echo "check script not found: $CHECK"
  exit 2
}
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FIXTURES="$HERE/test-pr-description-check.fixtures"

pass=0
failed=0
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# has <text> <phrase>: does the text contain the phrase? (No pipe to grep -q: with pipefail,
# grep leaving early can fail the pipe on SIGPIPE and give a false negative.)
has() {
  case "$1" in
    *"$2"*) return 0 ;;
  esac
  return 1
}

# new_repo <name> <path>...: a repo whose base commit has a README and whose change adds
# (or, for a path that already exists, appends to) each path; prints its path
new_repo() {
  local d="$tmp/$1" p
  shift
  mkdir -p "$d"
  (
    cd "$d" || exit 1
    git init -q -b main
    git config user.email t@example.com
    git config user.name t
    printf 'base\n' >README.md
    git add -A
    git commit -q -m base
    git checkout -q -b change
    for p in "$@"; do
      mkdir -p "$(dirname "$p")"
      printf 'change\n' >>"$p"
    done
    git add -A
    git commit -q --allow-empty -m change
  )
  echo "$d"
}

# run_check <repo> <title> <body>: prints the output of the check run in the repo, returns its exit code.
# The title and the body go in only through the environment, as the workflow passes them.
run_check() {
  (cd "$1" && env PR_TITLE="$2" PR_BODY="$3" PR_CHECK_BASE=main GITHUB_BASE_REF= bash "$CHECK" 2>&1)
}

count_errors() {
  local n
  n=$(printf '%s\n' "$1" | grep -c '^::error::') || true
  echo "$n"
}

# expect <case name> <repo> <title> <body> <exit code> <number of ::error:: lines> [phrase | !phrase]...
# A phrase must be in the output; one that starts with ! must not be.
expect() {
  local name="$1" repo="$2" title="$3" body="$4" want="$5" nerr="$6" out got n bad="" ph
  shift 6
  out=$(run_check "$repo" "$title" "$body")
  got=$?
  n=$(count_errors "$out")
  [ "$got" = "$want" ] || bad="$bad exit $got (wanted $want);"
  [ "$n" = "$nerr" ] || bad="$bad $n error lines (wanted $nerr);"
  for ph in "$@"; do
    case "$ph" in
      '!'*) if has "$out" "${ph#!}"; then bad="$bad output has '${ph#!}';"; fi ;;
      *) if ! has "$out" "$ph"; then bad="$bad output lacks '$ph';"; fi ;;
    esac
  done
  if [ -z "$bad" ]; then
    echo "ok   $name"
    pass=$((pass + 1))
  else
    echo "FAIL $name:$bad"
    printf '%s\n' "$out" | sed 's/^/     | /' | head -12
    failed=$((failed + 1))
  fi
}

# run_check_branch <repo> <title> <body> <branch>: as run_check, with the branch in PR_BRANCH
run_check_branch() {
  (cd "$1" && env PR_TITLE="$2" PR_BODY="$3" PR_BRANCH="$4" PR_CHECK_BASE=main GITHUB_BASE_REF= bash "$CHECK" 2>&1)
}

# expect_branch <name> <repo> <title> <body> <branch> <exit> <errors> [phrase | !phrase]...
expect_branch() {
  local name="$1" repo="$2" title="$3" body="$4" branch="$5" want="$6" nerr="$7" out got n bad="" ph
  shift 7
  out=$(run_check_branch "$repo" "$title" "$body" "$branch")
  got=$?
  n=$(count_errors "$out")
  [ "$got" = "$want" ] || bad="$bad exit $got (wanted $want);"
  [ "$n" = "$nerr" ] || bad="$bad $n error lines (wanted $nerr);"
  for ph in "$@"; do
    case "$ph" in
      '!'*) if has "$out" "${ph#!}"; then bad="$bad output has '${ph#!}';"; fi ;;
      *) if ! has "$out" "$ph"; then bad="$bad output lacks '$ph';"; fi ;;
    esac
  done
  if [ -z "$bad" ]; then
    echo "ok   $name"
    pass=$((pass + 1))
  else
    echo "FAIL $name:$bad"
    printf '%s\n' "$out" | sed 's/^/     | /' | head -12
    failed=$((failed + 1))
  fi
}

# ok_case <name> <repo> <body>: a title that is not a claim, the check must pass without an error
ok_case() { expect "$1" "$2" "docs(x): change" "$3" 0 0 "!::error::"; }
# only_case <name> <repo> <body> <phrase>: exactly one rule fails, the one the phrase names
only_case() { expect "$1" "$2" "docs(x): change" "$3" 1 1 "$4"; }

# The messages of the five rules
M_LINK='no session link'
M_ID='no session ID'
M_REVIEWER='look at closely'
M_TESTED='no testing statement'
M_COVERAGE='"coverage"'
M_RED='"red run"'
M_TITLE='the title does not read'
M_BRANCH='the branch is not'

# ---------- the pieces of a description ----------

SESSION_LINK='https://claude.ai/code/session_01RZ8pEFtfCjkgQ85vJqr1Sz'
SESSION_UUID='69770511-a38f-5279-bb75-613854e7519f'
SESSION_LINE="Session: $SESSION_LINK, session ID $SESSION_UUID."

changes() { printf '%s\n' '## What changes' '' 'Something changes, for a reason.' ''; }
tested() { printf '%s\n' '## How tested' '' 'Ran the checks by hand; all pass.' ''; }
# what: the two parts every description has besides the reviewer's point and the session line
what() {
  changes
  tested
}
reviewer() { printf '%s\n' '## What the reviewer should look at closely' '' 'The pattern list at the top of the script.' ''; }
coverage() {
  printf '%s\n' '## Test coverage narrative' '' \
    '| Behaviour under test | Test name | What it asserts |' '|---|---|---|' \
    '| a rule fails alone | one rule | one error line |' ''
}
red() { printf '%s\n' '## Red run' '' '$ bash x.test.sh' 'FAIL one rule' ''; }
session() { printf '%s\n' "$SESSION_LINE"; }
# closing: a last section with the session line in it, so that the session line is not text under the heading before it
closing() {
  printf '%s\n' '## What I did not check' '' 'Nothing.' ''
  session
}

GOOD_PROSE=$(
  what
  reviewer
  session
)
GOOD_CODE=$(
  what
  coverage
  red
  reviewer
  session
)

PROSE=$(new_repo prose docs/notes.md)
CODE=$(new_repo code tools/calc.sh)

# ---------- good descriptions ----------

ok_case "a good prose-only description passes" "$PROSE" "$GOOD_PROSE"
ok_case "a good code description passes" "$CODE" "$GOOD_CODE"
ok_case "a good code description passes in any order of its sections" "$CODE" "$(
  session
  red
  reviewer
  coverage
  what
)"

# ---------- each rule fails alone ----------

only_case "no session link (a session ID alone) fails the session link rule only" "$PROSE" \
  "$(
    what
    reviewer
    printf '%s\n' "Session ID $SESSION_UUID."
  )" "$M_LINK"
only_case "a session link with no ID after it fails the session link rule only" "$PROSE" \
  "$(
    what
    reviewer
    printf '%s\n' "Session: https://claude.ai/code/session_ , session ID $SESSION_UUID."
  )" "$M_LINK"
only_case "a session link with no ID at the end of the body fails the session link rule only" "$PROSE" \
  "$(
    what
    reviewer
    printf '%s' "Session ID $SESSION_UUID. https://claude.ai/code/session_"
  )" "$M_LINK"
only_case "a session link inside an HTML comment does not count" "$PROSE" \
  "$(
    what
    reviewer
    printf '%s\n' "<!-- $SESSION_LINK -->" "Session ID $SESSION_UUID."
  )" "$M_LINK"
only_case "a link to another site is not a session link" "$PROSE" \
  "$(
    what
    reviewer
    printf '%s\n' "Session: https://example.com/code/session_01RZ8, session ID $SESSION_UUID."
  )" "$M_LINK"
only_case "a session link with no session ID fails the session ID rule only" "$PROSE" \
  "$(
    what
    reviewer
    printf '%s\n' "Session: $SESSION_LINK."
  )" "$M_ID"
only_case "a session ID that is not in UUID form fails the session ID rule only" "$PROSE" \
  "$(
    what
    reviewer
    printf '%s\n' "Session: $SESSION_LINK, session ID 69770511-a38f-5279-bb75."
  )" "$M_ID"
only_case "a session ID with a non-hex digit fails the session ID rule only" "$PROSE" \
  "$(
    what
    reviewer
    printf '%s\n' "Session: $SESSION_LINK, session ID 6977051g-a38f-5279-bb75-613854e7519f."
  )" "$M_ID"
only_case "a session ID inside an HTML comment does not count" "$PROSE" \
  "$(
    what
    reviewer
    printf '%s\n' "Session: $SESSION_LINK" "<!-- $SESSION_UUID -->"
  )" "$M_ID"
ok_case "a session ID in capitals passes" "$PROSE" \
  "$(
    what
    reviewer
    printf '%s\n' "Session: $SESSION_LINK, session ID 69770511-A38F-5279-BB75-613854E7519F."
  )"

only_case "no heading for the reviewer's point fails that rule only" "$PROSE" \
  "$(
    what
    session
  )" "$M_REVIEWER"
only_case "a reviewer's heading with only the template comment under it fails that rule only" "$PROSE" \
  "$(
    what
    printf '%s\n' '## What the reviewer should look at closely' '' '<!-- Name what to read first,' '     and why. -->' ''
    closing
  )" "$M_REVIEWER"
only_case "a reviewer's heading with nothing under it, then another heading, fails that rule only" "$PROSE" \
  "$(
    what
    printf '%s\n' '## What the reviewer should look at closely' '' '## What I did not check' 'Nothing.' ''
    session
  )" "$M_REVIEWER"
only_case "a reviewer's heading with blank lines under it at the end of the body fails that rule only" "$PROSE" \
  "$(
    what
    session
    printf '%s\n' '## What the reviewer should look at closely' '' '   ' ''
  )" "$M_REVIEWER"
only_case "text before the reviewer's heading does not count as under it" "$PROSE" \
  "$(
    what
    printf '%s\n' 'The pattern list.' ''
    printf '%s\n' '## What the reviewer should look at closely' '' '<!-- later -->'
    closing
  )" "$M_REVIEWER"
only_case "a reviewer's heading whose only text is a comment on its own line and a comment after text on the same line" "$PROSE" \
  "$(
    what
    printf '%s\n' '## What the reviewer should look at closely' '<!-- one --> <!-- two -->' '   <!-- three -->' ''
    closing
  )" "$M_REVIEWER"
ok_case "text under the reviewer's heading after a comment on the same line counts" "$PROSE" \
  "$(
    what
    printf '%s\n' '## What the reviewer should look at closely' '<!-- hint --> The pattern list.' ''
    session
  )"
ok_case "text after a comment that ends on its line counts" "$PROSE" \
  "$(
    what
    printf '%s\n' '## What the reviewer should look at closely' '<!-- a' 'b -->The pattern list.' ''
    session
  )"
ok_case "the reviewer's heading in capitals passes" "$PROSE" \
  "$(
    what
    printf '%s\n' '## WHAT THE REVIEWER SHOULD LOOK AT CLOSELY' 'The pattern list.' ''
    session
  )"
ok_case "a reviewer's heading of one # passes" "$PROSE" \
  "$(
    what
    printf '%s\n' '# What to look at closely' 'The pattern list.' ''
    session
  )"
ok_case "a reviewer's heading that is a bold line passes" "$PROSE" \
  "$(
    what
    printf '%s\n' '**What the reviewer should look at closely**' 'The pattern list.' ''
    session
  )"
ok_case "a reviewer's heading that is a bold line with a colon passes" "$PROSE" \
  "$(
    what
    printf '%s\n' '**What the reviewer should look at closely:**' 'The pattern list.' ''
    session
  )"
only_case "a bold line ends the reviewer's section" "$PROSE" \
  "$(
    what
    printf '%s\n' '## What the reviewer should look at closely' '' '**What I did not check**' 'Nothing.' ''
    session
  )" "$M_REVIEWER"
only_case "the words in a line of text, not in a heading, do not make a heading" "$PROSE" \
  "$(
    what
    printf '%s\n' 'The reviewer should look at closely the pattern list.' ''
    session
  )" "$M_REVIEWER"
only_case "a # with no space after it is not a heading" "$PROSE" \
  "$(
    what
    printf '%s\n' '#look at closely' 'The pattern list.' ''
    session
  )" "$M_REVIEWER"
only_case "a heading inside a code fence is not a heading" "$PROSE" \
  "$(
    what
    printf '%s\n' '```' '## What the reviewer should look at closely' 'The pattern list.' '```' ''
    session
  )" "$M_REVIEWER"
only_case "a heading inside an HTML comment is not a heading" "$PROSE" \
  "$(
    what
    printf '%s\n' '<!--' '## What the reviewer should look at closely' 'The pattern list.' '-->' ''
    session
  )" "$M_REVIEWER"
ok_case "a # line in a code fence under the heading does not end its section" "$PROSE" \
  "$(
    what
    printf '%s\n' '## What the reviewer should look at closely' '```' '# a comment of the script' '```' ''
    session
  )"
ok_case "a heading at the end of a section ended by a fence is still found" "$PROSE" \
  "$(
    what
    printf '%s\n' '```' 'x' '```' ''
    reviewer
    session
  )"
ok_case "CRLF line ends pass" "$CODE" "$(printf '%s\n' "$GOOD_CODE" | sed 's/$/\r/')"
only_case "a comment alone under the reviewer's heading is not text, with CRLF line ends" "$PROSE" \
  "$(
    what
    printf '%s\r\n' '## What the reviewer should look at closely' '<!-- hint' 'more -->' ''
    closing
  )" "$M_REVIEWER"

only_case "a code PR with no coverage heading fails the coverage rule only" "$CODE" \
  "$(
    what
    red
    reviewer
    session
  )" "$M_COVERAGE"
only_case "a coverage heading with an empty table row fails the coverage rule only" "$CODE" \
  "$(
    what
    printf '%s\n' '## Test coverage narrative' '' '| Behaviour | Test | Asserts |' '|---|---|---|' '| | | |' ''
    red
    reviewer
    session
  )" "$M_COVERAGE"
only_case "a coverage heading with a row of dashes and spaces fails the coverage rule only" "$CODE" \
  "$(
    what
    printf '%s\n' '## Test coverage narrative' '' '| Behaviour | Test | Asserts |' '|---|---|---|' '| - | -- | --- |' ''
    red
    reviewer
    session
  )" "$M_COVERAGE"
only_case "a coverage heading with a header row and no data row fails the coverage rule only" "$CODE" \
  "$(
    what
    printf '%s\n' '## Test coverage narrative' '' '| Behaviour | Test | Asserts |' '|---|---|---|' ''
    red
    reviewer
    session
  )" "$M_COVERAGE"
only_case "a coverage heading with a header row and no separator row fails the coverage rule only" "$CODE" \
  "$(
    what
    printf '%s\n' '## Test coverage narrative' '' '| Behaviour | Test | Asserts |' '| a | b | c |' ''
    red
    reviewer
    session
  )" "$M_COVERAGE"
only_case "a coverage heading with rows but no separator row after the header fails the coverage rule only" "$CODE" \
  "$(
    what
    printf '%s\n' '## Test coverage narrative' '' '| Behaviour | Test | Asserts |' '| a | b | c |' '| d | e | f |' ''
    red
    reviewer
    session
  )" "$M_COVERAGE"
only_case "a coverage heading with a table that has only comments in its data row fails the coverage rule only" "$CODE" \
  "$(
    what
    printf '%s\n' '## Test coverage narrative' '' '| Behaviour | Test | Asserts |' '|---|---|---|' '| <!-- a --> | <!-- b --> | |' ''
    red
    reviewer
    session
  )" "$M_COVERAGE"
only_case "a coverage heading with text and no table fails the coverage rule only" "$CODE" \
  "$(
    what
    printf '%s\n' '## Test coverage narrative' '' 'Everything is covered.' ''
    red
    reviewer
    session
  )" "$M_COVERAGE"
only_case "a table under another heading than the coverage heading does not count" "$CODE" \
  "$(
    what
    printf '%s\n' '## Test coverage narrative' '' 'Below.' ''
    coverage | sed 's/coverage narrative/results/'
    red
    reviewer
    session
  )" "$M_COVERAGE"
only_case "a table after a blank line and a new heading is not under the coverage heading" "$CODE" \
  "$(
    what
    printf '%s\n' '## Test coverage narrative' '' '### Table' '| a | b |' '|---|---|' '| c | d |' ''
    red
    reviewer
    session
  )" "$M_COVERAGE"
ok_case "a coverage table with one data cell filled passes" "$CODE" \
  "$(
    what
    printf '%s\n' '## Test coverage narrative' '' '| Behaviour | Test | Asserts |' '|---|---|---|' '| | | an error line |' ''
    red
    reviewer
    session
  )"
ok_case "a coverage table after a comment and text passes" "$CODE" \
  "$(
    what
    printf '%s\n' '## Test coverage narrative' '<!-- one row per behaviour -->' 'The rows:' '' '| Behaviour | Test | Asserts |' '|:--|:-:|--:|' '| a | b | c |' ''
    red
    reviewer
    session
  )"
ok_case "a coverage table with no outer pipes in its separator row passes when the data row has text" "$CODE" \
  "$(
    what
    printf '%s\n' '## Test coverage narrative' '' '| Behaviour | Test |' '| --- | --- |' '| a | b |' ''
    red
    reviewer
    session
  )"
ok_case "a heading with the word coverage in capitals passes" "$CODE" \
  "$(
    what
    coverage | sed 's/Test coverage narrative/TEST COVERAGE/'
    red
    reviewer
    session
  )"

only_case "a code PR with no red run heading fails the red run rule only" "$CODE" \
  "$(
    what
    coverage
    reviewer
    session
  )" "$M_RED"
only_case "a red run heading with only the template comment fails the red run rule only" "$CODE" \
  "$(
    what
    coverage
    printf '%s\n' '## Red run' '' '<!-- The command and its failing output -->' ''
    reviewer
    session
  )" "$M_RED"
only_case "a red run heading with nothing under it fails the red run rule only" "$CODE" \
  "$(
    what
    coverage
    printf '%s\n' '## Red run' ''
    reviewer
    session
  )" "$M_RED"
ok_case "a red run with a code block that has # lines passes" "$CODE" \
  "$(
    what
    coverage
    printf '%s\n' '## Red run' '' '```' '# bash x.test.sh' 'FAIL one rule' '```' ''
    reviewer
    session
  )"
ok_case "a red run heading that is a bold line passes" "$CODE" \
  "$(
    what
    coverage
    printf '%s\n' '**Red run**' 'FAIL one rule' ''
    reviewer
    session
  )"

# All the rules are reported, not only the first
expect "an empty body on a code PR reports all six rules" "$CODE" "feat(x): change" "" 1 6 \
  "$M_LINK" "$M_ID" "$M_REVIEWER" "$M_TESTED" "$M_COVERAGE" "$M_RED"
expect "an empty body on a prose PR reports the four rules that apply" "$PROSE" "docs(x): change" "" 1 4 \
  "$M_LINK" "$M_ID" "$M_REVIEWER" "$M_TESTED" "!$M_COVERAGE" "!$M_RED"
expect "a prose description on a code PR reports the coverage rule and the red run rule" "$CODE" "feat(x): change" "$GOOD_PROSE" 1 2 \
  "$M_COVERAGE" "$M_RED" "!$M_LINK" "!$M_ID" "!$M_REVIEWER"
expect "a failed run says how many rules failed in no more than the error lines" "$CODE" "feat(x): change" "" 1 6 "::error::"

# ---------- the testing statement (P-2 § 3 (1)) ----------

only_case "no testing section fails the testing rule only" "$PROSE" \
  "$(
    changes
    reviewer
    session
  )" "$M_TESTED"
only_case "a testing heading with nothing under it, then another heading, fails the testing rule only" "$PROSE" \
  "$(
    changes
    printf '%s\n' '## How tested' '' '## What the reviewer should look at closely' 'The first line.' ''
    session
  )" "$M_TESTED"
only_case "a testing heading with only a comment under it fails the testing rule only" "$PROSE" \
  "$(
    changes
    printf '%s\n' '## How tested' '' '<!-- say how -->' ''
    reviewer
    session
  )" "$M_TESTED"
only_case "\"What I did not check\" is not a testing section" "$PROSE" \
  "$(
    changes
    reviewer
    closing
  )" "$M_TESTED"
ok_case "a section that says there is nothing to test counts" "$PROSE" \
  "$(
    changes
    printf '%s\n' '## How tested' '' 'Not a code PR: nothing to test.' ''
    reviewer
    session
  )"
ok_case "the heading \"Testing\" counts" "$PROSE" \
  "$(
    changes
    printf '%s\n' '## Testing' '' 'By hand.' ''
    reviewer
    session
  )"
ok_case "the heading \"How it was checked\" counts" "$PROSE" \
  "$(
    changes
    printf '%s\n' '## How it was checked' '' 'Read the files after the change.' ''
    reviewer
    session
  )"
ok_case "the heading is matched in any case" "$PROSE" \
  "$(
    changes
    printf '%s\n' '## HOW TESTED' '' 'By hand.' ''
    reviewer
    session
  )"
ok_case "a bold line as the heading counts" "$PROSE" \
  "$(
    changes
    printf '%s\n' '**How tested**' '' 'By hand.' ''
    reviewer
    session
  )"
# shellcheck disable=SC1112 # the last heading holds a typographic apostrophe on purpose
for hd in 'What was not tested' 'Not tested' 'Untested' 'Contested points' 'Testing is not done' 'Nothing tested' "Didn't test, tested nothing" \
  'Tested: no' 'Never tested' 'Tested without the runner' 'Tested: none' "Didn't get tested" 'Un-tested' 'Cannot be tested' 'Hardly tested' 'Lacks testing' 'Testing skipped' \
  "What wasn't tested" "What isn't tested" "What hasn't been tested" "What I haven't tested" "Couldn't be tested" "Won't be tested" 'What isn’t tested'; do
  only_case "the heading \"$hd\" is not a testing section" "$PROSE" \
    "$(
      changes
      printf '%s\n' "## $hd" '' 'One line of text.' ''
      reviewer
      session
    )" "$M_TESTED"
done
ok_case "a denying heading next to a real testing section does not hide it" "$PROSE" \
  "$(
    changes
    printf '%s\n' '## What was not tested' '' 'The runner.' '' '## How tested' '' 'By hand.' ''
    reviewer
    session
  )"
ok_case "the heading \"Tested on the device\" counts (\"n t\" across two words is no contraction)" "$PROSE" \
  "$(
    changes
    printf '%s\n' '## Tested on the device' '' 'By hand.' ''
    reviewer
    session
  )"
ok_case "the heading \"How was it tested?\" counts" "$PROSE" \
  "$(
    changes
    printf '%s\n' '## How was it tested?' '' 'By hand.' ''
    reviewer
    session
  )"
ok_case "the heading \"Tests run and Testing\" counts" "$PROSE" \
  "$(
    changes
    printf '%s\n' '## Tests run and Testing' '' 'By hand.' ''
    reviewer
    session
  )"
only_case "a code PR with no testing section fails the testing rule only" "$CODE" \
  "$(
    changes
    coverage
    red
    reviewer
    session
  )" "$M_TESTED"
expect "a claim title is exempt from the testing rule" "$PROSE" "[claim] docs(x): change" "$(
  changes
  session
)" 0 0 "!::error::"

# ---------- the title and the branch (P-2 § 1 (3), § 2 (3)) ----------

expect "a title with a type that P-2 § 1 (3) does not list fails on that rule alone" "$PROSE" "wip(x): change" "$GOOD_PROSE" 1 1 "$M_TITLE"
expect "a title without a scope fails" "$PROSE" "docs: change" "$GOOD_PROSE" 1 1 "$M_TITLE"
expect "a title whose summary starts in capitals fails" "$PROSE" "docs(x): Change it" "$GOOD_PROSE" 1 1 "$M_TITLE"
expect "a title with no space after the colon fails" "$PROSE" "docs(x):change" "$GOOD_PROSE" 1 1 "$M_TITLE"
expect "a title with an empty summary fails" "$PROSE" "docs(x): " "$GOOD_PROSE" 1 1 "$M_TITLE"
for ty in feat fix docs style refactor perf test build ci chore revert; do
  expect "the title type $ty passes" "$PROSE" "$ty(x): change" "$GOOD_PROSE" 0 0 "!::error::"
done
expect "a scope with a dot, a slash and a dash passes" "$PROSE" "docs(a.b/c-d): change" "$GOOD_PROSE" 0 0 "!::error::"
expect "a [claim] title is exempt from the title rule" "$PROSE" "[claim] wip: x" "" 0 0 "::notice::"

expect_branch "a branch of type records fails on that rule alone" "$PROSE" "docs(x): change" "$GOOD_PROSE" "records/the-thing" 1 1 "$M_BRANCH"
expect_branch "a branch with no slash fails" "$PROSE" "docs(x): change" "$GOOD_PROSE" "thething" 1 1 "$M_BRANCH"
expect_branch "a branch with a type and no description fails" "$PROSE" "docs(x): change" "$GOOD_PROSE" "docs/" 1 1 "$M_BRANCH"
expect_branch "main as a branch fails" "$PROSE" "docs(x): change" "$GOOD_PROSE" "main" 1 1 "$M_BRANCH"
for ty in feat fix docs style refactor perf test build ci chore revert; do
  expect_branch "the branch type $ty passes" "$PROSE" "docs(x): change" "$GOOD_PROSE" "$ty/the-thing" 0 0 "!::error::"
done
expect_branch "a branch that a tool assigns (claude/...) passes" "$PROSE" "docs(x): change" "$GOOD_PROSE" "claude/the-thing-AbC123" 0 0 "!::error::"
expect_branch "a branch that only ends like an allowed one fails (the start is anchored)" "$PROSE" "docs(x): change" "$GOOD_PROSE" "xdocs/the-thing" 1 1 "$M_BRANCH"
expect_branch "a branch with a space fails (the end is anchored)" "$PROSE" "docs(x): change" "$GOOD_PROSE" "docs/the thing" 1 1 "$M_BRANCH"
expect "a title with an empty scope fails" "$PROSE" "docs(): change" "$GOOD_PROSE" 1 1 "$M_TITLE"
expect "a title that holds an allowed title after other text fails (the start is anchored)" "$PROSE" "see docs(x): change" "$GOOD_PROSE" 1 1 "$M_TITLE"
expect_branch "a bad title and a bad branch are both reported" "$PROSE" "wip: change" "$GOOD_PROSE" "records/x" 1 2 "$M_TITLE" "$M_BRANCH"
expect_branch "a branch name with command characters is data" "$PROSE" "docs(x): change" "$GOOD_PROSE" 'records/$(touch pwned-branch)' 1 1 "$M_BRANCH"
if [ ! -e "$PROSE/pwned-branch" ]; then
  echo "ok   a branch name is never run as a command"
  pass=$((pass + 1))
else
  echo "FAIL a branch name is never run as a command"
  failed=$((failed + 1))
fi
expect_branch "a [claim] title is exempt from the branch rule too" "$PROSE" "[claim] docs(x): change" "" "records/x" 0 0 "::notice::"
# The path lists of the script are those of the test-first check of ci.yml (--code and --ignore),
# read out of both files, so that a later change of ci.yml that leaves the script behind fails here.
CI_YML="$HERE/../.github/workflows/ci.yml"
script_list() { awk -v n="$1" '$0 ~ "^" n "=\\(" { p = 1; next } p && /^\)/ { p = 0 } p { gsub(/^ +| +$/, ""); gsub(/\047/, ""); print }' "$CHECK"; }
ci_list() { sed -n "s/.*require-test-change.sh --code \(.*\) --test \(.*\) --ignore \(.*\)\$/\\$1/p" "$CI_YML" | head -n 1 | tr ' ' '\n' | tr -d "'"; }
lists_equal() { [ -n "$1" ] && [ "$1" = "$2" ]; }

# The workflow that runs the check (wiring: the body and the title reach the script only through env)
WF="$HERE/../.github/workflows/pr-description.yml"
wf_has() { grep -qF -- "$1" "$WF" 2>/dev/null; }
wf_case() {
  if "${@:2}"; then
    echo "ok   $1"
    pass=$((pass + 1))
  else
    echo "FAIL $1"
    failed=$((failed + 1))
  fi
}
wf_case "the workflow exists" test -f "$WF"
wf_case "the code paths of the script are the --code list of ci.yml" lists_equal "$(script_list CODE_PATHS)" "$(ci_list 1)"
wf_case "the ignore paths of the script are the --ignore list of ci.yml" lists_equal "$(script_list IGNORE_PATHS)" "$(ci_list 3)"
wf_case "the workflow passes the branch through the environment" wf_has 'PR_BRANCH: ${{ github.event.pull_request.head.ref }}'
wf_case "the workflow passes the title through the environment" wf_has 'PR_TITLE: ${{ github.event.pull_request.title }}'
wf_case "the workflow passes the body through the environment" wf_has 'PR_BODY: ${{ github.event.pull_request.body }}'
wf_case "the workflow runs on pull requests, on edit as well" wf_has 'types: [opened, edited, synchronize, reopened]'
wf_case "the job is named description, the name the merge script reads" wf_has '  description:'
wf_case "the workflow runs the check script" wf_has 'bash .github/scripts/pr-description-check.sh'
wf_case "the workflow reads the repository only" wf_has 'contents: read'
wf_case "the workflow is not pull_request_target" bash -c '! grep -qF pull_request_target "$1"' _ "$WF"
# no expression with the title or the body in a run: line (they are text of a user)
# The three values of a user (title, body, branch) stand only on their three env lines, on no other
# line of the workflow: not in a `run:` line of any form, nor in a block scalar, `if:`, `with:` or
# the concurrency group.
wf_user_text_only_in_env() {
  local bad
  bad="$(grep -nE '\$\{\{[^}]*(github\.event\.pull_request\.(title|body|head\.ref)|github\.head_ref)' "$1" |
    grep -vE '^[0-9]+: +PR_(TITLE|BRANCH|BODY): \$\{\{ github\.event\.pull_request\.(title|head\.ref|body) \}\}$' || true)"
  [ -z "$bad" ]
}
wf_case "no line of the workflow but the three env lines holds the title, the body or the branch" wf_user_text_only_in_env "$WF"
# The guard fails on the plants a reader would worry about: a block-scalar step, a single-line run,
# the branch and the head_ref form.
plant() {
  local f="$tmp/plant.yml"
  cp "$WF" "$f"
  printf '%s\n' "$@" >>"$f"
  ! wf_user_text_only_in_env "$f"
}
wf_case "the guard fails on a block-scalar run with the title on the next line" plant '      - run: |' '          echo "${{ github.event.pull_request.title }}"'
wf_case "the guard fails on a single-line run with the body" plant '      - run: echo "${{ github.event.pull_request.body }}"'
wf_case "the guard fails on the branch in a run line" plant '      - run: git checkout "${{ github.event.pull_request.head.ref }}"'
wf_case "the guard fails on github.head_ref" plant '      - run: echo "${{ github.head_ref }}"'
wf_case "the guard fails on the title in an if: line" plant '        if: ${{ contains(github.event.pull_request.title, '"'x'"') }}'

# ---------- claims ----------

expect "a [claim] title with an empty body passes with a notice" "$CODE" "[claim] ci(x): change" "" 0 0 "::notice::" "claim"
expect "a [claim] title on a prose PR with an empty body passes" "$PROSE" "[claim] docs(x): change" "" 0 0 "::notice::"
expect "a title that has [claim] later than its start is not a claim" "$PROSE" "docs(x): [claim] change" "" 1 5 "$M_LINK" "$M_TITLE"
expect "a title with a space before [claim] is not a claim" "$PROSE" " [claim] docs(x): change" "" 1 5 "$M_LINK" "$M_TITLE"
expect "an empty title with an empty body fails" "$PROSE" "" "" 1 5 "$M_LINK" "$M_TITLE"

# ---------- the body and the title are data ----------

HOSTILE_BODY=$(
  what
  printf '%s\n' \
    '## What the reviewer should look at closely' \
    'A body with $(touch pwned-sub) and `touch pwned-tick` and "quotes" and '"'single quotes'"' ;touch pwned-semi' \
    '$HOME ${IFS} \n %s %d \x41 *.md' \
    '::error::injected line' \
    "$SESSION_LINE" \
    '$(touch pwned-sub2)'
)
(cd "$PROSE" && rm -f pwned-*)
expect "a body with shell metacharacters passes and runs nothing" "$PROSE" 'docs(x): a $(touch pwned-title) `touch pwned-title2`' "$HOSTILE_BODY" 0 0 "!pwned" "!injected"
leaked=$(find "$PROSE" "$tmp" -name 'pwned*' | wc -l | tr -d '[:space:]')
if [ "$leaked" = 0 ]; then
  echo "ok   no command in the body or the title ran"
  pass=$((pass + 1))
else
  echo "FAIL no command in the body or the title ran ($leaked file(s) called pwned-*)"
  failed=$((failed + 1))
fi
expect "a body with shell metacharacters on a code PR reports the missing parts without echoing the body" "$CODE" 'feat(x): a $(touch pwned-title3)' "$HOSTILE_BODY" 1 2 \
  "$M_COVERAGE" "$M_RED" "!pwned" "!injected" "!::error::injected"
expect "a body with only metacharacters and a newline-laden title fails without running anything" "$PROSE" $'docs(x): a\n::error::forged\nb' $'$(touch pwned-x)\n`touch pwned-y`\n' 1 4 "!forged" "!pwned"
leaked=$(find "$PROSE" "$tmp" \( -name 'pwned-x' -o -name 'pwned-y' \) | wc -l | tr -d '[:space:]')
if [ "$leaked" = 0 ]; then
  echo "ok   no command in a metacharacter-only body ran"
  pass=$((pass + 1))
else
  echo "FAIL no command in a metacharacter-only body ran"
  failed=$((failed + 1))
fi
BIG=$(
  what
  reviewer
  session
  i=0
  while [ "$i" -lt 1000 ]; do
    printf '%s\n' "line $i of a long body, with | pipes | and <!-- not a comment end"
    i=$((i + 1))
  done
)
expect "a long body with a comment opener that is never closed is read, and what is before the opener counts" "$PROSE" "docs(x): change" "$BIG" 0 0 "!::error::"

# ---------- paths ----------

SPACE_PROSE=$(new_repo space-prose "docs/my notes.md" "memory/a b/c d.md")
SPACE_CODE=$(new_repo space-code "tools/my file.sh")
ok_case "prose paths with spaces need no coverage or red run" "$SPACE_PROSE" "$GOOD_PROSE"
expect "a code path with a space makes a code PR" "$SPACE_CODE" "feat(x): change" "$GOOD_PROSE" 1 2 "$M_COVERAGE" "$M_RED"
ok_case "a code path with a space passes with a full description" "$SPACE_CODE" "$GOOD_CODE"

NEWLINE_CODE=$(new_repo newline-code $'docs/a\nb.md' $'tools/x\ny.sh')
expect "a code path with a newline in its name makes a code PR and is not echoed raw" "$NEWLINE_CODE" "feat(x): change" "$GOOD_PROSE" 1 2 "$M_COVERAGE" "$M_RED"

# Each path of the code list, alone, with a prose description (the list of the test-first check of
# .github/workflows/ci.yml: --code, less --ignore)
for p in tools/a.sh x.sh docs/example.sh bootstrap/manifest.txt bootstrap/stubs/x.txt bootstrap/stubs/.github/workflows/ci.yml tools/x.txt \
  .github/workflows/x.yml .github/scripts/x.sh languages/web/a.ts languages/python/a.py .gitattributes .gitignore .shellcheckrc .simplecov; do
  r=$(new_repo "code-$(printf '%s' "$p" | tr '/.' '__')" "$p")
  expect "the path $p makes a code PR" "$r" "feat(x): change" "$GOOD_PROSE" 1 2 "$M_COVERAGE" "$M_RED"
done
# Paths that are not on the list, alone, with a prose description
for p in docs/a.md docs/BACKLOG.md memory/decisions.md STATUS.md CHANGELOG.md THIRD-PARTY-NOTICES.md README.md RULES.md \
  tools/notes.md languages/web/README.md bootstrap/stubs/licenses/NOTICE bootstrap/stubs/rules/RULES.md bootstrap/stubs/rules/EDITION bootstrap/stubs/rules/x.sh \
  .github/lock/EDITION .github/lock/pr/merge-pr.sh .github/PULL_REQUEST_TEMPLATE.md docs/design/x.md fixtures/a.txt legacy/a.js; do
  r=$(new_repo "prose-$(printf '%s' "$p" | tr '/.' '__')" "$p")
  ok_case "the path $p needs no coverage or red run" "$r" "$GOOD_PROSE"
done
# A path that only looks like one on the list
for p in docs/languages/a.py mybootstrap/a.txt docs/tools/a.txt a/bootstrap/x.txt sub/.gitignore sub/.simplecov .github/ISSUE_TEMPLATE/x.yml .github/dependabot.yml; do
  r=$(new_repo "look-$(printf '%s' "$p" | tr '/.' '__')" "$p")
  ok_case "the path $p is not on the code list" "$r" "$GOOD_PROSE"
done

MIXED=$(new_repo mixed docs/a.md memory/b.md tools/c.sh)
expect "a change of prose and one code file is a code PR" "$MIXED" "feat(x): change" "$GOOD_PROSE" 1 2 "$M_COVERAGE" "$M_RED"

DELETED=$(new_repo deleted)
(cd "$DELETED" && git checkout -q main && mkdir tools && printf 'x\n' >tools/gone.sh && git add -A && git commit -q -m 'tools in the base' &&
  git checkout -q -b change2 && git rm -q tools/gone.sh && git commit -q -m 'delete tools')
expect "a deleted code file counts as a code change" "$DELETED" "feat(x): change" "$GOOD_PROSE" 1 2 "$M_COVERAGE" "$M_RED"

EMPTY=$(new_repo empty)
ok_case "a change with no changed paths is not a code PR" "$EMPTY" "$GOOD_PROSE"

# The paths from stdin, separated by NUL
# (A bash string cannot hold a NUL, so the paths are given as arguments and printed with \0.)
# stdin_case <name> <body> <exit code> <number of ::error:: lines> <path>...
# A path that is the word LAST:<path> is the last one and gets no NUL after it.
run_stdin() {
  local body="$1" a
  shift
  {
    for a in "$@"; do
      case "$a" in
        LAST:*) printf '%s' "${a#LAST:}" ;;
        *) printf '%s\0' "$a" ;;
      esac
    done
  } | (cd "$tmp" && env PR_TITLE="docs(x): change" PR_BODY="$body" bash "$CHECK" --stdin 2>&1)
}
stdin_case() {
  local name="$1" body="$2" want="$3" nerr="$4" out got n
  shift 4
  out=$(run_stdin "$body" "$@")
  got=$?
  n=$(count_errors "$out")
  if [ "$got" = "$want" ] && [ "$n" = "$nerr" ]; then
    echo "ok   $name"
    pass=$((pass + 1))
  else
    echo "FAIL $name (exit $got, wanted $want; $n error lines, wanted $nerr)"
    printf '%s\n' "$out" | sed 's/^/     | /' | head -8
    failed=$((failed + 1))
  fi
}
stdin_case "paths on stdin: a prose path with spaces needs no coverage" "$GOOD_PROSE" 0 0 'docs/my notes.md'
stdin_case "paths on stdin: a code path with spaces needs coverage and a red run" "$GOOD_PROSE" 1 2 docs/a.md 'tools/my file.sh'
stdin_case "paths on stdin: a code path with spaces passes with a full description" "$GOOD_CODE" 0 0 'tools/my file.sh'
stdin_case "paths on stdin: a path with a newline is one path" "$GOOD_PROSE" 0 0 $'docs/a\ntools/b.txt'
stdin_case "paths on stdin: the last path without a NUL is read" "$GOOD_PROSE" 1 2 docs/a.md LAST:tools/b.sh
stdin_case "paths on stdin: no path is not a code PR" "$GOOD_PROSE" 0 0

# The base cannot be read, and bad arguments
BAD_BASE_OUT=$(cd "$PROSE" && env PR_TITLE="docs(x): change" PR_BODY="$GOOD_PROSE" PR_CHECK_BASE=no-such-ref GITHUB_BASE_REF= bash "$CHECK" 2>&1)
BAD_BASE_CODE=$?
if [ "$BAD_BASE_CODE" = 1 ] && has "$BAD_BASE_OUT" '::warning::' && has "$BAD_BASE_OUT" "$M_COVERAGE" && has "$BAD_BASE_OUT" "$M_RED"; then
  echo "ok   a base that cannot be read is a warning and the PR is treated as a code PR"
  pass=$((pass + 1))
else
  echo "FAIL a base that cannot be read is a warning and the PR is treated as a code PR (exit $BAD_BASE_CODE)"
  printf '%s\n' "$BAD_BASE_OUT" | sed 's/^/     | /' | head -8
  failed=$((failed + 1))
fi
UNSET_OUT=$(cd "$PROSE" && env -u PR_BODY -u PR_TITLE -u PR_CHECK_BASE -u GITHUB_BASE_REF bash "$CHECK" 2>&1)
UNSET_CODE=$?
if [ "$UNSET_CODE" = 1 ] && has "$UNSET_OUT" "$M_LINK"; then
  echo "ok   no title and no body in the environment fail the rules, not the script"
  pass=$((pass + 1))
else
  echo "FAIL no title and no body in the environment fail the rules, not the script (exit $UNSET_CODE)"
  printf '%s\n' "$UNSET_OUT" | sed 's/^/     | /' | head -8
  failed=$((failed + 1))
fi
ARG_OUT=$(cd "$PROSE" && env PR_TITLE=x PR_BODY=y bash "$CHECK" --bogus 2>&1)
ARG_CODE=$?
if [ "$ARG_CODE" = 2 ] && has "$ARG_OUT" '::error::'; then
  echo "ok   an unknown argument stops the check with exit 2"
  pass=$((pass + 1))
else
  echo "FAIL an unknown argument stops the check with exit 2 (exit $ARG_CODE)"
  failed=$((failed + 1))
fi

# ---------- fixtures: descriptions in the shape of real ones ----------

if [ -f "$FIXTURES/records-pr.md" ] && [ -f "$FIXTURES/code-pr.md" ]; then
  RECORDS=$(cat "$FIXTURES/records-pr.md")
  CODEPR=$(cat "$FIXTURES/code-pr.md")
  ok_case "fixture: a records PR description passes on a records PR" "$PROSE" "$RECORDS"
  ok_case "fixture: a code PR description passes on a code PR" "$CODE" "$CODEPR"
  ok_case "fixture: a code PR description passes on a prose PR" "$PROSE" "$CODEPR"
  expect "fixture: a records PR description fails on a code PR, on coverage and red run only" "$CODE" "feat(x): change" "$RECORDS" 1 2 \
    "$M_COVERAGE" "$M_RED" "!$M_LINK" "!$M_ID" "!$M_REVIEWER"
else
  echo "FAIL the fixtures records-pr.md and code-pr.md are in $FIXTURES"
  failed=$((failed + 1))
fi

# ---------- a Rules edition PR (RULES.md L § 8) ----------

ED_TITLE='chore(rules): take Rules edition 2026-12-18-abcdef0'
ED_BRANCH='chore/rules-edition-2026-12-18-abcdef0'
ED_BODY="$(
  printf '%s\n' 'Rules edition 2026-12-18-abcdef0: the edition text changes in general words.' ''
  session
)"
ED=$(new_repo edition bootstrap/stubs/rules/RULES.md bootstrap/stubs/rules/EDITION bootstrap/stubs/rules/processes/P-2.md)
expect_branch "an edition PR needs only its session link and ID, not the testing and reviewer parts" "$ED" "$ED_TITLE" "$ED_BODY" "$ED_BRANCH" 0 0 "!::error::" "edition PR"
expect_branch "an edition PR still needs the session link and ID" "$ED" "$ED_TITLE" "Rules edition taken." "$ED_BRANCH" 1 2 "$M_LINK" "$M_ID"
expect_branch "a title that is not the edition title makes the PR an ordinary one: title, reviewer and testing rules fail" "$ED" "Rules edition taken" "$ED_BODY" "$ED_BRANCH" 1 3 "$M_TITLE" "$M_REVIEWER" "$M_TESTED" "!$M_LINK"
expect_branch "the edition files on another branch are not an edition PR" "$ED" "$ED_TITLE" "$ED_BODY" "chore/other-thing" 1 2 "$M_REVIEWER" "$M_TESTED"
expect_branch "the edition files under another title are not an edition PR" "$ED" "chore(rules): change the rules" "$ED_BODY" "$ED_BRANCH" 1 2 "$M_REVIEWER" "$M_TESTED"
expect "the edition files with no branch given are not an edition PR" "$ED" "$ED_TITLE" "$ED_BODY" 1 2 "$M_REVIEWER" "$M_TESTED"
ED_EXTRA=$(new_repo edition-extra bootstrap/stubs/rules/RULES.md docs/a.md)
expect_branch "an edition branch that also changes another file is not an edition PR" "$ED_EXTRA" "$ED_TITLE" "$ED_BODY" "$ED_BRANCH" 1 2 "$M_REVIEWER" "$M_TESTED"
ED_CODE=$(new_repo edition-code bootstrap/stubs/rules/RULES.md tools/a.sh)
expect_branch "an edition branch that also changes code is not an edition PR (coverage and red run asked)" "$ED_CODE" "$ED_TITLE" "$ED_BODY" "$ED_BRANCH" 1 4 "$M_COVERAGE" "$M_RED"
ED_LOOK=$(new_repo edition-look bootstrap/stubs/rules-extra/RULES.md)
expect_branch "a folder that only starts like the edition folder is not the edition" "$ED_LOOK" "$ED_TITLE" "$ED_BODY" "$ED_BRANCH" 1 2 "$M_REVIEWER" "$M_TESTED"
expect_branch "a change with no changed paths is not an edition PR" "$(new_repo edition-empty)" "$ED_TITLE" "$ED_BODY" "$ED_BRANCH" 1 2 "$M_REVIEWER" "$M_TESTED"
ED_ONLY=$(new_repo edition-after-delete)
(cd "$ED_ONLY" && git checkout -q main && mkdir -p bootstrap/stubs/rules && printf 'x\n' >bootstrap/stubs/rules/old.md && git add -A && git commit -q -m 'old edition' &&
  git checkout -q -b change2 && git rm -q bootstrap/stubs/rules/old.md && git commit -q -m 'drop the edition')
expect_branch "a deleted edition file is an edition change" "$ED_ONLY" "$ED_TITLE" "$ED_BODY" "$ED_BRANCH" 0 0 "!::error::"
run_stdin_branch() { (cd "$tmp" && printf 'bootstrap/stubs/rules/RULES.md\0' | env PR_TITLE="$ED_TITLE" PR_BODY="$ED_BODY" PR_BRANCH="$ED_BRANCH" bash "$CHECK" --stdin 2>&1); }
if out=$(run_stdin_branch) && has "$out" "edition PR"; then
  echo "ok   an edition PR is read from the paths on stdin too"
  pass=$((pass + 1))
else
  echo "FAIL an edition PR is read from the paths on stdin too"
  printf '%s\n' "$out" | sed 's/^/     | /' | head -8
  failed=$((failed + 1))
fi

# ---------- the template (PBI-1.91) ----------
# The PR template that ships with a bootstrapped project: it has the parts the check demands, and
# untouched it fails the check (its comments are not text, its empty row is not a row).

TEMPLATE="$HERE/../.github/PULL_REQUEST_TEMPLATE.md"
if [ -f "$TEMPLATE" ]; then
  T=$(cat "$TEMPLATE")
  expect "the untouched template fails a code PR on all six rules (its comments are not text, its empty row is not a row)" "$CODE" "feat(x): change" "$T" 1 6 \
    "$M_LINK" "$M_ID" "$M_REVIEWER" "$M_TESTED" "$M_COVERAGE" "$M_RED"
  expect "the untouched template fails a prose PR on the four rules that apply" "$PROSE" "docs(x): change" "$T" 1 4 \
    "$M_LINK" "$M_ID" "$M_REVIEWER" "$M_TESTED"
  for h in 'look at closely' 'tested' 'coverage' 'red run'; do
    found=$(grep -ci "^#.*$h" "$TEMPLATE") || true
    if [ "$found" -ge 1 ]; then
      echo "ok   the template has a heading with '$h'"
      pass=$((pass + 1))
    else
      echo "FAIL the template has a heading with '$h'"
      failed=$((failed + 1))
    fi
  done
  last=$(grep -v '^[[:space:]]*$' "$TEMPLATE" | tail -1)
  if [ "$last" = 'Session: <session link>, session ID <session ID>.' ]; then
    echo "ok   the template ends with the session line"
    pass=$((pass + 1))
  else
    echo "FAIL the template ends with the session line (last line: $last)"
    failed=$((failed + 1))
  fi
  # The template with its placeholders filled in and one line of text under each heading passes
  FILLED=$(printf '%s\n' "$T" | sed -e "s|<session link>|$SESSION_LINK|" -e "s|<session ID>|$SESSION_UUID|" \
    -e '/^## .*look at closely/a\
Text.' -e '/^## .*[Tt]ested/a\
Text.' -e '/^## .*[Cc]overage/a\
\
| a | b | c |\
|---|---|---|\
| d | e | f |' -e '/^## Red run/a\
Text.')
  ok_case "the template filled in passes a code PR" "$CODE" "$FILLED"
else
  echo "FAIL the template is at $TEMPLATE"
  failed=$((failed + 1))
fi

echo
echo "passed: $pass, failed: $failed"
[ "$failed" = 0 ]
