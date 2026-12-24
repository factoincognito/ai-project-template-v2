#!/usr/bin/env bash
# Pins the wiring of .github/workflows/lock.yml, the workflow that sets the commit status `lock`
# (PBI-1.93 (b)): its triggers, its permissions, what it checks out, where text of a user goes and
# how its runs are queued. The workflow runs for events of a public repository on text of other
# people (titles, comments), so a change of any of these is a change of what a stranger can do.
# The script it runs, .github/lock/pr/merge-pr.sh --check, is a copy that the product office generates
# (RULES.md L § 14 (8)); its tests are there. That it runs here is tested in tools/test-lock-run.sh.
# Each pin has a self-test: a copy of the workflow with the pin broken must be found.
# Usage: bash tools/test-lock-workflow.sh
# Template-only: tools/ is not in bootstrap/manifest.txt. Runs in the `build` job of ci.yml.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WF_DIR="$REPO/.github/workflows"
LOCK="$WF_DIR/lock.yml"
FAILED=0
pass=0

# the workflows whose runs make the checks of a head (build, bootstrapper-test, description) and
# the packs; the lock is set again when one of them completes
EXPECTED_WORKFLOWS="Bootstrapper
CI
PR description
Packs"

# on_block <file>: the lines of the top-level `on:` block, comments out.
on_block() {
  awk '
    /^on:/ { inon = 1; next }
    inon && /^[^ #]/ { exit }
    inon && !/^[[:space:]]*#/ { print }
  ' "$1"
}

# event_block <on-block> <event>: the lines under `  <event>:` up to the next event.
event_block() {
  awk -v ev="$2" '
    $0 ~ "^  " ev ":" { ine = 1; next }
    ine && /^  [^ ]/ { exit }
    ine { print }
  ' <<<"$1"
}

# code <file>: the file without comment lines
code() {
  grep -vE '^[[:space:]]*#' "$1"
}

# has_code <grep arguments>: grep in the source of the workflow under test ($src), without a pipe
has_code() {
  grep "$@" <<<"$src"
}

# list_of <line>: the items of a flow list `key: [a, "b c"]`, one per line, quotes out
list_of() {
  sed -E 's/^[^[]*\[//; s/\][[:space:]]*$//' <<<"$1" | tr ',' '\n' | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//; s/^"(.*)"$/\1/' | sort
}

# problems <file>: one line for each pin of the wiring that does not hold in <file>
problems() {
  local f="$1" on events blk line names wf_names n src refs bad without_head
  [ -f "$f" ] || {
    echo "no such workflow: $f"
    return 0
  }
  src="$(code "$f")"
  on="$(on_block "$f")"
  [ -n "$on" ] || {
    echo "no on: block found"
    return 0
  }

  # triggers: exactly these three events, with exactly these types
  events="$(grep -E '^  [A-Za-z_]+:' <<<"$on" | sed -E 's/^  ([A-Za-z_]+):.*/\1/' | sort | paste -sd, - || true)"
  [ "$events" = "issue_comment,pull_request,workflow_run" ] || echo "the events are not exactly pull_request, issue_comment and workflow_run (found: $events)"
  if grep -qE '^[[:space:]]*(pull_request_target|workflow_dispatch|schedule|push)[[:space:]]*:' "$f"; then
    echo "the workflow has a pull_request_target, workflow_dispatch, schedule or push trigger"
  fi
  blk="$(event_block "$on" pull_request)"
  line="$(grep -E '^[[:space:]]+types:' <<<"$blk" | head -n 1 || true)"
  [ "$(list_of "$line" | paste -sd, -)" = "edited,opened,ready_for_review,reopened,synchronize" ] || echo "pull_request types are not opened, edited, synchronize, reopened, ready_for_review ($line)"
  blk="$(event_block "$on" issue_comment)"
  line="$(grep -E '^[[:space:]]+types:' <<<"$blk" | head -n 1 || true)"
  [ "$(list_of "$line" | paste -sd, -)" = "created,deleted,edited" ] || echo "issue_comment types are not created, edited, deleted ($line)"
  blk="$(event_block "$on" workflow_run)"
  line="$(grep -E '^[[:space:]]+types:' <<<"$blk" | head -n 1 || true)"
  [ "$(list_of "$line" | paste -sd, -)" = "completed" ] || echo "workflow_run types are not completed ($line)"
  line="$(grep -E '^[[:space:]]+workflows:' <<<"$blk" | head -n 1 || true)"
  names="$(list_of "$line")"
  [ "$names" = "$(sort <<<"$EXPECTED_WORKFLOWS")" ] || echo "workflow_run does not list exactly the workflows $(paste -sd, - <<<"$EXPECTED_WORKFLOWS") (found: $(paste -sd, - <<<"$names"))"
  # every listed name is the name of a workflow of this repository: a rename must not leave the lock unset
  wf_names="$(for w in "$WF_DIR"/*.yml; do sed -n -E 's/^name:[[:space:]]*"?([^"]*[^"[:space:]])"?[[:space:]]*$/\1/p' "$w" | head -n 1; done)"
  while IFS= read -r n; do
    [ -z "$n" ] || grep -qxF -- "$n" <<<"$wf_names" || echo "workflow_run lists '$n', which is the name of no workflow in .github/workflows"
  done <<<"$names"

  # a comment only on a PR (an issue is not one)
  grep -qE "^[[:space:]]+if:.*github\.event\.issue\.pull_request" "$f" || echo "no job condition that limits issue_comment to pull requests (github.event.issue.pull_request)"

  # permissions: statuses: write and read access, no other write
  grep -qE '^permissions:' "$f" || echo "no top-level permissions block"
  [ "$(has_code -cE '^[[:space:]]+statuses:[[:space:]]*write[[:space:]]*$')" = 1 ] || echo "statuses: write is not given exactly once"
  refs="$(has_code -E '^[[:space:]]*[A-Za-z-]+:[[:space:]]*write[[:space:]]*$' || true)"
  if [ -n "$refs" ] && grep -vqE '^[[:space:]]*statuses:' <<<"$refs"; then
    echo "a permission other than statuses is write"
  fi
  if has_code -qE 'write-all|read-all|permissions:[[:space:]]*\{'; then
    echo "a permissions shorthand (write-all, read-all or a flow map) is used"
  fi
  has_code -qE '^[[:space:]]+contents:[[:space:]]*read[[:space:]]*$' || echo "contents: read is not given"
  [ "$(has_code -cE '^[[:space:]]*permissions:')" = 1 ] || echo "permissions is not set exactly once, at the top (a job block could widen it)"

  # the checkout: the default branch, never a ref of the PR, no stored credentials
  [ "$(has_code -cE '^[[:space:]]*-?[[:space:]]*uses:[[:space:]]*actions/checkout@')" -ge 1 ] || echo "no checkout step"
  refs="$(grep -E '^[[:space:]]+ref:' <<<"$src" || true)"
  if [ -n "$refs" ] && grep -vqF 'github.event.repository.default_branch' <<<"$refs"; then
    echo "a ref: is not github.event.repository.default_branch"
  fi
  [ "$(has_code -cE '^[[:space:]]+ref:[[:space:]]*\$\{\{[[:space:]]*github\.event\.repository\.default_branch[[:space:]]*\}\}[[:space:]]*$')" = "$(has_code -cE '^[[:space:]]*-?[[:space:]]*uses:[[:space:]]*actions/checkout@')" ] || echo "a checkout has no ref: of the default branch"
  [ "$(has_code -cE '^[[:space:]]+persist-credentials:[[:space:]]*false[[:space:]]*$')" = "$(has_code -cE '^[[:space:]]*-?[[:space:]]*uses:[[:space:]]*actions/checkout@')" ] || echo "a checkout does not set persist-credentials: false"

  # no text of a user, and nothing of the PR's own head, in an expression anywhere
  # (the head's SHA is 40 hex digits, not text a user writes; it is allowed only where the next pin says)
  without_head="$(sed -E 's/github\.event\.pull_request\.head\.sha//g' <<<"$src")"
  if grep -qE '\$\{\{[^}]*(pull_request\.(title|body|head)|comment\.body|issue\.(title|body)|head_branch|head_ref|head_commit|\.head\.|github\.ref|actor|\.user\.)' <<<"$without_head"; then
    echo "an expression reads the title, body, branch, head, ref, author or comment text of a PR"
  fi
  refs="$(has_code -E 'github\.event\.pull_request\.head\.sha' || true)"
  if [ -n "$refs" ] && grep -vqE '^[[:space:]]*(EVENT_HEAD_SHA|group):' <<<"$refs"; then
    echo "the head SHA of the pull request is read in an expression other than EVENT_HEAD_SHA and the concurrency group"
  fi
  # an expression only in env, never in a run: block
  bad="$(awk '
    /^[[:space:]]*(- )?run:/ { match($0, /^[[:space:]]*/); ri = RLENGTH; inrun = 1; if ($0 ~ /\$\{\{/) print; next }
    inrun { match($0, /^[[:space:]]*/); if (RLENGTH <= ri && $0 !~ /^[[:space:]]*$/) { inrun = 0 } else if ($0 ~ /\$\{\{/) print }
  ' "$f")"
  if [ -n "$bad" ]; then
    echo "a run: block holds a \${{ }} expression (it goes through env)"
  fi

  # the job: one job, lock-run (its check run is left out by merge-pr.sh; the status is `lock`), the script of main, the status context
  [ "$(awk '/^jobs:/ { j = 1; next } j && /^  [A-Za-z0-9_-]+:/ { print }' "$f" | tr -d ' :\n')" = "lock-run" ] || echo "the only job is not named lock-run"
  has_code -qE 'bash \.github/lock/pr/merge-pr\.sh --check ' || echo "the job does not run .github/lock/pr/merge-pr.sh --check"
  has_code -qE '^[[:space:]]+PR_TOOLS_COMMIT:[[:space:]]*[A-Za-z0-9]' || echo "PR_TOOLS_COMMIT is not set, so the copy would look for the product office's main"
  has_code -qE '(-f|-F)[[:space:]]+context=lock([[:space:]]|$)' || echo "the job does not post the status context lock"
  has_code -qE 'repos/\$REPO/statuses/' || echo "the job does not post to the statuses endpoint"
  if has_code -qE 'pr-description-check|checkout.*head|git (checkout|fetch|merge)'; then
    echo "the job fetches or runs something of the PR"
  fi

  # the head is set to pending before the check runs, so a run that stops half way leaves the head
  # pending and never an earlier success (PBI-1.94 (i)); the run block itself is tested in tools/test-lock-run.sh
  has_code -qE 'post_status "\$sha" pending' || echo "the job does not post the status pending before it runs the check"
  # the default branch has --check since PBI-1.93; the guard that the pull request adding it needed is gone (PBI-1.94 (ii))
  if has_code -qF 'has no --check yet'; then
    echo "the job still has a guard for a default branch whose merge script has no --check"
  fi

  # the head is known before any read where the event has it (PBI-1.94 (i)): a `pull_request` and a
  # `workflow_run` event give it, so the first status can be posted without reading the pull request
  has_code -qE '^[[:space:]]+EVENT_HEAD_SHA:.*github\.event\.pull_request\.head\.sha' || echo "EVENT_HEAD_SHA does not take the head of a pull_request event"
  has_code -qE '^[[:space:]]+EVENT_HEAD_SHA:.*github\.event\.workflow_run\.head_sha' || echo "EVENT_HEAD_SHA does not take the head of a workflow_run event"
  # queue: one run for a head at a time (the status is the commit's), none cancelled (a cancelled run
  # would leave a pending status); an issue_comment event has no head, so its group is the pull request
  has_code -qE '^[[:space:]]+group:.*github\.event\.pull_request\.head\.sha' || echo "the concurrency group has no head SHA of a pull_request event"
  has_code -qE '^[[:space:]]+group:.*github\.event\.workflow_run\.head_sha' || echo "the concurrency group has no head SHA of a workflow_run event (a fork's included)"
  has_code -qE '^[[:space:]]+group:.*github\.event\.issue\.number' || echo "the concurrency group has no pull request number for an issue_comment event"
  has_code -qE '^[[:space:]]+cancel-in-progress:[[:space:]]*false[[:space:]]*$' || echo "cancel-in-progress is not false"

  # the header comment says what stops a merge: `lock` is a required check of main (RULES.md L § 7 (2))
  grep -qF 'It is a required check of main' "$f" || echo "the header comment does not say that lock is a required check of main"
  if grep -qF 'not a required check' "$f"; then
    echo "the header comment says that lock is not a required check"
  fi
  # the residual of the issue_comment events is accepted (RULES.md L § 14 (6)), not waiting for a decision
  grep -qF 'that residual is accepted' "$f" || echo "the header comment does not say that the residual of the issue_comment events is accepted"
  if grep -qF 'to be settled before' "$f"; then
    echo "the header comment says that the residual is to be settled before lock is required"
  fi
  return 0
}

# mutate <name> <sed expression>: a copy of the workflow with one pin broken must be found
mutate() {
  local name="$1" expr="$2" copy found
  copy="$(mktemp)"
  sed -E "$expr" "$LOCK" >"$copy"
  if cmp -s "$LOCK" "$copy"; then
    echo "FAIL self-test '$name': the mutation changed nothing, so it proves nothing" >&2
    FAILED=1
  else
    found="$(problems "$copy")"
    if [ -n "$found" ]; then
      pass=$((pass + 1))
      [ -z "${VERBOSE:-}" ] || printf 'self-test %s found:\n%s\n' "$name" "$found" >&2
    else
      echo "FAIL self-test '$name': the broken copy was not found" >&2
      FAILED=1
    fi
  fi
  rm -f "$copy"
}

# ---------- the real workflow ----------

found="$(problems "$LOCK")"
if [ -n "$found" ]; then
  echo "FAIL .github/workflows/lock.yml:" >&2
  printf '%s\n' "${found//$'\n'/$'\n'     }" | sed '1s/^/     /' >&2
  FAILED=1
else
  pass=$((pass + 1))
  echo "ok   lock.yml: triggers, permissions, checkout of the default branch, env-only expressions, one job, queue"
fi

# ---------- self-tests: each pin, broken ----------

if [ -f "$LOCK" ]; then
  mutate "pull_request_target added" 's/^  issue_comment:/  pull_request_target:\n    types: [opened]\n  issue_comment:/'
  mutate "workflow_dispatch added" 's/^  issue_comment:/  workflow_dispatch:\n  issue_comment:/'
  mutate "pull_request type dropped" 's/(types: \[opened, edited, synchronize, reopened), ready_for_review\]/\1]/'
  mutate "issue_comment type dropped" 's/(types: \[created, edited), deleted\]/\1]/'
  mutate "a workflow of the list dropped" 's/^(    workflows:.*), "?Packs"?(.*)$/\1\2/'
  mutate "a workflow of the list renamed" 's/^(    workflows:.*)Bootstrapper/\1Bootstrapper-x/'
  mutate "the pull-request condition dropped" 's/ \|\| github\.event\.issue\.pull_request//'
  mutate "contents write" 's/^  contents: read/  contents: write/'
  mutate "a second write permission" 's/^  statuses: write/  statuses: write\n  pull-requests: write/'
  mutate "write-all" 's/^permissions:/permissions: write-all/'
  mutate "statuses read" 's/^  statuses: write/  statuses: read/'
  mutate "checkout of the head of the PR" 's/^(          ref: ).*/\1${{ github.event.pull_request.head.sha }}/'
  mutate "checkout with no ref" '/^          ref: /d'
  mutate "credentials kept" '/persist-credentials: false/d'
  mutate "the PR title in an expression" 's/^(          RUN_URL: ).*/\1${{ github.event.pull_request.title }}/'
  mutate "a comment body in a run block" 's/^(          set -euo pipefail)/\1\n          echo "${{ github.event.comment.body }}"/'
  mutate "the job renamed" 's/^  lock-run:/  lock:/'
  mutate "the script not run" 's/merge-pr\.sh --check/merge-pr.sh --dry-run/'
  mutate "another script run" 's#\.github/lock/pr/merge-pr#.github/scripts/merge-pr#'
  mutate "the copy not told that it is one" '/PR_TOOLS_COMMIT:/d'
  mutate "the status context renamed" 's/context=lock/context=locked/'
  mutate "the pending status not posted" 's/post_status "\$sha" pending/post_status "$sha" success/'
  mutate "the guard for a default branch without --check back" 's/^(          set -euo pipefail)/\1\n          echo "has no --check yet"/'
  mutate "the group not per head" 's/^(  group: ).*/\1lock/'
  mutate "the group without the head of a pull_request event" '/^  group:/s/github\.event\.pull_request\.head\.sha \|\| //'
  mutate "the group without the head of a workflow_run event" '/^  group:/s/ \|\| github\.event\.workflow_run\.head_sha//'
  mutate "the group without the number of an issue_comment event" "/^  group:/s/ \\|\\| format\\('pr-\\{0\\}', github\\.event\\.issue\\.number\\)//"
  mutate "the head of a pull_request event not taken" '/EVENT_HEAD_SHA:/s/github\.event\.pull_request\.head\.sha \|\| //'
  mutate "the head of a workflow_run event not taken" '/EVENT_HEAD_SHA:/s/ \|\| github\.event\.workflow_run\.head_sha//'
  mutate "the head SHA of the pull request read elsewhere" 's/^(          RUN_URL: ).*/\1${{ github.event.pull_request.head.sha }}/'
  mutate "cancel in progress" 's/cancel-in-progress: false/cancel-in-progress: true/'
  mutate "the header says lock is not required" 's/It is a required check of main/It is not a required check yet/'
  mutate "the header does not say lock is required" 's/It is a required check of main/It is a status of main/'
  mutate "the header says the residual is to be settled" 's/that residual is accepted/that residual is to be settled before/'
  mutate "the header does not say the residual is accepted" 's/that residual is accepted/that residual is open/'
  # these two keep the good sentence and add the bad one, so only the negative pin can catch them
  mutate "the header says lock is required and not required" 's/It is a required check of main/It is a required check of main. It is not a required check yet/'
  mutate "the header says the residual is accepted and to be settled" 's/that residual is accepted/that residual is accepted, to be settled before/'
fi

echo
echo "passed: $pass, failed: $FAILED"
if [ "$FAILED" -ne 0 ]; then
  echo "tools/test-lock-workflow.sh: FAILED" >&2
  exit 1
fi
