#!/usr/bin/env bash
# Runs the `run:` block of the step "Set the status lock" of .github/workflows/lock.yml, the text
# that GitHub runs, against a fake `gh` and a fake merge script (PBI-1.94 (i), (iii), (iv)). The
# block sets the commit status `lock`; what it must do when a read fails, when a check cannot be
# judged or when a status cannot be posted is what this test pins: an earlier `success` must not
# stay on a head whose new state is not known, so the block posts `pending` first and ends in an
# error, not green, when it cannot go on.
# Each part of the block has a self-test: a copy of the block with the part broken must be found.
# The real script, the copy in .github/lock/ that the product office generates and tests, is run once,
# to see that it runs in this repository with the env of the step.
# The wiring of the workflow (triggers, permissions, checkout) is pinned by tools/test-lock-workflow.sh.
# Usage: bash tools/test-lock-run.sh
# Template-only: tools/ is not in bootstrap/manifest.txt. Runs in the `build` job of ci.yml.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOCK="$REPO_ROOT/.github/workflows/lock.yml"
FAILED=0
passed=0

H7=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
H8=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb

# extract_block <workflow>: the run: block of the step "Set the status lock", indentation removed
extract_block() {
  awk '
    /^      - name: Set the status lock/ { instep = 1; next }
    instep && /^        run: \|/ { inrun = 1; next }
    inrun {
      if ($0 ~ /^          / || $0 ~ /^$/) {
        sub(/^          /, "")
        print
      } else {
        exit
      }
    }
  ' "$1"
}

# ---------- the fake world of one case ----------

# new_case: a fresh folder $W with a fake gh, a fake merge script and no fixtures
new_case() {
  [ -z "${W:-}" ] || rm -rf -- "$W"
  W="$(mktemp -d)"
  mkdir -p "$W/get" "$W/bin" "$W/work/.github/lock/pr"
  : >"$W/posts.log"
  cat >"$W/bin/gh" <<'EOF'
#!/usr/bin/env bash
# fake gh: `gh api [-X POST] ENDPOINT [--jq EXPR] [-f k=v ...]`, answers from $FAKE/get
set -u
[ "${1:-}" = api ] || { echo "fake gh: only 'api' is faked: $*" >&2; exit 99; }
shift
method=GET
endpoint=""
jq_expr=""
fields=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    -X) method="$2"; shift 2 ;;
    --jq) jq_expr="$2"; shift 2 ;;
    -f | -F) fields+=("$2"); shift 2 ;;
    *) endpoint="$1"; shift ;;
  esac
done
echo "$method $endpoint" >>"$FAKE/calls.log"
if [ "$method" = POST ]; then
  state=""
  for f in "${fields[@]}"; do
    case "$f" in state=*) state="${f#state=}" ;; esac
  done
  case "$state" in
    pending | success | failure | error) ;;
    *) echo "fake gh: HTTP 422 for POST $endpoint: state '$state'" >&2; exit 1 ;;
  esac
  if [ -e "$FAKE/post-fails-$state" ]; then
    echo "fake gh: HTTP 500 for POST $endpoint" >&2
    exit 1
  fi
  echo "$endpoint ${fields[*]}" >>"$FAKE/posts.log"
  echo '{}'
  exit 0
fi
file="$FAKE/get/${endpoint//\//__}"
if [ ! -f "$file" ] || [ "$(cat "$file")" = FAIL ]; then
  echo "fake gh: HTTP 502 for GET $endpoint" >&2
  exit 1
fi
if [ -n "$jq_expr" ]; then jq -r "$jq_expr" "$file"; else cat "$file"; fi
EOF
  cat >"$W/work/.github/lock/pr/merge-pr.sh" <<'EOF'
#!/usr/bin/env bash
# fake merge script: `merge-pr.sh --check PR --repo REPO`; line 1 of $FAKE/check-PR is the exit code, the rest is stdout
case "${1:-}" in
    --check) ;;
    *) echo "fake merge script: only --check is faked: $*" >&2; exit 2 ;;
esac
cat >/dev/null # a --check that reads its input must not eat the list of the loop that calls it
echo "$*" >>"$FAKE/check-calls.log"
f="$FAKE/check-$2"
[ -f "$f" ] || { echo "fake merge script: no answer for PR $2" >&2; exit 2; }
tail -n +2 "$f"
exit "$(head -n 1 "$f")"
EOF
  chmod +x "$W/bin/gh"
}

# entry <n> <state> <head>: one element of the answer to commits/<sha>/pulls
entry() {
  printf '{"number":%s,"state":"%s","head":{"sha":"%s"}}' "$1" "$2" "$3"
}

# pr_json <n> <state> <head>: the answer to pulls/<n>
pr_json() {
  entry "$1" "$2" "$3" >"$W/get/repos__o__r__pulls__$1"
}

# lookup <sha> <json array>: the answer to commits/<sha>/pulls
lookup() {
  printf '%s\n' "$2" >"$W/get/repos__o__r__commits__$1__pulls"
}

# check_says <pr> <exit code> <line>: what the merge script's --check answers for the PR
check_says() {
  printf '%s\n%s\n' "$2" "$3" >"$W/check-$1"
}

# run_block <PR_NUMBER> <EVENT_HEAD_SHA>: the block, as the step runs it (bash -e), in the fake world
run_block() {
  RC=0
  OUT="$(cd "$W/work" && env PATH="$W/bin:$PATH" FAKE="$W" GH_TOKEN=x REPO=o/r PR_NUMBER="$1" EVENT_HEAD_SHA="$2" RUN_URL=https://example.test/run bash -e "$BLOCK" 2>&1)" || RC=$?
}

# states: the states that were posted, in order; targets: the commits they were posted on
states() { sed -n -E 's/^[^ ]+ state=([a-z]+) .*/\1/p' "$W/posts.log" | paste -sd, -; }
targets() { sed -n -E 's#^repos/o/r/statuses/([0-9a-f]+) .*#\1#p' "$W/posts.log" | sort -u | paste -sd, -; }
last_description() { sed -n -E 's/.* description=(.*) target_url=.*/\1/p' "$W/posts.log" | tail -n 1; }
calls() { if [ -f "$W/calls.log" ]; then cat "$W/calls.log"; fi; }
checks() { if [ -f "$W/check-calls.log" ]; then sed -E 's/^--check ([0-9]+) .*/\1/' "$W/check-calls.log" | paste -sd, -; fi; }

# expect <case> <what> <actual> <wanted>: a failure line when they differ
expect() {
  if [ "$3" = "$4" ]; then
    passed=$((passed + 1))
  else
    echo "FAIL $1: $2: wanted '$4', got '$3'${OUT:+ (block output: ${OUT//$'\n'/ | })}"
  fi
}
rc_zero() { if [ "$RC" = 0 ]; then echo zero; else echo "non-zero ($RC)"; fi; }

# ---------- the cases; each prints one line for each thing that does not hold ----------

suite() {
  local BLOCK="$1" W RC OUT

  # A: a pull request event, all well: pending first, then the verdict, both on the head
  new_case
  pr_json 7 open $H7
  lookup $H7 "[$(entry 7 open $H7)]"
  check_says 7 0 "success $H7 no rule of the merge is broken"
  run_block 7 ""
  expect A "exit" "$(rc_zero)" zero
  expect A "states posted" "$(states)" pending,success
  expect A "commit posted on" "$(targets)" $H7
  expect A "description" "$(last_description)" "no rule of the merge is broken"
  expect A "pull requests checked" "$(checks)" 7

  # B: the comment event of a pull request the lookup of the head does not list yet (a new pull request)
  new_case
  pr_json 7 open $H7
  lookup $H7 "[]"
  check_says 7 0 "success $H7 no rule of the merge is broken"
  run_block 7 ""
  expect B "exit" "$(rc_zero)" zero
  expect B "states posted" "$(states)" pending,success

  # C: no pull request and no head in the event: nothing to set, green
  new_case
  run_block "" ""
  expect C "exit" "$(rc_zero)" zero
  expect C "states posted" "$(states)" ""

  # D: the pull request is closed: nothing to set, green
  new_case
  pr_json 7 closed $H7
  run_block 7 ""
  expect D "exit" "$(rc_zero)" zero
  expect D "states posted" "$(states)" ""
  expect D "pull requests checked" "$(checks)" ""

  # E: the pull request cannot be read: an error, and nothing posted that could say success
  new_case
  run_block 7 ""
  expect E "exit" "$(rc_zero)" "non-zero (1)"
  expect E "states posted" "$(states)" ""

  # F: the lookup of the pull requests of a head fails (workflow_run): an error, and the head is
  # left pending, as an earlier success may no longer hold
  new_case
  printf 'FAIL\n' >"$W/get/repos__o__r__commits__${H7}__pulls"
  run_block "" $H7
  expect F "exit" "$(rc_zero)" "non-zero (1)"
  expect F "states posted" "$(states)" pending
  expect F "pull requests checked" "$(checks)" ""

  # G: the head of a run that no open pull request has (a push to main, a fork's pull request that is closed): green
  new_case
  lookup $H7 "[$(entry 3 closed $H7)]"
  run_block "" $H7
  expect G "exit" "$(rc_zero)" zero
  expect G "states posted" "$(states)" ""

  # H: the pull request cannot be read by --check (it prints `failure -`): an error, the head stays pending
  new_case
  pr_json 7 open $H7
  lookup $H7 "[$(entry 7 open $H7)]"
  check_says 7 1 "failure - cannot read PR #7"
  run_block 7 ""
  expect H "exit" "$(rc_zero)" "non-zero (1)"
  expect H "states posted" "$(states)" pending

  # I: --check ends with a usage error (exit 2): an error, the head stays pending
  new_case
  pr_json 7 open $H7
  lookup $H7 "[$(entry 7 open $H7)]"
  check_says 7 2 "usage: merge-pr.sh"
  run_block 7 ""
  expect I "exit" "$(rc_zero)" "non-zero (1)"
  expect I "states posted" "$(states)" pending

  # J: --check says success with the exit code of a failure: not a pair it gives, an error
  new_case
  pr_json 7 open $H7
  lookup $H7 "[$(entry 7 open $H7)]"
  check_says 7 1 "success $H7 no rule of the merge is broken"
  run_block 7 ""
  expect J "exit" "$(rc_zero)" "non-zero (1)"
  expect J "states posted" "$(states)" pending

  # K: the final status cannot be posted: an error, the head stays pending (never an earlier success)
  new_case
  pr_json 7 open $H7
  lookup $H7 "[$(entry 7 open $H7)]"
  check_says 7 0 "success $H7 no rule of the merge is broken"
  : >"$W/post-fails-success"
  run_block 7 ""
  expect K "exit" "$(rc_zero)" "non-zero (1)"
  expect K "states posted" "$(states)" pending

  # L: the pending status cannot be posted: an error, and the check is not run
  new_case
  pr_json 7 open $H7
  lookup $H7 "[$(entry 7 open $H7)]"
  check_says 7 0 "success $H7 no rule of the merge is broken"
  : >"$W/post-fails-pending"
  run_block 7 ""
  expect L "exit" "$(rc_zero)" "non-zero (1)"
  expect L "states posted" "$(states)" ""
  expect L "pull requests checked" "$(checks)" ""

  # M: a rule is broken: failure, with the description of the script
  new_case
  pr_json 7 open $H7
  lookup $H7 "[$(entry 7 open $H7)]"
  check_says 7 1 "failure $H7 1 reason: the latest Crog review: comment is not an APPROVE"
  run_block 7 ""
  expect M "exit" "$(rc_zero)" zero
  expect M "states posted" "$(states)" pending,failure
  expect M "description" "$(last_description)" "1 reason: the latest Crog review: comment is not an APPROVE"

  # N: a check run of the head is not completed: pending
  new_case
  pr_json 7 open $H7
  lookup $H7 "[$(entry 7 open $H7)]"
  check_says 7 3 "pending $H7 check runs not completed: build"
  run_block 7 ""
  expect N "exit" "$(rc_zero)" zero
  expect N "states posted" "$(states)" pending,pending

  # O: the head moved while the check ran: no verdict is posted on a commit that is not the head
  new_case
  pr_json 7 open $H7
  lookup $H7 "[$(entry 7 open $H7)]"
  check_says 7 0 "success $H8 no rule of the merge is broken"
  run_block 7 ""
  expect O "exit" "$(rc_zero)" zero
  expect O "states posted" "$(states)" pending

  # P: a workflow_run for a head that two open pull requests share (a pull request whose head is a
  # descendant, and a closed one, are not): both are judged, the worst state is the head's status
  new_case
  lookup $H7 "[$(entry 7 open $H7),$(entry 8 open $H7),$(entry 9 open $H8),$(entry 10 closed $H7)]"
  check_says 7 0 "success $H7 no rule of the merge is broken"
  check_says 8 1 "failure $H7 1 reason: no Crog review: comment"
  run_block "" $H7
  expect P "exit" "$(rc_zero)" zero
  expect P "states posted" "$(states)" pending,failure
  expect P "commit posted on" "$(targets)" $H7
  expect P "pull requests checked" "$(checks)" 7,8
  expect P "description" "$(last_description)" "#8: 1 reason: no Crog review: comment"

  # Q: the same head, both pull requests fine: success
  new_case
  lookup $H7 "[$(entry 7 open $H7),$(entry 8 open $H7)]"
  check_says 7 0 "success $H7 no rule of the merge is broken"
  check_says 8 0 "success $H7 no rule of the merge is broken"
  run_block "" $H7
  expect Q "exit" "$(rc_zero)" zero
  expect Q "states posted" "$(states)" pending,success
  expect Q "pull requests checked" "$(checks)" 7,8

  # R: the same head, one fine and one pending: pending
  new_case
  lookup $H7 "[$(entry 7 open $H7),$(entry 8 open $H7)]"
  check_says 7 0 "success $H7 no rule of the merge is broken"
  check_says 8 3 "pending $H7 check runs not completed: build"
  run_block "" $H7
  expect R "exit" "$(rc_zero)" zero
  expect R "states posted" "$(states)" pending,pending

  # S: a head with a failure and a pending pull request: the failure is the worst state
  new_case
  lookup $H7 "[$(entry 7 open $H7),$(entry 8 open $H7)]"
  check_says 7 3 "pending $H7 check runs not completed: build"
  check_says 8 1 "failure $H7 1 reason: no Crog review: comment"
  run_block "" $H7
  expect S "exit" "$(rc_zero)" zero
  expect S "states posted" "$(states)" pending,failure
  expect S "description" "$(last_description)" "#8: 1 reason: no Crog review: comment"

  # T: two pull requests with the same state: the first one (the lower number) names the description
  new_case
  lookup $H7 "[$(entry 8 open $H7),$(entry 7 open $H7)]"
  check_says 7 1 "failure $H7 1 reason: the first"
  check_says 8 1 "failure $H7 1 reason: the second"
  run_block "" $H7
  expect T "exit" "$(rc_zero)" zero
  expect T "description" "$(last_description)" "#7: 1 reason: the first"

  # U: the description of a shared head is cut to the 140 characters of a status
  new_case
  lookup $H7 "[$(entry 7 open $H7),$(entry 8 open $H7)]"
  check_says 7 1 "failure $H7 $(printf 'x%.0s' $(seq 1 200))"
  check_says 8 0 "success $H7 no rule of the merge is broken"
  run_block "" $H7
  expect U "exit" "$(rc_zero)" zero
  d="$(last_description)"
  expect U "length of the description" "${#d}" 140
  expect U "start of the description" "${d:0:4}" "#7: "

  # V: a head that is not a commit SHA: an error, and no call with it
  new_case
  run_block "" 'x"] | .y #'
  expect V "exit" "$(rc_zero)" "non-zero (1)"
  expect V "states posted" "$(states)" ""
  expect V "calls of gh" "$(calls)" ""

  # W: a pull_request event has its head in the payload: pending is posted without a read of the pull
  # request when the lookup lists it
  new_case
  lookup $H7 "[$(entry 7 open $H7)]"
  check_says 7 0 "success $H7 no rule of the merge is broken"
  run_block 7 $H7
  expect W "exit" "$(rc_zero)" zero
  expect W "states posted" "$(states)" pending,success
  expect W "pull requests checked" "$(checks)" 7
  expect W "reads of the pull request" "$(calls | grep -c 'pulls/7$' || true)" 0

  # W2: the same event for a pull request that the lookup does not list yet (a new one): it is read,
  # found open with this head, and judged
  new_case
  pr_json 7 open $H7
  lookup $H7 "[]"
  check_says 7 0 "success $H7 no rule of the merge is broken"
  run_block 7 $H7
  expect W2 "exit" "$(rc_zero)" zero
  expect W2 "states posted" "$(states)" pending,success
  expect W2 "pull requests checked" "$(checks)" 7

  # W3: the pull request of the event has been closed since (the lookup does not list it): it is not
  # judged, and the open pull request that shares the head is
  new_case
  pr_json 7 closed $H7
  lookup $H7 "[$(entry 8 open $H7)]"
  check_says 7 1 "failure $H7 PR #7 is not open"
  check_says 8 0 "success $H7 no rule of the merge is broken"
  run_block 7 $H7
  expect W3 "exit" "$(rc_zero)" zero
  expect W3 "states posted" "$(states)" pending,success
  expect W3 "pull requests checked" "$(checks)" 8

  # W5: the closed pull request of the event has a number that is a prefix of a listed one (7 and 17):
  # it is still read, and not judged
  new_case
  pr_json 7 closed $H7
  lookup $H7 "[$(entry 17 open $H7)]"
  check_says 7 1 "failure $H7 PR #7 is not open"
  check_says 17 0 "success $H7 no rule of the merge is broken"
  run_block 7 $H7
  expect W5 "exit" "$(rc_zero)" zero
  expect W5 "states posted" "$(states)" pending,success
  expect W5 "pull requests checked" "$(checks)" 17

  # W4: the pull request of the event, not listed by the lookup, cannot be read: pending, then an error
  new_case
  lookup $H7 "[]"
  run_block 7 $H7
  expect W4 "exit" "$(rc_zero)" "non-zero (1)"
  expect W4 "states posted" "$(states)" pending
  expect W4 "pull requests checked" "$(checks)" ""

  # X: a pull_request event: pending first, then the verdict of the script, a failure included
  new_case
  lookup $H7 "[$(entry 7 open $H7)]"
  check_says 7 1 "failure $H7 1 reason: no Crog review: comment"
  run_block 7 $H7
  expect X "exit" "$(rc_zero)" zero
  expect X "states posted" "$(states)" pending,failure

  # Y: a head that two pull requests share, one of which moved on: the other is still judged
  new_case
  lookup $H7 "[$(entry 7 open $H7),$(entry 8 open $H7)]"
  check_says 7 0 "success $H8 no rule of the merge is broken"
  check_says 8 1 "failure $H7 1 reason: no Crog review: comment"
  run_block "" $H7
  expect Y "exit" "$(rc_zero)" zero
  expect Y "states posted" "$(states)" pending,failure
  expect Y "pull requests checked" "$(checks)" 7,8
  expect Y "description" "$(last_description)" "1 reason: no Crog review: comment"

  rm -rf -- "$W"
}

# mutate <name> <sed expression>: a copy of the block with one part broken must make the suite fail
mutate() {
  local name="$1" expr="$2" copy found
  copy="$(mktemp)"
  sed -E "$expr" "$REAL" >"$copy"
  if cmp -s "$REAL" "$copy"; then
    echo "FAIL self-test '$name': the mutation changed nothing, so it proves nothing" >&2
    FAILED=1
  else
    found="$(suite "$copy")"
    if [ -n "$found" ]; then
      passed=$((passed + 1))
      [ -z "${VERBOSE:-}" ] || printf 'self-test %s found:\n%s\n' "$name" "$found" >&2
    else
      echo "FAIL self-test '$name': the broken block was not found" >&2
      FAILED=1
    fi
  fi
  rm -f "$copy"
}

# ---------- the real block ----------

REAL="$(mktemp)"
extract_block "$LOCK" >"$REAL"
if [ ! -s "$REAL" ]; then
  echo "FAIL: no run: block found in the step 'Set the status lock' of .github/workflows/lock.yml" >&2
  rm -f "$REAL"
  exit 1
fi

found="$(suite "$REAL")"
if [ -n "$found" ]; then
  echo "FAIL the run: block of .github/workflows/lock.yml:" >&2
  printf '%s\n' "$found" | sed 's/^/     /' >&2
  FAILED=1
else
  echo "ok   lock.yml run block: reads, pending first, verdicts, a shared head, errors"
fi

# ---------- the real script ----------

# The copy, with PR_TOOLS_COMMIT as the step sets it, finds its own files and the settings of this
# repository: it goes as far as the first read, which fails here, and says so in the line of --check.
# Without settings it would end with a usage error, and without PR_TOOLS_COMMIT it would print no line.
new_case
commit="$(sed -n -E 's/^          PR_TOOLS_COMMIT: (.*)$/\1/p' "$LOCK")"
RC=0
OUT="$(cd "$REPO_ROOT" && env PATH="$W/bin:$PATH" FAKE="$W" PR_TOOLS_COMMIT="$commit" \
  bash .github/lock/pr/merge-pr.sh --check 7 --repo factoincognito/ai-project-template-v2 2>"$W/err" </dev/null)" || RC=$?
if [ "$RC" = 1 ] && [[ "$OUT" == "failure - "*"cannot read PR #7 of factoincognito/ai-project-template-v2"* ]]; then
  passed=$((passed + 1))
  echo "ok   the copy in .github/lock/ runs here with the env of the step"
else
  echo "FAIL the copy in .github/lock/ does not run here with the env of the step (exit $RC, '$OUT'): $(head -n 3 "$W/err")" >&2
  FAILED=1
fi
rm -rf -- "$W"

# ---------- self-tests: each part of the block, broken ----------

mutate "pending not posted first" '/post_status "\$sha" pending/d'
mutate "pending not posted when the lookup fails" '/pending "cannot read the pull requests of this commit"/d'
mutate "a failed lookup not an error" 's/^( *)fail "cannot read the pull requests of commit \$sha"/\1true/'
mutate "a failed read of the pull request ignored" 's/\|\| fail "cannot read pull request #\$PR_NUMBER"/|| true/'
mutate "a failed post ignored" 's/\|\| fail "cannot set the status lock to \$2 on \$1"/|| true/'
mutate "an unreadable pull request accepted" 's/fail "pull request #\$pr: --check named no head commit \(\$out_sha\)"/true/'
mutate "a state the script does not give accepted" 's/^( *)\*\) fail "pull request #\$pr: exit \$rc/\1*) true "pull request #$pr: exit $rc/'
mutate "the verdict always success" 's/post_status "\$sha" "\$worst" "\$worst_desc"/post_status "$sha" success "$worst_desc"/'
mutate "a pull request of another head judged" 's/ and \.head\.sha == \\"\$sha\\"//'
mutate "the head that moved posted anyway" 's/^( *)\[ "\$out_sha" = "\$sha" \] \|\| \{/\1true || {/'
mutate "a moved pull request ends the run" 's/^( *)continue$/\1exit 0/'
mutate "the head not checked to be a SHA" '/fail "not a commit SHA/d'
mutate "the ranks of failure and pending swapped" 's/failure\) rank=2 ;;/failure) rank=1 ;;/; s/pending\) rank=1 ;;/pending) rank=2 ;;/'
mutate "a tie goes to the last pull request" 's/-gt "\$worst_rank"/-ge "$worst_rank"/'
mutate "the description not cut" '/worst_desc="\$\{worst_desc:0:140\}"/d'
mutate "the check reads the list of the loop" 's/ <\/dev\/null//'
mutate "the pull request number kept only without a head" 's/^( *)extra="\$PR_NUMBER"$/\1extra=""; [ -n "$EVENT_HEAD_SHA" ] || extra="$PR_NUMBER"/'
mutate "the pull request of the event not read" 's/^( *)if \[ -n "\$extra" \] && \[ -n "\$EVENT_HEAD_SHA" \].*; then$/\1if false; then/'
mutate "the pull request of the event not required open" 's/^( *)\[ "\$open_head" = "\$sha" \] \|\| extra=""$/\1true/'
mutate "an unreadable pull request of the event not an error" 's/^( *)fail "cannot read pull request #\$extra"$/\1true/'
mutate "pending not posted when the pull request of the event cannot be read" '/pending "cannot read pull request #\$extra"/d'
mutate "a listed number that contains the number of the event counts as listed" 's/grep -qx "\$extra"/grep -q "$extra"/'
mutate "no pull request left" '/^( *)if \[ "\$count" -eq 0 \]; then$/,/^( *)fi$/d'

rm -f "$REAL"
echo
echo "passed: $passed, failed: $FAILED"
if [ "$FAILED" -ne 0 ]; then
  echo "tools/test-lock-run.sh: FAILED" >&2
  exit 1
fi
