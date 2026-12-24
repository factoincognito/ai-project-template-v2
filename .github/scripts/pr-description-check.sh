#!/usr/bin/env bash
# Checks the description of a pull request (P-2 § 3 and § 4 (5)): it has the parts
# the Process asks of it. It does not read the commits and does not check that the
# text is true, only that the parts are there.
#
# Usage:
#   pr-description-check.sh            changed paths come from git (see below)
#   pr-description-check.sh --stdin    changed paths come from stdin, separated by NUL
#
# Input, all through the environment (the body is never put on a command line):
#   PR_TITLE   the title of the pull request
#   PR_BODY    the body of the pull request
#   PR_BRANCH  the name of the head branch (P-2 § 1 (3)); when it is not set the branch is not checked
#   PR_CHECK_BASE   (tests) the base to compare with; else origin/$GITHUB_BASE_REF
#
# A title that starts with `[claim]` is exempt (P-2 § 4 (3)): a notice, exit 0.
# Otherwise every rule below that fails prints one `::error::` line, all of them
# are reported, and the exit status is 1. Exit 2 is for a bad argument.
#
# What counts as a heading: a line that starts with 1 to 6 `#` and a space, or a
# line that is bold from end to end (`**text**`, a colon after it allowed).
# A section runs from its heading to the next heading of any level. "Text" is a
# line that is not blank once HTML comments (`<!-- ... -->`, which may span lines)
# are taken out. A fenced code block (``` or ~~~) is text, and a `#` or `<!--` in it
# is not read as a heading or a comment. A table row is a line that starts with `|`;
# the first row of a table is its header, the second must be the `|---|` row, and a
# data row counts when a cell holds something other than spaces and dashes.
#
# Which files changed: `git diff` from the merge base of <base> and HEAD, with
# renames off, so both the old and the new path of a rename count, and deleted
# files count. A base that cannot be read is a warning and the pull request is
# treated as a code pull request.

# ---------- the rules, as data ----------

# The start of a title that exempts the pull request.
CLAIM_PREFIX='[claim]'
# Rule: the body holds a link that starts like this, followed by the id of the session.
SESSION_LINK_PREFIX='https://claude.ai/code/session_'
# Rule: the body holds a session ID in this form (an extended regular expression).
SESSION_ID_RE='[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}'
# Rule: a heading with this text (any case) with text under it, in every pull request.
REVIEWER_HEADING='look at closely'
# Rule: a heading with one of these texts (any case) with text under it, in every pull request:
# how it was tested (P-2 § 3 (1)). A section that says there is nothing to test counts; a pull
# request that has no such section does not, and "What I did not check" is not one. The check
# does not read the text.
TESTED_HEADINGS=('tested' 'testing' 'how it was checked')
# A heading with one of these words is not a testing section, whatever else it holds.
TESTED_DENIALS=('not' 'no' 'never' 'without' 'nothing' 'none' 'un' 'cannot' 'hardly' 'lacks' 'skipped')
# Rules for a code pull request: a heading with this text with a table with a data row
# under it, and a heading with this text with text under it.
COVERAGE_HEADING='coverage'
RED_RUN_HEADING='red run'
# A changed path that matches one of CODE_PATHS (bash `case` patterns; `*` also matches `/`) and
# none of IGNORE_PATHS makes the pull request a code pull request. The lists are those of the
# test-first check of .github/workflows/ci.yml (--code and --ignore): what is built, tested or
# run, not prose.
CODE_PATHS=(
  '*.sh'
  'bootstrap/*'
  'tools/*'
  '.github/workflows/*'
  '.github/scripts/*'
  'languages/*'
  '.gitattributes'
  '.gitignore'
  '.shellcheckrc'
  '.simplecov'
)
IGNORE_PATHS=(
  '*.md'
  'bootstrap/stubs/licenses/*'
  'bootstrap/stubs/rules/*'
  '.github/lock/*'
)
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
# assigns (claude/..., P-2 § 1 (4)).
BRANCH_RE='^((feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert)|claude)/[A-Za-z0-9._/-]+$'

# ---------- the messages ----------

MSG_LINK="no session link: the description needs a link that starts with $SESSION_LINK_PREFIX and ends with the id of the session (P-2 § 4 (5))."
MSG_ID='no session ID: the description needs the session ID in UUID form, 8-4-4-4-12 hex digits (P-2 § 4 (5)).'
MSG_REVIEWER="no reviewer's point: the description needs a heading with \"$REVIEWER_HEADING\" and text under it before the next heading (P-2 § 3 (1))."
MSG_TESTED="no testing statement: the description needs a heading with \"tested\", \"testing\" or \"how it was checked\" (for example \"How tested\") and text under it before the next heading; a PR with nothing to test says so there (P-2 § 3 (1))."
MSG_COVERAGE="no coverage table: a code PR needs a heading with \"$COVERAGE_HEADING\" and, under it before the next heading, a table with a data row that has something in a cell (P-2 § 3 (2))."
MSG_TITLE='the title does not read <type>(<scope>): <summary> with a type of P-2 § 1 (3) and a summary that starts in lower case (P-2 § 2 (3)).'
MSG_BRANCH='the branch is not <type>/<short-description> with a type of P-2 § 1 (3), or claude/... (P-2 § 1 (3), (4)): rename the branch.'
MSG_RED="no red run: a code PR needs a heading with \"$RED_RUN_HEADING\" and text under it before the next heading (P-2 § 3 (2))."

set -uo pipefail

# Escape what GitHub reads as a workflow command: a file name may hold a newline.
escape() {
  local s="$1"
  s="${s//\%/%25}"
  s="${s//$'\r'/%0D}"
  s="${s//$'\n'/%0A}"
  printf '%s' "$s"
}

from_stdin=0
case "${1:-}" in
  "") ;;
  --stdin) from_stdin=1 ;;
  *)
    echo "::error::pr-description-check: unknown argument '$(escape "$1")'"
    exit 2
    ;;
esac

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
unreadable=0
paths=()
if [ "$from_stdin" -eq 1 ]; then
  while IFS= read -r -d '' p || [ -n "$p" ]; do paths+=("$p"); done
else
  base=${PR_CHECK_BASE:-origin/${GITHUB_BASE_REF:-}}
  list=$(mktemp)
  trap 'rm -f "$list"' EXIT
  if git diff --name-only --no-renames -z "$base"...HEAD >"$list" 2>/dev/null; then
    while IFS= read -r -d '' p; do paths+=("$p"); done <"$list"
  else
    unreadable=1
    echo "::warning::pr-description-check: cannot read the diff from '$(escape "$base")': the pull request is treated as a code pull request" >&2
  fi
fi

is_code_path() {
  local pat
  for pat in "${IGNORE_PATHS[@]}"; do
    # shellcheck disable=SC2254 # the pattern is meant to be a glob
    case "$1" in $pat) return 1 ;; esac
  done
  for pat in "${CODE_PATHS[@]}"; do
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
if [ "$unreadable" -eq 1 ] || [ -n "$code_path" ]; then is_code=1; fi

# A Rules edition PR needs a branch, at least one changed path, a readable diff, and every path under
# EDITION_PATH.
edition=0
if [ "$unreadable" -eq 0 ] && [ "${#paths[@]}" -gt 0 ] && [[ ${PR_BRANCH:-} =~ $EDITION_BRANCH_RE ]] && [[ $title =~ $EDITION_TITLE_RE ]]; then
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
bold_re='^[[:space:]]{0,3}\*\*[^*].*\*\*[[:space:]:]*$'
fence_re='^[[:space:]]{0,3}(```|~~~)'
separator_re='^\|[[:space:]:|-]*-[[:space:]:|-]*$'
text_re='[^[:space:]]'

h_text=()      # the text of each heading
h_has_text=()  # 1 when there is text under it before the next heading
h_has_table=() # 1 when there is a table with a data row under it
sec=-1
visible="" # the body without its comments, for the session rules
tbl_row=0
tbl_sep=0

while IFS= read -r line || [ -n "$line" ]; do
  line=${line%$'\r'}
  if [ "$in_fence" -eq 1 ]; then
    stripped=$line
  else
    strip_comments "$line"
  fi
  visible+=$stripped$'\n'

  if [ "$in_fence" -eq 1 ]; then
    if [[ $stripped =~ $fence_re ]]; then
      in_fence=0
    elif [ "$sec" -ge 0 ] && [[ $stripped =~ $text_re ]]; then
      h_has_text[sec]=1
    fi
    continue
  fi

  if [[ $stripped =~ $fence_re ]]; then
    in_fence=1
    tbl_row=0
    tbl_sep=0
    continue
  fi

  if ! [[ $stripped =~ $text_re ]]; then
    tbl_row=0
    tbl_sep=0
    continue
  fi

  trimmed=${stripped#"${stripped%%[![:space:]]*}"}

  if [[ $stripped =~ $heading_re ]] || [[ $stripped =~ $bold_re ]]; then
    sec=$((sec + 1))
    h_text[sec]=$trimmed
    h_has_text[sec]=0
    h_has_table[sec]=0
    tbl_row=0
    tbl_sep=0
    continue
  fi

  [ "$sec" -ge 0 ] || continue
  h_has_text[sec]=1

  if [[ $trimmed == '|'* ]]; then
    tbl_row=$((tbl_row + 1))
    if [ "$tbl_row" -eq 2 ]; then
      if [[ $trimmed =~ $separator_re ]]; then tbl_sep=1; else tbl_sep=0; fi
    elif [ "$tbl_row" -gt 2 ] && [ "$tbl_sep" -eq 1 ]; then
      cells=${trimmed//[|[:space:]-]/}
      if [ -n "$cells" ]; then h_has_table[sec]=1; fi
    fi
  else
    tbl_row=0
    tbl_sep=0
  fi
done <<<"$body"

# ---------- the rules ----------

# has_section <phrase> <text|table>: a heading with the phrase (any case) that has text, or a
# table with a data row, under it
has_section() {
  local i found=1
  shopt -s nocasematch
  for i in "${!h_text[@]}"; do
    if [[ ${h_text[i]} == *"$1"* ]]; then
      if [ "$2" = table ]; then
        [ "${h_has_table[i]}" -eq 1 ] && found=0
      else
        [ "${h_has_text[i]}" -eq 1 ] && found=0
      fi
    fi
  done
  shopt -u nocasematch
  return $found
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

failed=0
fail() {
  echo "::error::pr-description-check: $1"
  failed=$((failed + 1))
}

[[ $title =~ $TITLE_RE ]] || fail "$MSG_TITLE"
if [ -n "${PR_BRANCH:-}" ]; then
  [[ $PR_BRANCH =~ $BRANCH_RE ]] || fail "$MSG_BRANCH (got: $(escape "$PR_BRANCH"))"
fi
has_session_link || fail "$MSG_LINK"
has_session_id || fail "$MSG_ID"
if [ "$edition" -eq 0 ]; then
  has_section "$REVIEWER_HEADING" text || fail "$MSG_REVIEWER"
  has_tested_section || fail "$MSG_TESTED"
  if [ "$is_code" -eq 1 ]; then
    has_section "$COVERAGE_HEADING" table || fail "$MSG_COVERAGE"
    has_section "$RED_RUN_HEADING" text || fail "$MSG_RED"
  fi
fi

if [ "$failed" -gt 0 ]; then
  echo "pr-description-check: $failed rule(s) failed" >&2
  exit 1
fi

if [ "$edition" -eq 1 ]; then
  echo "pr-description-check: a Rules edition PR (RULES.md L § 8): the session link and ID, the title and the branch pass"
elif [ "$is_code" -eq 1 ]; then
  if [ -n "$code_path" ]; then
    echo "pr-description-check: a code PR (for example $(escape "$code_path")): all rules pass"
  else
    echo "pr-description-check: treated as a code PR: all rules pass"
  fi
else
  echo "pr-description-check: no code path changed: the rules for a prose PR pass"
fi
exit 0
