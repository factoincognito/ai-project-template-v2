#!/usr/bin/env bash
# Tests for tools/check-backlog-slips.sh.
# Usage: bash tools/test-check-backlog-slips.sh
# Template-only: tools/ is not in bootstrap/manifest.txt.
#
# Every case runs on a fixture file. The repo's own docs/BACKLOG.md is in
# bootstrap/not-read-by-tests.txt, so no test here reads it (the test jobs
# delete it before the suites run, and a checkout there has no history
# either); the text of PBI-1.99 as it was before and after it got its due
# date (PR #609) is kept below as a fixture. The CI build job runs the
# check on the real file instead.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
CHECK="$HERE/check-backlog-slips.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

PASSED=0
FAILED=0
FAILED_NAMES=()

# ---------- harness ----------

run_test() {
  local name="$1"
  local log="$WORK/$name.log" rc
  set +e
  (
    set -euo pipefail
    "$name"
  ) >"$log" 2>&1
  rc=$?
  set -e
  if [ "$rc" -eq 0 ]; then
    PASSED=$((PASSED + 1))
    echo "ok   $name"
  else
    FAILED=$((FAILED + 1))
    FAILED_NAMES+=("$name")
    echo "FAIL $name"
    sed 's/^/     | /' "$log"
  fi
}

die() {
  echo "assertion failed: $*" >&2
  exit 1
}

# A backlog file written from stdin to a fresh path that is echoed.
backlog() {
  local f
  f="$(mktemp "$WORK/backlog.XXXXXX")"
  cat >"$f"
  echo "$f"
}

# run_check <args...>: runs the check; its exit status is in RC, its
# output in $WORK/out and $WORK/err.
run_check() {
  RC=0
  bash "$CHECK" "$@" >"$WORK/out" 2>"$WORK/err" || RC=$?
}

show_err() {
  echo "--- stdout:" >&2
  cat "$WORK/out" >&2
  echo "--- stderr:" >&2
  cat "$WORK/err" >&2
}

expect_pass() {
  run_check "$@"
  [ "$RC" -eq 0 ] || {
    show_err
    die "exit $RC, want 0: $*"
  }
}

# expect_fail <expected-stderr-substring> <args...>: exit 1 and the text on stderr.
expect_fail() {
  local msg="$1"
  shift
  run_check "$@"
  [ "$RC" -eq 1 ] || {
    show_err
    die "exit $RC, want 1: $*"
  }
  grep -qF -- "$msg" "$WORK/err" || {
    show_err
    die "stderr lacks: $msg"
  }
}

# expect_usage_error <expected-stderr-substring> <args...>: exit 2.
expect_usage_error() {
  local msg="$1"
  shift
  run_check "$@"
  [ "$RC" -eq 2 ] || {
    show_err
    die "exit $RC, want 2: $*"
  }
  grep -qF -- "$msg" "$WORK/err" || {
    show_err
    die "stderr lacks: $msg"
  }
}

# err_lacks <text>: stderr of the last run does not hold the text.
err_lacks() {
  ! grep -qF -- "$1" "$WORK/err" || {
    show_err
    die "stderr holds: $1"
  }
}

# ---------- the real PBI-1.99 ----------

# The entry as it stood at fc6fcd7 (git show fc6fcd7:docs/BACKLOG.md, lines
# 388 to 400): "Measure. Not made." and no due date. It is the slip of
# audit finding F28: PR #605 added it and nothing refused it.
pbi_199_before() {
  cat <<'EOF'
- **[LATER] PBI-1.99** (Claude, 2026-12-20, slips of the unattended batch of PBI-1.78 and PBI-1.97; not yet specced, reviewed or intent-approved; no decision of Adam's needed for the record, the measure needs a design) — Two claims of the session's own in PR descriptions proved wrong (Process P-8 § 7).

  1. **#600:** the coverage row said the test asserts that the comparison does not fail on an empty patch; it asserts only the verdict (a failing comparison also gives "no"). Found by the Crog review. Corrected in the description.
  2. **#601:** the description said CI runs `bootstrap/test.sh` on the Windows and bash 3.2 legs; it runs once, on ubuntu (`scripts-test`); the legs run `bootstrap/test-bootstrap-project.sh`. Found by the Crog review. Corrected in the description. One more: the names of the four element cases of #603 said more than they assert (found by the review, fixed in a second head).

  **Cause (inferred).** The sentences were written from the author's picture of the suite and the workflow, not read back from the test or the workflow file before the description was posted; each coverage row was written from what the test was meant to do.

  **Measure.** Not made. A promise to take more care is none (P-8 § 7 (2) (c)). Candidates to design: a step of the PR description check that lists, for each "CI runs X on Y" sentence of the description, the workflow lines it rests on (no check can read the sentence, so this is a template line of "How tested" that asks for the job name and workflow line); and, for each coverage row, the quoted assertion line of the test instead of a paraphrase. Needs a spec and Adam's view on whether the template's description check may grow.

  **Done when.** A measure that works without a session remembering is on `main`, or the entry is closed with a reason.

- **[LATER] PBI-1.56** (Adam, 2026-10-01; moved 2026-11-08 from the product office's PO-12) — Renew the bootstrapper's publish token `fi-bootstrap-publish` before it expires on 2027-10-02.
  Create a new token with the same permissions (Contents and Workflows, read and write, only `factoincognito/ai-project-bootstrap`), update the `BOOTSTRAP_PUSH_TOKEN` secret in this repository, and delete the old token. Adam does all three; a session cannot. A calendar reminder goes in around 2027-09-18. The setup this token belongs to is described under PBI-1.10.
EOF
}

# The same entry as it stands on main: the one change is "; due 2026-12-28"
# at the end of the notes (#609).
pbi_199_main() {
  local text had
  text="$(pbi_199_before)"
  had="$text"
  text="${text/the measure needs a design)/the measure needs a design; due 2026-12-28)}"
  [ "$text" != "$had" ] || die "the fixture text of PBI-1.99 no longer has the place for its due date"
  printf '%s\n' "$text"
}

# ---------- happy path and the rule ----------

test_not_made_without_due_is_refused_and_named() {
  local f
  f="$(
    backlog <<'EOF'
# Backlog

- **[NEXT] PBI-9.1** (Claude, 2026-12-21) — A slip.

  **Measure.** Not made. A candidate: a check.
EOF
  )"
  expect_fail 'PBI-9.1 (line 3)' "$f"
  grep -qF 'Not made' "$WORK/err" || die "stderr does not say what the measure is"
  grep -qF 'due YYYY-MM-DD' "$WORK/err" || die "stderr does not say what is missing"
}

test_not_made_with_due_passes() {
  local f
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** (Claude, 2026-12-21; due 2026-12-28) — A slip.

  **Measure.** Not made. A candidate: a check.
EOF
  )"
  expect_pass "$f"
}

test_due_anywhere_in_the_entry_counts() {
  local f
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** (Claude, 2026-12-21) — A slip.

  **Measure.** Not made. A candidate: a check.

  **Done when.** The check is on main, due 2026-12-28.
EOF
  )"
  expect_pass "$f"
}

test_persisted_without_due_is_refused() {
  local f
  f="$(
    backlog <<'EOF'
- **[LATER] PBI-9.2** (Claude, 2026-12-21) — A slip.

  **Measure.** Persisted as PBI-9.3.
EOF
  )"
  expect_fail 'PBI-9.2 (line 1)' "$f"
  grep -qF 'Persisted' "$WORK/err" || die "stderr does not say the measure is persisted"
}

test_persisted_with_due_passes() {
  local f
  f="$(
    backlog <<'EOF'
- **[LATER] PBI-9.2** (Claude, 2026-12-21; due 2026-12-30) — A slip.

  **Measure.** Persisted as PBI-9.3.
EOF
  )"
  expect_pass "$f"
}

test_measure_without_bold_marks_is_judged() {
  local f
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** (Claude, 2026-12-21) — A slip.

  Measure. Not made.

- **[NEXT] PBI-9.2** (Claude, 2026-12-21) — A slip.

  Measure. Persisted.
EOF
  )"
  expect_fail 'PBI-9.1 (line 1)' "$f"
  grep -qF 'PBI-9.2 (line 5)' "$WORK/err" || die "the second entry is not named"
}

test_not_made_and_persisted_match_in_any_case() {
  local f
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** — A slip.

  **Measure.** NOT MADE.

- **[NEXT] PBI-9.2** — A slip.

  **Measure.** persisted.

- **[NEXT] PBI-9.3** — A slip.

  **Measure.** not   made yet.
EOF
  )"
  expect_fail 'PBI-9.1 (line 1)' "$f"
  grep -qF 'PBI-9.2 (line 5)' "$WORK/err" || die "persisted in lower case is not judged"
  grep -qF 'PBI-9.3 (line 9)' "$WORK/err" || die "not made with two spaces is not judged"
}

test_a_list_item_or_indent_before_the_measure_is_judged() {
  local f
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** — A slip.
  - **Measure.** Not made.

- **[NEXT] PBI-9.2** — A slip.
    1. Measure. Persisted.
EOF
  )"
  expect_fail 'PBI-9.1 (line 1)' "$f"
  grep -qF 'PBI-9.2 (line 4)' "$WORK/err" || die "the numbered item is not judged"
}

test_every_open_marker_is_judged() {
  local f m
  for m in NOW NEXT LATER BLOCKED; do
    f="$(
      backlog <<EOF
- **[$m] PBI-9.1** — A slip.

  **Measure.** Not made.
EOF
    )"
    expect_fail 'PBI-9.1 (line 1)' "$f"
  done
}

test_done_entry_is_not_judged() {
  local f
  f="$(
    backlog <<'EOF'
- **[DONE] PBI-9.1** (Claude, 2026-12-21) — A slip.

  **Measure.** Not made.

- **[DONE] PBI-9.2** (Claude, 2026-12-21) — A slip.

  **Measure.** Persisted.
EOF
  )"
  expect_pass "$f"
  grep -qF '0 judged' "$WORK/out" || {
    show_err
    die "a done entry was counted as judged"
  }
}

test_entry_without_a_measure_paragraph_passes() {
  local f
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** (Claude, 2026-12-21) — Not a slip.

  Nothing here is a measure paragraph.
EOF
  )"
  expect_pass "$f"
}

test_a_made_measure_passes_without_due() {
  local f
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** (Claude, 2026-12-21) — A slip.

  **Measure.** Made: tools/check-backlog-slips.sh refuses it.

- **[NEXT] PBI-9.2** (Claude, 2026-12-21) — A slip.

  **Measure.** A check that refuses it, not made by hand.
EOF
  )"
  expect_pass "$f"
}

test_the_plain_label_is_read_only_at_the_start_of_a_line() {
  # An entry may quote "Measure. Not made" in the middle of a line (PBI-1.104
  # does, of PBI-1.99); that is not a measure of its own. "Not made" without
  # the label is not one either.
  local f
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** — A slip. PBI-8 said "Measure. Not made." and had no date.

  The cause is that the check was not made. Measure. Not made is quoted here,
  and so is Measure. Persisted.
EOF
  )"
  expect_pass "$f"
}

test_the_bold_label_is_read_anywhere_in_a_line() {
  # A continuation line, and an entry written as one line (PBI-1.103's shape):
  # the label is in the middle of the line.
  local f
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** — A slip.

  The cause is a missing check. **Measure.** Not made. A candidate: a check.
EOF
  )"
  expect_fail 'PBI-9.1 (line 1)' "$f"
  grep -qF 'Not made' "$WORK/err" || die "stderr does not say what the measure is"
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.2** — A slip. **Measure.** Persisted as PBI-9.3.
EOF
  )"
  expect_fail 'PBI-9.2 (line 1)' "$f"
  grep -qF 'Persisted' "$WORK/err" || die "stderr does not say the measure is persisted"
}

test_a_one_line_entry_with_a_bold_measure_needs_its_due_date() {
  local f
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** (Claude, 2026-12-21) — A slip in one line. **Measure.** Not made. Done when: it is.
EOF
  )"
  expect_fail 'PBI-9.1 (line 1)' "$f"
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** (Claude, 2026-12-21; due 2026-12-28) — A slip in one line. **Measure.** Not made. Done when: it is.
EOF
  )"
  expect_pass "$f"
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** (Claude, 2026-12-21) — A slip in one line. **Measure.** Not made. Due by due 2026-12-28.
EOF
  )"
  expect_pass "$f"
  grep -qF '1 entries, 1 judged' "$WORK/out" || {
    show_err
    die "the one-line entry was not counted as judged"
  }
}

test_a_bold_label_in_the_middle_follows_the_word_end_and_done_rules() {
  local f
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** — A slip. **Measure.** Not madeup. **Measure.** Persistedly.
- **[DONE] PBI-9.2** — A slip. **Measure.** Not made.
- **[NEXT] PBI-9.3** — A slip. **Measure.** NOT MADE.
EOF
  )"
  expect_fail 'PBI-9.3 (line 3)' "$f"
  err_lacks 'PBI-9.1'
  err_lacks 'PBI-9.2'
}

test_a_word_after_the_measure_text_is_not_a_match() {
  local f
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** — A slip.

  **Measure.** Not madeup. A word that only starts like it.

- **[NEXT] PBI-9.2** — A slip.

  **Measure.** Persistedly named.
EOF
  )"
  expect_pass "$f"
}

# ---------- the real PBI-1.99 ----------

test_pbi_1_99_before_its_due_date_is_refused() {
  local f
  f="$(pbi_199_before | backlog)"
  expect_fail 'PBI-1.99 (line 1)' "$f"
  err_lacks 'PBI-1.56'
}

test_pbi_1_99_with_its_due_date_passes() {
  local f
  f="$(pbi_199_main | backlog)"
  expect_pass "$f"
  grep -qF '2 entries, 1 judged' "$WORK/out" || {
    show_err
    die "PBI-1.99 was not counted as judged"
  }
}

# ---------- dates ----------

# due_case <due text> <expect>: an entry whose only due text is the argument.
due_case() {
  local f
  f="$(
    backlog <<EOF
- **[NEXT] PBI-9.1** (Claude, 2026-12-21; $1) — A slip.

  **Measure.** Not made.
EOF
  )"
  if [ "$2" = ok ]; then
    expect_pass "$f"
  else
    expect_fail 'PBI-9.1 (line 1)' "$f"
  fi
}

test_an_invalid_month_or_day_does_not_count() {
  due_case 'due 2026-13-40' bad
  due_case 'due 2026-02-30' bad
  due_case 'due 2026-00-10' bad
  due_case 'due 2026-12-00' bad
  due_case 'due 2026-12-32' bad
  due_case 'due 2026-04-31' bad
  due_case 'due 2026-11-31' bad
}

test_the_last_day_of_each_month_counts() {
  due_case 'due 2026-01-31' ok
  due_case 'due 2026-03-31' ok
  due_case 'due 2026-04-30' ok
  due_case 'due 2026-06-30' ok
  due_case 'due 2026-09-30' ok
  due_case 'due 2026-12-31' ok
  due_case 'due 2026-12-01' ok
}

test_february_follows_the_leap_year_rule() {
  due_case 'due 2025-02-28' ok
  due_case 'due 2025-02-29' bad
  due_case 'due 2028-02-29' ok
  due_case 'due 2028-02-30' bad
  due_case 'due 2100-02-29' bad
  due_case 'due 2000-02-29' ok
}

test_a_date_not_in_the_form_does_not_count() {
  due_case 'due 2026-1-5' bad
  due_case 'due 26-12-28' bad
  due_case 'due: 2026-12-28' bad
  due_case 'due 2026/12/28' bad
  due_case 'due 20261228' bad
  due_case 'DUE 2026-12-28' bad
  due_case 'due soon' bad
}

test_a_longer_date_or_word_around_the_due_text_does_not_count() {
  due_case 'due 2026-12-288' bad
  due_case 'overdue 2026-12-28' bad
  due_case 'redue 2026-12-28' bad
  due_case 'due 2026-12-28' ok
  due_case 'due 2026-12-28.' ok
}

test_a_valid_date_after_an_invalid_one_counts() {
  due_case 'due 2026-13-40, then due 2026-12-28' ok
  # The valid date is the only date after the first candidate, and nothing
  # else of the entry line (its own date 2026-12-21 has no "due") can serve.
  due_case 'due 2026-02-30 and later due 2026-12-28' ok
  due_case 'due 2026-02-30 and later due 2026-02-31' bad
}

test_a_date_without_due_does_not_count() {
  due_case 'on 2026-12-28' bad
}

# ---------- which text belongs to an entry ----------

test_a_due_date_in_another_entry_does_not_count() {
  local f
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** (Claude, 2026-12-21) — A slip.

  **Measure.** Not made.

- **[NEXT] PBI-9.2** (Claude, 2026-12-21; due 2026-12-28) — Another.

  Measure not read here.
EOF
  )"
  expect_fail 'PBI-9.1 (line 1)' "$f"
  err_lacks 'PBI-9.2'
}

test_a_due_date_in_the_earlier_entry_does_not_count_for_the_next() {
  local f
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** (Claude, 2026-12-21; due 2026-12-28) — Another.

- **[NEXT] PBI-9.2** (Claude, 2026-12-21) — A slip.

  **Measure.** Not made.
EOF
  )"
  expect_fail 'PBI-9.2 (line 3)' "$f"
  err_lacks 'PBI-9.1'
}

test_a_heading_ends_the_entry() {
  # The due date after the heading is not the entry's, and a measure line
  # after the heading is not the entry's either.
  local f
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** (Claude, 2026-12-21) — A slip.

  **Measure.** Not made.

## Another section

Review by due 2026-12-28.
EOF
  )"
  expect_fail 'PBI-9.1 (line 1)' "$f"
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** (Claude, 2026-12-21) — Not a slip.

## Another section

**Measure.** Not made.
EOF
  )"
  expect_pass "$f"
}

test_text_before_the_first_entry_is_not_judged() {
  local f
  f="$(
    backlog <<'EOF'
# Backlog

**Measure.** Not made.

- **[NEXT] PBI-9.1** (Claude, 2026-12-21) — Not a slip.
EOF
  )"
  expect_pass "$f"
}

test_every_offending_entry_is_reported_in_order() {
  local f
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** — A slip.
  **Measure.** Not made.
- **[NEXT] PBI-9.2** (due 2026-12-28) — Fine.
  **Measure.** Not made.
- **[LATER] PBI-9.3** — A slip.
  **Measure.** Persisted.
EOF
  )"
  expect_fail 'PBI-9.1 (line 1)' "$f"
  grep -qF 'PBI-9.3 (line 5)' "$WORK/err" || die "the third entry is not reported"
  err_lacks 'PBI-9.2'
  [ "$(grep -c 'PBI-9' "$WORK/err")" -eq 2 ] || {
    show_err
    die "want one line for each offending entry"
  }
  [ "$(grep -n 'PBI-9.1' "$WORK/err" | cut -d: -f1)" -lt "$(grep -n 'PBI-9.3' "$WORK/err" | cut -d: -f1)" ] ||
    die "the offending entries are not in the order of the file"
  grep -qF 'problems: 2' "$WORK/err" || die "the summary does not count the offending entries"
}

test_an_entry_id_with_dots_and_letters_is_named_whole() {
  local f
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-1.104a** — A slip.
  **Measure.** Not made.
EOF
  )"
  expect_fail 'PBI-1.104a (line 1)' "$f"
}

test_a_line_that_is_not_an_entry_start_does_not_end_an_entry() {
  # An unknown marker, a missing ID prefix and a bullet are text of the
  # entry before them, so the due date there counts for it.
  local f
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** — A slip.
  **Measure.** Not made.
- **[WIP] PBI-9.2** (due 2026-12-28) — Not an entry start.
EOF
  )"
  expect_pass "$f"
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** — A slip.
  **Measure.** Not made.
- plain bullet, due 2026-12-28
EOF
  )"
  expect_pass "$f"
}

# ---------- fenced code blocks ----------

test_a_fenced_entry_line_and_measure_are_not_read() {
  local f
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** (Claude, 2026-12-21) — The format.

  ```
  - **[NEXT] PBI-9.2** — An example.
  **Measure.** Not made.
  ```

  ~~~
  **Measure.** Persisted.
  ~~~
EOF
  )"
  expect_pass "$f"
}

test_an_entry_after_a_fence_is_judged() {
  local f
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** (Claude, 2026-12-21) — The format.

  ```
  due 2026-12-28
  ```

- **[NEXT] PBI-9.2** — A slip.
  **Measure.** Not made.
EOF
  )"
  expect_fail 'PBI-9.2 (line 7)' "$f"
}

test_a_fence_is_closed_by_its_own_kind_only() {
  local f
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** (Claude, 2026-12-21) — The format.

  ```
  ~~~
  **Measure.** Not made.
  ```
EOF
  )"
  expect_pass "$f"
}

test_an_unclosed_fence_is_refused() {
  # Nothing after it would be judged, so it is not passed in silence.
  local f
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** (Claude, 2026-12-21) — A slip.

  ```
  an example that is never closed

- **[NEXT] PBI-9.2** — A slip.
  **Measure.** Not made.
EOF
  )"
  expect_fail 'line 3: a code fence is never closed' "$f"
}

# ---------- the shape of the file ----------

test_an_empty_file_passes_with_no_entries() {
  local f
  f="$WORK/empty.$$"
  : >"$f"
  expect_pass "$f"
  grep -qF '0 entries, 0 judged' "$WORK/out" || {
    show_err
    die "the empty file was not reported as 0 entries"
  }
}

test_a_file_without_entries_passes() {
  local f
  f="$(
    backlog <<'EOF'
# Backlog

Some prose. **Measure.** Not made.

## A section
EOF
  )"
  expect_pass "$f"
  grep -qF '0 entries' "$WORK/out" || die "the file was not reported as 0 entries"
}

test_a_last_line_without_a_newline_is_read() {
  local f="$WORK/nonl.$$"
  printf -- '- **[NEXT] PBI-9.1** — A slip.\n  **Measure.** Not made.' >"$f"
  expect_fail 'PBI-9.1 (line 1)' "$f"
  printf -- '- **[NEXT] PBI-9.1** — A slip.\n  **Measure.** Not made. due 2026-12-28' >"$f"
  expect_pass "$f"
}

test_a_file_with_crlf_line_ends_is_read() {
  local f="$WORK/crlf.$$"
  printf -- '- **[NEXT] PBI-9.1** (due 2026-12-28)\r\n  **Measure.** Not made.\r\n' >"$f"
  expect_pass "$f"
  printf -- '- **[NEXT] PBI-9.1**\r\n  **Measure.** Not made.\r\n' >"$f"
  expect_fail 'PBI-9.1 (line 1)' "$f"
  printf -- '- **[NEXT] PBI-9.1**\r\n  **Measure.** Not made.\r\n\r\n## Heading\r\n' >"$f"
  expect_fail 'PBI-9.1 (line 1)' "$f"
}

test_a_success_names_the_file_and_the_counts() {
  local f
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** (due 2026-12-28) — A slip.
  **Measure.** Not made.
- **[NEXT] PBI-9.2** — Not a slip.
- **[DONE] PBI-9.3** — Done.
  **Measure.** Not made.
EOF
  )"
  expect_pass "$f"
  grep -qF "check-backlog-slips: ok: $f (3 entries, 1 judged)" "$WORK/out" || {
    show_err
    die "unexpected success line"
  }
}

# ---------- the default file and the errors ----------

test_default_file_is_docs_backlog_beside_the_script() {
  # A copy of the script in a made-up tree finds docs/BACKLOG.md there.
  local tree="$WORK/tree.$$"
  mkdir -p "$tree/tools" "$tree/docs"
  cp "$CHECK" "$tree/tools/check-backlog-slips.sh"
  printf -- '- **[NEXT] PBI-9.1** — A slip.\n  **Measure.** Not made.\n' >"$tree/docs/BACKLOG.md"
  RC=0
  (cd "$WORK" && bash "$tree/tools/check-backlog-slips.sh") >"$WORK/out" 2>"$WORK/err" || RC=$?
  [ "$RC" -eq 1 ] || {
    show_err
    die "exit $RC, want 1 for the default file with a slip"
  }
  grep -qF 'PBI-9.1 (line 1)' "$WORK/err" || die "stderr does not name the entry of the default file"
  printf -- '- **[NEXT] PBI-9.1** (due 2026-12-28) — A slip.\n  **Measure.** Not made.\n' >"$tree/docs/BACKLOG.md"
  RC=0
  (cd "$WORK" && bash "$tree/tools/check-backlog-slips.sh") >"$WORK/out" 2>"$WORK/err" || RC=$?
  [ "$RC" -eq 0 ] || {
    show_err
    die "exit $RC, want 0 for the default file with a due date"
  }
  grep -qF "$(cd "$tree" && pwd)/docs/BACKLOG.md" "$WORK/out" || die "the success line does not name the default file"
}

test_a_missing_default_file_exits_2() {
  local tree="$WORK/tree2.$$"
  mkdir -p "$tree/tools"
  cp "$CHECK" "$tree/tools/check-backlog-slips.sh"
  RC=0
  bash "$tree/tools/check-backlog-slips.sh" >"$WORK/out" 2>"$WORK/err" || RC=$?
  [ "$RC" -eq 2 ] || {
    show_err
    die "exit $RC, want 2 when docs/BACKLOG.md is missing"
  }
  grep -qF 'cannot read' "$WORK/err" || die "stderr does not say the file cannot be read"
}

test_a_missing_file_exits_2() {
  expect_usage_error 'cannot read' "$WORK/nope.md"
  [ ! -s "$WORK/out" ] || die "a file that cannot be read printed on stdout"
}

test_a_directory_exits_2() {
  expect_usage_error 'cannot read' "$WORK"
}

test_an_empty_name_exits_2() {
  # An empty name is a file that cannot be read, not the default file: the
  # made-up tree has a good docs/BACKLOG.md, which would pass.
  local tree="$WORK/tree3.$$"
  mkdir -p "$tree/tools" "$tree/docs"
  cp "$CHECK" "$tree/tools/check-backlog-slips.sh"
  printf -- '- **[NEXT] PBI-9.1** — Fine.\n' >"$tree/docs/BACKLOG.md"
  RC=0
  bash "$tree/tools/check-backlog-slips.sh" "" >"$WORK/out" 2>"$WORK/err" || RC=$?
  [ "$RC" -eq 2 ] || {
    show_err
    die "exit $RC, want 2 for an empty file name"
  }
  grep -qF 'cannot read' "$WORK/err" || die "stderr does not say the file cannot be read"
}

# fake_awk <body>: a folder whose awk is the given shell text, first on PATH.
fake_awk() {
  local d
  d="$(mktemp -d "$WORK/fakebin.XXXXXX")"
  printf '#!/bin/sh\n%s\n' "$1" >"$d/awk"
  chmod +x "$d/awk"
  echo "$d"
}

test_an_awk_that_fails_is_not_a_pass() {
  local f d
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** (due 2026-12-28) — Fine.
EOF
  )"
  d="$(fake_awk 'exit 2')"
  RC=0
  PATH="$d:$PATH" bash "$CHECK" "$f" >"$WORK/out" 2>"$WORK/err" || RC=$?
  [ "$RC" -eq 2 ] || {
    show_err
    die "exit $RC, want 2 when awk fails"
  }
  grep -qF 'cannot read' "$WORK/err" || die "stderr does not say the read failed"
  ! grep -qF 'ok:' "$WORK/out" || die "a failed read was reported ok"
}

test_an_awk_that_writes_no_counts_is_not_a_pass() {
  # awk ends with status 0 but its counts are missing: the read was not made.
  local f d
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** — A slip.
  **Measure.** Not made.
EOF
  )"
  d="$(fake_awk 'exit 0')"
  RC=0
  PATH="$d:$PATH" bash "$CHECK" "$f" >"$WORK/out" 2>"$WORK/err" || RC=$?
  [ "$RC" -eq 2 ] || {
    show_err
    die "exit $RC, want 2 when awk gives no counts"
  }
  ! grep -qF 'ok:' "$WORK/out" || die "a read with no counts was reported ok"
}

test_a_dangling_link_exits_2() {
  ln -s "$WORK/nowhere.md" "$WORK/dangling.md"
  expect_usage_error 'cannot read' "$WORK/dangling.md"
}

test_an_unreadable_file_exits_2() {
  local f
  f="$(
    backlog <<'EOF'
- **[NEXT] PBI-9.1** (due 2026-12-28) — Fine.
EOF
  )"
  chmod 000 "$f"
  if [ -r "$f" ]; then
    # root reads it anyway; nothing to test as this user.
    echo "skipped: this user reads a file with mode 000"
    return 0
  fi
  expect_usage_error 'cannot read' "$f"
  ! grep -qF 'ok:' "$WORK/out" || die "an unreadable file was reported ok"
}

test_two_files_exit_2() {
  local f
  f="$(backlog </dev/null)"
  expect_usage_error 'usage:' "$f" "$f"
}

test_an_option_exits_2() {
  expect_usage_error 'usage:' --help
  expect_usage_error 'usage:' -x
}

# ---------- wiring ----------

# The exact step line, so a commented-out or reworded step does not pass.
test_ci_build_runs_the_check() {
  grep -qxF '        run: bash tools/check-backlog-slips.sh' "$REPO/.github/workflows/ci.yml" ||
    die "ci.yml does not run the check as a step"
}

test_scripts_test_runs_these_tests_under_coverage() {
  grep -qxE '        run: bash bootstrap/coverage[.]sh run "[$]RUNNER_TEMP/coverage-results" check-backlog-slips tools/test-check-backlog-slips[.]sh' \
    "$REPO/.github/workflows/bootstrapper.yml" ||
    die "bootstrapper.yml does not run these tests under coverage as a step"
}

test_the_coverage_gate_names_the_result() {
  grep -qE '^        run: bash bootstrap/coverage[.]sh gate 80 coverage-results( [a-z0-9-]+)* check-backlog-slips( |$)' \
    "$REPO/.github/workflows/bootstrapper.yml" ||
    die "the coverage gate of bootstrapper.yml does not name check-backlog-slips"
}

# That the template's own ci.yml never ships is pinned in bootstrap/test.sh.
test_check_is_template_only() {
  local m="$REPO/bootstrap/manifest.txt"
  [ -f "$m" ] || die "no $m"
  ! grep -qE '^tools' "$m" || die "tools/ listed in the manifest"
}

# ---------- run ----------

TESTS=$(declare -F | awk '{print $3}' | grep '^test_')
for t in $TESTS; do
  run_test "$t"
done

echo
echo "$PASSED passed, $FAILED failed"
if [ "$FAILED" -ne 0 ]; then
  printf '  %s\n' "${FAILED_NAMES[@]}"
  exit 1
fi
