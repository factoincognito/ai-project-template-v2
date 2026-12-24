#!/usr/bin/env bash
# Checks the title, the branch and the description of a pull request (Process P-2 §§ 1 (3), 2
# (3), 3 and 4 (5)): it has the parts the process asks of it. It does not check that the text
# is true. From the template's .github/scripts/pr-description-check.sh. merge-pr.sh runs it.
#
# Usage: pr-description-check.sh < PATHS      PATHS: the changed paths, each ended by NUL
#
# The rest of the input is in the environment (the body is never put on a command line):
#   PR_TITLE, PR_BODY   the title and the body of the pull request
#   PR_BRANCH           the name of the head branch; when it is empty the branch is not checked
#   PR_CODE_PATHS, PR_NOT_CODE_PATHS   patterns, one on a line (`*` also matches `/`): a changed
#                       path that matches one of the first and none of the second makes the pull
#                       request a code pull request (`code_paths`, `not_code_paths` of the settings)
#   PR_EDITION_ALLOWED  1 where the project's settings exempt its Rules edition PRs
#   PR_RECORDS_ONLY     1 when no changed file has a review gate (`ungated_paths` of the settings): the
#                       description then needs no testing statement and no reviewer's point (P-2 § 3 (1))
#
# A session without an ID, which says so in place of it, is refused (P-2 § 4 (8)).
#
# A title that starts with `[claim]` is exempt (P-2 § 4 (3)): a notice, exit 0.
# Otherwise every rule below that fails prints one `::error::` line, all of them
# are reported, and the exit status is 1. Exit 2 is for a wrong call.
#
# What counts as a heading: a line that starts with 1 to 6 `#` and a space, or a line, or a
# list item, that starts with bold text (`**Look closely at.** Whether ...`); the text after the
# bold part is text under it, and also under a `#` heading right before it.
# A section runs from its heading to the next heading of any level. "Text" is a
# line that is not blank once HTML comments (`<!-- ... -->`, which may span lines)
# are taken out. A fenced code block (``` or ~~~) is text, and a `#` or `<!--` in it
# is not read as a heading or a comment.
#
# A line `Review-exempt: wording` outside comments and fenced blocks prints a notice of the same
# words, whatever the rules say (RULES.md § 28 (3)): merge-pr.sh reads the exemption there.
#
# The test coverage table and the red run of a code pull request are what
# tools/review-input/description.py finds, since that is what a reviewer is given (P-2 § 3 (4)).

# ---------- the rules, as data ----------

# The start of a title that exempts the pull request.
CLAIM_PREFIX='[claim]'
# Rule: the body holds a link that starts like this, followed by the id of the session.
SESSION_LINK_PREFIX='https://claude.ai/code/session_'
# Rule: the body holds a session ID in this form (an extended regular expression).
SESSION_ID_RE='[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}'
# Rule: a heading with one of these texts (any case) with text under it, in every pull request but
# one of records.
REVIEWER_HEADINGS=('look at closely' 'look closely at')
# Rule: a heading with one of these texts (any case) with text under it, in the same pull requests:
# how it was tested (P-2 § 3 (1)). A section that says there is nothing to test counts; a pull
# request that has no such section does not, and "What I did not check" is not one. The check
# does not read the text.
TESTED_HEADINGS=('tested' 'testing' 'checked' 'verified' 'green')
# A heading with one of these words is not a testing section, whatever else it holds.
TESTED_DENIALS=('not' 'no' 'never' 'without' 'nothing' 'none' 'un' 'cannot' 'hardly' 'lacks' 'skipped')
# A Rules edition PR (RULES.md L § 8): its branch and title have these forms and every path it
# changes is under EDITION_PATH. Its description needs the session link and ID and nothing else
# (the title and branch rules stay): L § 8 (2) lets it carry only the edition id and what changed.
EDITION_BRANCH_RE='^chore/rules-edition-[A-Za-z0-9._-]+$'
EDITION_TITLE_RE='^chore\(rules\): take Rules edition [A-Za-z0-9._-]+$'
EDITION_PATH='bootstrap/stubs/rules/?*'

# Rule: the title reads <type>(<scope>): <summary> with a type of P-2 § 1 (3) and a summary that
# starts in lower case (P-2 § 2 (3)); imperative mood is for the reader and is not checked.
TITLE_RE='^(feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert)\([A-Za-z0-9._/-]+\): [a-z]'
# Rule: the branch is <type>/<short-description> with a type of P-2 § 1 (3), or a name a tool
# assigns (claude/..., or the bootstrapper's bootstrap-setup with its title "Set up <name>", P-2 §
# 1 (4)).
BRANCH_RE='^((feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert)|claude)/[A-Za-z0-9._/-]+$'

# ---------- the messages ----------

MSG_LINK="no session link: the description needs a link that starts with $SESSION_LINK_PREFIX and ends with the id of the session (P-2 § 4 (5))."
MSG_ID='no session ID: the description needs the session ID in UUID form, 8-4-4-4-12 hex digits (P-2 § 4 (5)).'
MSG_REVIEWER="no reviewer's point: the description needs a heading with \"look at closely\" or \"look closely at\" and text under it before the next heading (P-2 § 3 (1))."
MSG_TESTED="no testing statement: the description needs a heading with \"tested\", \"testing\", \"checked\", \"verified\" or \"green\" (for example \"How tested\") and text under it before the next heading; a PR with nothing to test says so there (P-2 § 3 (1))."
MSG_COVERAGE='no test coverage table: a code PR needs a table whose header has a cell with the word "test" and that has a row with something in it (P-2 § 3 (2), (4)).'
MSG_TITLE='the title does not read <type>(<scope>): <summary> with a type of P-2 § 1 (3) and a summary that starts in lower case (P-2 § 2 (3)).'
MSG_BRANCH='the branch is not <type>/<short-description> with a type of P-2 § 1 (3), or claude/... (P-2 § 1 (3), (4)): rename the branch.'
MSG_RED='no red run: a code PR needs a heading or bold line that starts "Red run" with a fenced block or the link of a CI run under it (P-2 § 3 (2), (4)).'

set -uo pipefail

# Escape what GitHub reads as a workflow command: a file name may hold a newline.
escape() {
  local s="$1"
  s="${s//\%/%25}"
  s="${s//$'\r'/%0D}"
  s="${s//$'\n'/%0A}"
  printf '%s' "$s"
}

if [ "$#" -ne 0 ]; then
  echo "::error::pr-description-check: unknown argument '$(escape "$1")'"
  exit 2
fi
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

title="${PR_TITLE:-}"
body="${PR_BODY:-}"

# ---------- a claim is exempt ----------

case "$title" in
  "$CLAIM_PREFIX"*)
    echo "::notice::pr-description-check: the title starts with $CLAIM_PREFIX: a claim has no description to check yet (P-2 § 4 (3))."
    exit 0
    ;;
esac

# ---------- what changed ----------

code_path="" # the first changed path that is on the code list
paths=()
while IFS= read -r -d '' p || [ -n "$p" ]; do paths+=("$p"); done
mapfile -t CODE_PATHS < <(grep . <<<"${PR_CODE_PATHS:-}")
mapfile -t IGNORE_PATHS < <(grep . <<<"${PR_NOT_CODE_PATHS:-}")

is_code_path() {
  local pat
  for pat in ${IGNORE_PATHS[@]+"${IGNORE_PATHS[@]}"}; do
    # shellcheck disable=SC2254 # the pattern is meant to be a glob
    case "$1" in $pat) return 1 ;; esac
  done
  for pat in ${CODE_PATHS[@]+"${CODE_PATHS[@]}"}; do
    # shellcheck disable=SC2254 # the pattern is meant to be a glob
    case "$1" in $pat) return 0 ;; esac
  done
  return 1
}

for p in ${paths[@]+"${paths[@]}"}; do
  if is_code_path "$p"; then
    code_path="$p"
    break
  fi
done
is_code=0
[ -z "$code_path" ] || is_code=1

# A Rules edition PR needs a branch, at least one changed path, and every path under EDITION_PATH.
edition=0
if [ "${PR_EDITION_ALLOWED:-0}" = 1 ] && [ "${#paths[@]}" -gt 0 ] && [[ ${PR_BRANCH:-} =~ $EDITION_BRANCH_RE ]] && [[ $title =~ $EDITION_TITLE_RE ]]; then
  edition=1
  for p in "${paths[@]}"; do
    # shellcheck disable=SC2254 # the pattern is meant to be a glob
    case "$p" in $EDITION_PATH) ;; *) edition=0 ;; esac
  done
fi

# ---------- read the body ----------

in_comment=0
in_fence=0
stripped=""

# strip_comments <line>: sets $stripped to the line without its HTML comments and keeps
# in_comment for a comment that goes on in the next line.
strip_comments() {
  local rest="$1" out=""
  while :; do
    if [ "$in_comment" -eq 1 ]; then
      case "$rest" in
        *'-->'*)
          rest=${rest#*-->}
          in_comment=0
          ;;
        *) break ;;
      esac
    else
      case "$rest" in
        *'<!--'*)
          out+=${rest%%'<!--'*}
          rest=${rest#*'<!--'}
          in_comment=1
          ;;
        *)
          out+=$rest
          break
          ;;
      esac
    fi
  done
  stripped=$out
}

heading_re='^[[:space:]]{0,3}#{1,6}([[:space:]]|$)'
bold_re='^[[:space:]]*([-*+][[:space:]]+)?\*\*([^*]+)\*\*(.*)$'
fence_re='^[[:space:]]*(`{3,}|~{3,})(.*)$' # a fence closes with its own character, at least as long, and nothing after it
text_re='[^[:space:]]'

h_text=()      # the text of each heading
h_has_text=()  # 1 when there is text under it before the next heading
sec=-1
exempt=0   # 1 when a line says Review-exempt: wording
visible="" # the body without its comments, for the session rules

while IFS= read -r line || [ -n "$line" ]; do
  line=${line%$'\r'}
  if [ "$in_fence" -eq 1 ]; then
    stripped=$line
  else
    strip_comments "$line"
  fi
  visible+=$stripped$'\n'

  if [ "$in_fence" -eq 1 ]; then
    if [[ $stripped =~ $fence_re ]] && [[ ${BASH_REMATCH[1]} == "$fence"* ]] && ! [[ ${BASH_REMATCH[2]} =~ $text_re ]]; then
      in_fence=0
    elif [ "$sec" -ge 0 ] && [[ $stripped =~ $text_re ]]; then
      h_has_text[sec]=1
    fi
    continue
  fi

  if [[ $stripped =~ $fence_re ]]; then
    in_fence=1
    fence=${BASH_REMATCH[1]}
    continue
  fi

  if ! [[ $stripped =~ $text_re ]]; then
    continue
  fi

  if [[ $stripped =~ ^Review-exempt:\ wording[[:space:]]*$ ]]; then exempt=1; fi
  trimmed=${stripped#"${stripped%%[![:space:]]*}"}

  if [[ $stripped =~ $heading_re ]]; then
    sec=$((sec + 1))
    h_text[sec]=$trimmed
    h_has_text[sec]=0
    continue
  fi
  if [[ $stripped =~ $bold_re ]]; then
    lead=${BASH_REMATCH[2]} after=${BASH_REMATCH[3]}
    with_text=0
    if [[ $after =~ [^[:space:]:.] ]]; then with_text=1; fi
    if [ "$sec" -ge 0 ] && [ "$with_text" -eq 1 ] && [[ ${h_text[sec]} == '#'* ]]; then h_has_text[sec]=1; fi
    sec=$((sec + 1))
    h_text[sec]=$lead
    h_has_text[sec]=$with_text
    continue
  fi

  [ "$sec" -ge 0 ] || continue
  h_has_text[sec]=1
done <<<"$body"

# ---------- the rules ----------

# has_reviewer_section: a heading with one of REVIEWER_HEADINGS (any case) that has text under it
has_reviewer_section() {
  local i phrase found=1
  shopt -s nocasematch
  for i in "${!h_text[@]}"; do
    for phrase in "${REVIEWER_HEADINGS[@]}"; do
      if [[ ${h_text[i]} == *"$phrase"* ]] && [ "${h_has_text[i]}" -eq 1 ]; then found=0; fi
    done
  done
  shopt -u nocasematch
  return $found
}

# reviewer_parts: "table" when the description, without its comments, has a test coverage table
# with a row that holds something, "red" when it has a red run, as the reviewer's tool finds them
reviewer_parts() {
  python3 -I -B -c '
import importlib.util, re, sys
spec = importlib.util.spec_from_file_location("description", sys.argv[1])
tool = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tool)
text = sys.stdin.buffer.read().decode("utf-8", "replace")
if any(re.search(r"[^\s|:-]", row) for table in tool.tables(text) for row in table.splitlines()[2:]):
    print("table")
if tool.red_runs(text):
    print("red")' "$here/../review-input/description.py" <<<"$visible"
}

# has_tested_section: a heading with text under it that names how the pull request was tested.
# The heading is read as words (case and punctuation do not matter): one of TESTED_HEADINGS must
# stand in it as whole words ("Contested points" does not hold "tested"), and the heading must
# hold none of TESTED_DENIALS and no contraction of "not" ("What was not tested" says the opposite).
has_tested_section() {
  local i words raw h d
  for i in "${!h_text[@]}"; do
    [ "${h_has_text[i]}" -eq 1 ] || continue
    raw="$(printf '%s' "${h_text[i]}" | tr '[:upper:]' '[:lower:]')"
    # any contraction of "not" (wasn't, isn't, hasn't, couldn't, won't), with either apostrophe
    [[ $raw == *"n't"* || $raw == *"n’t"* ]] && continue
    words=" $(printf '%s' "$raw" | tr -c 'a-z0-9\n' ' ' | tr -s ' ') "
    for d in "${TESTED_DENIALS[@]}"; do
      [[ $words == *" $d "* ]] && continue 2
    done
    for h in "${TESTED_HEADINGS[@]}"; do
      [[ $words == *" $h "* ]] && return 0
    done
  done
  return 1
}

has_session_link() {
  local rest="$visible"
  while [[ $rest == *"$SESSION_LINK_PREFIX"* ]]; do
    rest=${rest#*"$SESSION_LINK_PREFIX"}
    if [[ $rest =~ ^[A-Za-z0-9] ]]; then return 0; fi
  done
  return 1
}

has_session_id() {
  [[ $visible =~ (^|[^0-9A-Fa-f])$SESSION_ID_RE($|[^0-9A-Fa-f]) ]]
}

[ "$exempt" -eq 0 ] || echo "::notice::pr-description-check: Review-exempt: wording"
failed=0
fail() {
  echo "::error::pr-description-check: $1"
  failed=$((failed + 1))
}

setup=0
if [ "${PR_BRANCH:-}" = bootstrap-setup ]; then setup=1; fi
[[ $title =~ $TITLE_RE ]] || { [ "$setup" -eq 1 ] && [[ $title == 'Set up '?* ]]; } || fail "$MSG_TITLE"
if [ -n "${PR_BRANCH:-}" ]; then
  [[ $PR_BRANCH =~ $BRANCH_RE ]] || [ "$setup" -eq 1 ] || fail "$MSG_BRANCH (got: $(escape "$PR_BRANCH"))"
fi
has_session_link || fail "$MSG_LINK"
has_session_id || fail "$MSG_ID"
records=0
if [ "$edition" -eq 0 ]; then
  if [ "${PR_RECORDS_ONLY:-0}" = 1 ]; then
    records=1
  else
    has_reviewer_section || fail "$MSG_REVIEWER"
    has_tested_section || fail "$MSG_TESTED"
  fi
  if [ "$is_code" -eq 1 ]; then
    parts=$(reviewer_parts) || fail "cannot look for the test coverage table and the red run (tools/review-input/description.py)."
    [[ $parts == *table* ]] || fail "$MSG_COVERAGE"
    [[ $parts == *red* ]] || fail "$MSG_RED"
  fi
fi

if [ "$failed" -gt 0 ]; then
  echo "pr-description-check: $failed rule(s) failed" >&2
  exit 1
fi

if [ "$edition" -eq 1 ]; then
  echo "pr-description-check: a Rules edition PR (RULES.md L § 8): the session link and ID, the title and the branch pass"
elif [ "$records" -eq 1 ]; then
  echo "pr-description-check: a records PR, no changed file has a review gate: the rules for it pass"
elif [ "$is_code" -eq 1 ]; then
  echo "pr-description-check: a code PR (for example $(escape "$code_path")): all rules pass"
else
  echo "pr-description-check: no code path changed: the rules for a prose PR pass"
fi
exit 0
