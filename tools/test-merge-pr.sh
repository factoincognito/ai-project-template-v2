#!/usr/bin/env bash
# Tests of the merge helper (.github/scripts/merge-pr.sh), with no network.
# Usage: test-merge-pr.sh [path-to-helper-script]
#
# `gh` is a fake: a shell script put first on PATH. It answers the `gh api` calls from files in a
# case directory, records every call in calls.log, and for the merge call (PUT .../merge) records its
# arguments in put.args and copies the file named by `-F commit_message=@FILE` to put.message, because
# the helper's own copy is gone when it exits. The fake refuses anything but `gh api`, and refuses the
# flags --jq, --paginate and the like, so a helper that used `gh pr`, GraphQL or gh's own paging
# fails here. A case has a PUT recorded exactly when put.args exists.
set -uo pipefail

HELPER_ARG="${1:-$(dirname "$0")/../.github/scripts/merge-pr.sh}"
HELPER="$(cd "$(dirname "$HELPER_ARG")" 2>/dev/null && pwd)/$(basename "$HELPER_ARG")"

pass=0
failed=0
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

command -v jq >/dev/null 2>&1 || {
  echo "jq is needed to run these tests"
  exit 2
}

# A helper that does not exist is a red run, not an abort: every case then fails on its own.
if [ ! -f "$HELPER" ]; then
  echo "note: helper script not found: $HELPER (every case will fail)"
fi

DEFAULT_SID='11111111-2222-4333-8444-555555555555'
LINK='https://claude.ai/code/session_01TESTTESTTESTTEST'
HEAD_SHA='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
MERGE_SHA='bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'
HEAD_DATE='2026-12-07T12:00:00Z'
TEST_MERGE_SHA='cccccccccccccccccccccccccccccccccccccccc'
BASE_SHA='dddddddddddddddddddddddddddddddddddddddd'
GOOD_TITLE='feat(calc): add the thing'
CO_DEFAULT='Claude Sonnet 5.5 <noreply@anthropic.com>'
BODY_TEXT='Add the thing, with $HOME and `ticks` and "quotes" and a backslash \ in it.

A second paragraph.'

# ---------- the fake gh ----------

mkdir -p "$tmp/fakebin"
cat >"$tmp/fakebin/gh" <<'FAKE'
#!/usr/bin/env bash
d="${FAKE_DIR:?}"
printf '%s\n' "$*" >> "$d/calls.log"
[ "${1:-}" = api ] || { echo "fake gh: only 'gh api' is allowed, got: $*" >&2; exit 99; }
shift
method=GET
endpoint=""
fields=()
while [ $# -gt 0 ]; do
  case "$1" in
    -X | --method) method="$2"; shift 2 ;;
    -f | -F | --raw-field | --field) fields+=("$2"); shift 2 ;;
    -*) echo "fake gh: flag not allowed: $1" >&2; exit 98 ;;
    *)
      [ -z "$endpoint" ] || { echo "fake gh: two endpoints: $endpoint $1" >&2; exit 98; }
      endpoint="$1"; shift ;;
  esac
done
path="${endpoint%%\?*}"
query=""
[ "$path" = "$endpoint" ] || query="${endpoint#*\?}"
page=1
case "&$query&" in
  *"&page="*) page="${query##*page=}"; page="${page%%&*}" ;;
esac
case "$path" in
  repos/*/*/pulls)
    if [ -f "$d/closed-fails" ]; then echo '{"message":"Server Error"}'; exit 1; fi
    if [ -f "$d/closed-$page.json" ]; then cat "$d/closed-$page.json"; else echo '[]'; fi ;;
  repos/*/*/contents/CHANGELOG.md)
    if [ -f "$d/changelog-fails" ]; then echo '{"message":"Not Found"}'; exit 1; fi
    cat "$d/changelog-contents.json" ;;
  repos/*/*/contents/STATUS.md)
    # status-error: the read fails for another reason than a missing file (HTTP 500)
    if [ -f "$d/status-error" ]; then echo '{"message":"Server Error","status":"500"}'; echo "gh: Server Error (HTTP 500)" >&2; exit 1; fi
    # status-fails: the file is not at the head (HTTP 404); gh prints the body, then its own line
    if [ -f "$d/status-fails" ]; then echo '{"message":"Not Found","status":"404"}'; echo "gh: Not Found (HTTP 404)" >&2; exit 1; fi
    cat "$d/status-contents.json" ;;
  repos/*/*/pulls/*/commits)
    if [ -f "$d/commits-fails" ] || [ -f "$d/commits-fails-$page" ]; then echo '{"message":"Server Error"}'; exit 1; fi
    if [ -f "$d/commits-$page.json" ]; then cat "$d/commits-$page.json"; else echo '[]'; fi ;;
  repos/*/*/pulls/*/files)
    if [ -f "$d/files-fails" ] || [ -f "$d/files-fails-$page" ]; then echo '{"message":"Server Error"}'; exit 1; fi
    if [ -f "$d/files-$page.json" ]; then cat "$d/files-$page.json"; else echo '[]'; fi ;;
  repos/*/*/issues/*/timeline)
    if [ -f "$d/timeline-fails" ]; then echo '{"message":"Server Error"}'; exit 1; fi
    if [ -f "$d/timeline-$page.json" ]; then cat "$d/timeline-$page.json"; else echo '[]'; fi ;;
  repos/*/*/issues/*/comments)
    if [ -f "$d/comments-fails" ]; then echo '{"message":"Server Error"}'; exit 1; fi
    if [ -f "$d/comments-$page.json" ]; then cat "$d/comments-$page.json"; else echo '[]'; fi ;;
  repos/*/*/pulls/*/merge)
    [ "$method" = PUT ] || { echo "fake gh: merge needs PUT, got $method" >&2; exit 96; }
    if [ -f "$d/merge-refused" ]; then
      echo '{"message":"Head branch was modified. Review and try the merge again.","status":"409"}'
      exit 1
    fi
    printf '%s\n' "$method" "$endpoint" ${fields[@]+"${fields[@]}"} > "$d/put.args"
    for f in ${fields[@]+"${fields[@]}"}; do
      case "$f" in commit_message=@*) cp "${f#commit_message=@}" "$d/put.message" ;; esac
    done
    printf '{"sha":"%s","merged":true,"message":"Pull Request successfully merged"}\n' "$FAKE_MERGE_SHA" ;;
  repos/*/*/pulls/*)
    if [ -f "$d/pr-fails" ]; then echo '{"message":"Not Found"}'; exit 1; fi
    cat "$d/pr.json" ;;
  repos/*/*/commits/*/check-runs)
    if [ -f "$d/checks-fails" ]; then echo '{"message":"Server Error"}'; exit 1; fi
    if [ -f "$d/checks-$page.json" ]; then cat "$d/checks-$page.json"; else echo '{"total_count":0,"check_runs":[]}'; fi ;;
  repos/*/*/git/commits/*)
    if [ -f "$d/gitcommit-message" ]; then
      msg=$(cat "$d/gitcommit-message")
    else
      title=$(sed -n 's/^commit_title=//p' "$d/put.args")
      msg="$title"$'\n\n'"$(cat "$d/put.message")"
    fi
    jq -n --arg m "$msg" --arg s "$FAKE_MERGE_SHA" '{sha:$s,message:$m}' ;;
  repos/*/*/commits/*)
    sha="${path##*/}"
    if [ -f "$d/commit-fails" ]; then echo '{"message":"Server Error"}'; exit 1; fi
    if [ -f "$d/commit-$sha.json" ]; then cat "$d/commit-$sha.json"; else echo '{"files":[]}'; fi ;;
  *) echo "fake gh: no answer for $endpoint" >&2; exit 97 ;;
esac
FAKE
chmod +x "$tmp/fakebin/gh"

# ---------- fixtures ----------

has() {
  case "$1" in
    *"$2"*) return 0 ;;
  esac
  return 1
}

# commit_obj <sha> <message>: one entry of the commits list, an ordinary commit with one parent
commit_obj() {
  jq -cn --arg sha "$1" --arg msg "$2" --arg date "${HEAD_DATE}" --arg p "$BASE_SHA" '{sha:$sha,parents:[{sha:$p}],commit:{message:$msg,committer:{date:$date}}}'
}

# merge_commit_obj <sha> <message>: one entry of the commits list, a merge commit with two parents
merge_commit_obj() {
  jq -cn --arg sha "$1" --arg msg "$2" --arg date "${HEAD_DATE}" --arg p1 "$BASE_SHA" --arg p2 "$HEAD_SHA" '{sha:$sha,parents:[{sha:$p1},{sha:$p2}],commit:{message:$msg,committer:{date:$date}}}'
}

# conflict_msg <path>...: the message of a merge of main that stopped on conflicts in the paths and
# was finished with `git commit --no-edit`, as tools/merge-main.sh makes it: git leaves the
# "# Conflicts:" block, one line "#", a tab and the path for each file, after the trailers
conflict_msg() {
  printf 'Merge origin/main into ci/the-thing\n\nClaude-Session: %s\nSession-ID: %s\n\n# Conflicts:\n' "$LINK" "$DEFAULT_SID"
  for f in "$@"; do printf '#\t%s\n' "$f"; done
}

good_commit_msg() {
  printf 'feat(calc): a step\n\nA step of the work.\n\nClaude-Session: %s\nSession-ID: %s\nCo-Authored-By: %s\n' "$LINK" "$DEFAULT_SID" "$CO_DEFAULT"
}

# set_pr <dir> <state> <draft> <title> <body>
set_pr() {
  jq -n --arg state "$2" --argjson draft "$3" --arg title "$4" --arg body "$5" --arg head "$HEAD_SHA" --arg tm "$TEST_MERGE_SHA" \
    '{number:7,state:$state,draft:$draft,merged:false,title:$title,body:$body,commits:2,merge_commit_sha:$tm,head:{sha:$head,ref:"ci/the-thing"},user:{login:"author-a"}}' >"$1/pr.json"
}

# set_test_merge <dir> <parent sha>...: the commit that GitHub's test merge of the PR made (the
# merge result); by default its parents are the tip of the base and the head of the PR
set_test_merge() {
  local d="$1" arr='[]'
  shift
  for p in "$@"; do arr=$(jq -c --arg p "$p" '. + [{sha:$p}]' <<<"$arr"); done
  jq -n --arg s "$TEST_MERGE_SHA" --argjson p "$arr" '{sha:$s,parents:$p,files:[]}' >"$d/commit-$TEST_MERGE_SHA.json"
}

# set_changelog <dir> <PR number>...: the CHANGELOG.md of the merge result, one line for each number
set_changelog() {
  local d="$1" text='# Changelog' n
  shift
  for n in "$@"; do text="$text"$'\n'"- Backlog: the PR $n changed a thing (#$n)"; done
  jq -n --arg c "$(printf '%s\n' "$text" | base64 | tr -d '\n')" '{encoding:"base64",content:$c}' >"$d/changelog-contents.json"
}

# set_closed <dir> <entry>...: the closed PRs of the repository (page 1), newest first as given;
# an entry is a number for a PR merged at 09:00 on 2026-12-07 (before the head commit of the case),
# "N@<time>" for one merged at that time, and a number and a minus ("3-") for one closed unmerged
set_closed() {
  local d="$1" arr='[]' e n t
  shift
  for e in "$@"; do
    if [[ "$e" == *- ]]; then
      arr=$(jq -c --argjson n "${e%-}" '. + [{number:$n,merged_at:null}]' <<<"$arr")
    else
      n="${e%%@*}"
      t="2026-12-07T09:00:00Z"
      [[ "$e" == *@* ]] && t="${e#*@}"
      arr=$(jq -c --argjson n "$n" --arg t "$t" '. + [{number:$n,merged_at:$t}]' <<<"$arr")
    fi
  done
  printf '%s\n' "$arr" >"$d/closed-1.json"
}

# set_timeline <dir> <page> then triples <event> <old title> <new title>: the timeline of the PR
# (that page); an empty old title and new title make an event with no rename
set_timeline() {
  local d="$1" page="$2" arr='[]'
  shift 2
  while [ $# -gt 0 ]; do
    arr=$(jq -c --arg e "$1" --arg f "$2" --arg t "$3" '. + [if $f == "" then {event:$e} else {event:$e,rename:{from:$f,to:$t}} end]' <<<"$arr")
    shift 3
  done
  printf '%s\n' "$arr" >"$d/timeline-$page.json"
}

# set_commit_count <dir> <n>: the number of commits the PR object says it has
set_commit_count() {
  jq --argjson n "$2" '.commits = $n' "$1/pr.json" >"$1/pr.tmp" && mv "$1/pr.tmp" "$1/pr.json"
}

GOOD_BODY="Adds the thing.

Session: $LINK, session ID $DEFAULT_SID."

# set_checks <file> <total> then triples <name> <status> <conclusion ('' for none)>
set_checks() {
  local f="$1" total="$2" arr='[]' named=0
  shift 2
  while [ $# -gt 0 ]; do
    [ "$1" = description ] && named=1
    arr=$(jq -c --arg n "$1" --arg s "$2" --arg c "$3" '. + [{name:$n,status:$s,conclusion:(if $c == "" then null else $c end),completed_at:(if $s == "completed" then "2026-12-07T10:00:00Z" else null end)}]' <<<"$arr")
    shift 3
  done
  # The description check is a required check too: a head with runs has a green one, unless the
  # call names its own (a case about that check) or sets NO_DESCRIPTION_RUN=1.
  if [ "$named" = 0 ] && [ "$arr" != '[]' ] && [ "${NO_DESCRIPTION_RUN:-0}" != 1 ]; then
    arr=$(jq -c '. + [{name:"description",status:"completed",conclusion:"success",completed_at:"2026-12-07T10:00:00Z"}]' <<<"$arr")
  fi
  jq -n --argjson t "$total" --argjson a "$arr" '{total_count:$t,check_runs:$a}' >"$f"
}

# new_case <name>: a directory holding a PR that the helper merges
new_case() {
  local d="$tmp/$1"
  mkdir -p "$d"
  set_pr "$d" open false "$GOOD_TITLE" "$GOOD_BODY"
  printf '[%s,%s]\n' "$(commit_obj c000001111111111111111111111111111111111 "$(good_commit_msg)")" \
    "$(commit_obj c000002222222222222222222222222222222222 "$(good_commit_msg)")" >"$d/commits-1.json"
  set_checks "$d/checks-1.json" 2 build completed success bootstrapper-test completed success
  # PRs 1 to 6 are merged and listed in the changelog of the merge result; PR 7 is this one
  set_test_merge "$d" "$BASE_SHA" "$HEAD_SHA"
  set_changelog "$d" 1 2 3 4 5 6
  set_closed "$d" 6 5 4 3 2 1
  # the PR was opened with a [claim] title and renamed when it was ready
  set_timeline "$d" 1 renamed "[claim] $GOOD_TITLE" "$GOOD_TITLE"
  printf '%s\n' "$BODY_TEXT" >"$d/message.txt"
  echo "$d"
}

SID="$DEFAULT_SID"

# set_files <dir> <path>...: the files the PR changes (page 1)
set_files() {
  local d="$1" arr='[]'
  shift
  for f in "$@"; do arr=$(jq -c --arg f "$f" '. + [{filename:$f}]' <<<"$arr"); done
  printf '%s\n' "$arr" >"$d/files-1.json"
}

# verdict_body <head> <first line> <with link> <with id> <with threat model>
verdict_body() {
  local b="$2"$'\n\n'"Head $1."
  [ "$3" = yes ] && b="$b Session $LINK."
  [ "$4" = yes ] && b="$b Session ID $DEFAULT_SID."
  [ "$5" = yes ] && b="$b Threat model: none new."
  printf '%s\n\nNot verified: the e2e runs.' "$b"
}

# set_comments <dir> then pairs <body> <created_at>: the issue comments of the PR (page 1)
set_comments() {
  local d="$1" arr='[]'
  shift
  while [ $# -gt 0 ]; do
    arr=$(jq -c --arg b "$1" --arg t "$2" '. + [{body:$b,created_at:$t,author_association:"MEMBER"}]' <<<"$arr")
    shift 2
  done
  printf '%s\n' "$arr" >"$d/comments-1.json"
}

# set_comments_by <dir> then triples <body> <created_at> <login>: issue comments with their authors
set_comments_by() {
  local d="$1" arr='[]'
  shift
  while [ $# -gt 0 ]; do
    arr=$(jq -c --arg b "$1" --arg t "$2" --arg u "$3" '. + [{body:$b,created_at:$t,user:{login:$u},author_association:"MEMBER"}]' <<<"$arr")
    shift 3
  done
  printf '%s\n' "$arr" >"$d/comments-1.json"
}

# set_comments_assoc <dir> then triples <body> <created_at> <author_association>: issue comments with
# the association of their author to the repository; "-" leaves the field out, as an API that has none
set_comments_assoc() {
  local d="$1" arr='[]'
  shift
  while [ $# -gt 0 ]; do
    if [ "$3" = "-" ]; then
      arr=$(jq -c --arg b "$1" --arg t "$2" '. + [{body:$b,created_at:$t,user:{login:"someone"}}]' <<<"$arr")
    else
      arr=$(jq -c --arg b "$1" --arg t "$2" --arg a "$3" '. + [{body:$b,created_at:$t,user:{login:"someone"},author_association:$a}]' <<<"$arr")
    fi
    shift 3
  done
  printf '%s\n' "$arr" >"$d/comments-1.json"
}

# set_status <dir> <line>: the STATUS.md of the head, with <line> as its "Last update" line
set_status() {
  local text
  text=$(printf '# Status\n\n%s\n\n## Phase\nx\n' "$2")
  jq -n --arg c "$(printf '%s\n' "$text" | base64 | tr -d '\n')" '{encoding:"base64",content:$c}' >"$1/status-contents.json"
}

# set_status_text <dir> <text>: the STATUS.md of the head is exactly <text> (it may be empty)
set_status_text() {
  jq -n --arg c "$(printf '%s' "$2" | base64 | tr -d '\n')" '{encoding:"base64",content:$c}' >"$1/status-contents.json"
}

# status_with_next <next step text>: a STATUS.md with the four headings whose "Next step" is the text.
# The other sections name entries too (PBI-1.73 in Phase, PBI-1.74 in Current focus, PBI-1.75 to
# PBI-1.78 in Blockers), so that a rule that read the whole file would be seen
status_with_next() {
  printf '# Status\n\nLast update: 2026-12-07\n\n## Phase\nBuild. PBI-1.73 is under way.\n\n## Current focus\nPBI-1.74 first.\n\n## Next step\n%s\n\n## Blockers\nPBI-1.75 to PBI-1.78 wait.\n' "$1"
}

# done_patch <ID>...: the patch of docs/BACKLOG-DONE.md of a PR that adds one DONE entry for each ID
# under a heading that is already there (GitHub's patch has no file header: it starts at the hunk)
done_patch() {
  local i
  printf '@@ -10,3 +10,%d @@ ## Open findings\n ## Findings of the audit\n \n' "$(($# + 3))"
  for i in "$@"; do printf '+- **[DONE] %s** (2026-12-20, #608) — the title of %s\n' "$i" "$i"; done
  printf ' - **[DONE] PBI-1.1** (2026-09-30, PR #65) — an old entry\n'
}

# set_done_files <dir> <patch>: the PR changes docs/BACKLOG-DONE.md, with the patch the API gives
set_done_files() {
  jq -n --arg p "$2" '[{filename:"docs/BACKLOG-DONE.md",status:"modified",patch:$p}]' >"$1/files-1.json"
}

GOOD_VERDICT="$(verdict_body "${HEAD_SHA:0:7}" 'Crog review: APPROVE' yes yes yes)"
AFTER_CI='2026-12-07T10:05:00Z'

# run_helper <dir> <args after the PR number...>: runs the helper for PR 7; sets out, err, rc.
# The case's own default arguments are --session-link, --message-file; pass others after them.
run_helper() {
  local d="$1"
  shift
  out=$(cd "$d" && env -u CLAUDE_CODE_SESSION_ID ${SID:+CLAUDE_CODE_SESSION_ID="$SID"} \
    FAKE_DIR="$d" FAKE_MERGE_SHA="$MERGE_SHA" PATH="$tmp/fakebin:$PATH" \
    bash "$HELPER" 7 --session-link "$LINK" --message-file "$d/message.txt" "$@" 2>"$d/stderr")
  rc=$?
  err=$(cat "$d/stderr")
}

ok() {
  echo "ok   $1"
  pass=$((pass + 1))
}
bad() {
  echo "FAIL $1"
  [ -z "${2:-}" ] || printf '%s\n' "$2" | sed 's/^/     | /' | head -12
  failed=$((failed + 1))
}

error_lines() {
  printf '%s\n' "$err" | grep -c '^error:' || true
}

# expect_refused <name> <dir> <phrase of the error output> [helper args]: exit 1, no PUT, phrase seen
expect_refused() {
  local name="$1" d="$2" phrase="$3"
  shift 3
  run_helper "$d" "$@"
  if [ "$rc" = 1 ] && [ ! -e "$d/put.args" ] && has "$err" "error:" && has "$err" "$phrase"; then
    ok "$name"
  else
    bad "$name (exit $rc, wanted 1; PUT recorded: $([ -e "$d/put.args" ] && echo yes || echo no); error output must contain: $phrase)" "$err"
  fi
}

# expect_merged <name> <dir> [helper args]: exit 0, a PUT recorded
expect_merged() {
  local name="$1" d="$2"
  shift 2
  run_helper "$d" "$@"
  if [ "$rc" = 0 ] && [ -e "$d/put.args" ] && [ "$out" = "$MERGE_SHA" ]; then
    ok "$name"
  else
    bad "$name (exit $rc, wanted 0; stdout must be the merge commit SHA; PUT recorded: $([ -e "$d/put.args" ] && echo yes || echo no))" "$err"
  fi
}

# ---------- a good PR merges ----------

d=$(new_case good)
expect_merged "a good PR merges and prints the merge commit SHA" "$d"

args=$(cat "$d/put.args" 2>/dev/null)
if [ "$(sed -n 1p "$d/put.args" 2>/dev/null)" = PUT ] && has "$args" "repos/factoincognito/ai-project-template-v2/pulls/7/merge"; then
  ok "the merge is a PUT to pulls/7/merge of the default repository"
else
  bad "the merge is a PUT to pulls/7/merge of the default repository" "$args"
fi
if has "$args" $'\nmerge_method=squash\n'; then ok "the merge method is squash"; else bad "the merge method is squash" "$args"; fi
if has "$args" $'\nsha='"$HEAD_SHA"$'\n'; then ok "the merge sends the head SHA it read"; else bad "the merge sends the head SHA it read" "$args"; fi
if has "$args" $'\ncommit_title='"$GOOD_TITLE (#7)"$'\n'; then ok "the squash title is the PR title and ' (#7)'"; else bad "the squash title is the PR title and ' (#7)'" "$args"; fi
if grep -q '^commit_message=@' "$d/put.args" 2>/dev/null; then
  ok "the message is passed as -F commit_message=@FILE, not through a shell string"
else
  bad "the message is passed as -F commit_message=@FILE, not through a shell string" "$args"
fi
want="$BODY_TEXT"$'\n\n'"Session-ID: $DEFAULT_SID"$'\n'"Claude-Session: $LINK"$'\n'"Co-Authored-By: $CO_DEFAULT"
got=$(cat "$d/put.message" 2>/dev/null)
if [ "$got" = "$want" ]; then
  ok "the message is the body, a blank line and the trailers Session-ID, Claude-Session, Co-Authored-By in that order (special characters kept)"
else
  bad "the message is the body, a blank line and the trailers Session-ID, Claude-Session, Co-Authored-By in that order" "got: $got"
fi
calls=$(cat "$d/calls.log")
if has "$calls" "commits/$HEAD_SHA/check-runs"; then ok "the check runs are read for the head SHA"; else bad "the check runs are read for the head SHA" "$calls"; fi
if has "$calls" "git/commits/$MERGE_SHA"; then ok "the merge commit is read back after the merge"; else bad "the merge commit is read back after the merge" "$calls"; fi
if ! has "$calls" graphql && ! grep -q '^pr ' <<<"$calls"; then ok "only gh api is used, no GraphQL"; else bad "only gh api is used, no GraphQL" "$calls"; fi

d=$(new_case options)
expect_merged "--repo and --co-author are taken" "$d" --repo other/thing --co-author 'Some One <some@example.com>'
if has "$(cat "$d/calls.log")" "repos/other/thing/pulls/7" && ! has "$(cat "$d/calls.log")" "factoincognito"; then
  ok "--repo replaces the default repository in every call"
else
  bad "--repo replaces the default repository in every call" "$(cat "$d/calls.log")"
fi
if [ "$(tail -n 1 "$d/put.message")" = "Co-Authored-By: Some One <some@example.com>" ]; then
  ok "--co-author replaces the default co-author"
else
  bad "--co-author replaces the default co-author" "$(cat "$d/put.message")"
fi

d=$(new_case special-title)
set_pr "$d" open false 'fix(calc): handle $HOME, `ticks` and "quotes" \ in a title' "$GOOD_BODY"
expect_merged "a title with shell characters merges" "$d"
if has "$(cat "$d/put.args")" $'\ncommit_title=fix(calc): handle $HOME, `ticks` and "quotes" \\ in a title (#7)\n'; then
  ok "a title with shell characters is passed unchanged"
else
  bad "a title with shell characters is passed unchanged" "$(cat "$d/put.args")"
fi

# ---------- each refusal alone: no PUT ----------

d=$(new_case closed)
set_pr "$d" closed false "$GOOD_TITLE" "$GOOD_BODY"
expect_refused "a PR that is not open is refused" "$d" "is not open"

d=$(new_case draft)
set_pr "$d" open true "$GOOD_TITLE" "$GOOD_BODY"
expect_refused "a draft PR is refused" "$d" "is a draft"

d=$(new_case claim)
set_pr "$d" open false "[claim] $GOOD_TITLE" "$GOOD_BODY"
expect_refused "a title that starts with [claim] is refused" "$d" "starts with [claim]"

d=$(new_case title-type)
set_pr "$d" open false 'wip(calc): add the thing' "$GOOD_BODY"
expect_refused "a title with a type that is not allowed is refused" "$d" "title does not read"

d=$(new_case title-scope)
set_pr "$d" open false 'feat: add the thing' "$GOOD_BODY"
expect_refused "a title without a scope is refused" "$d" "title does not read"

d=$(new_case title-case)
set_pr "$d" open false 'feat(calc): Add the thing' "$GOOD_BODY"
expect_refused "a title whose summary starts in capitals is refused" "$d" "title does not read"

d=$(new_case title-colon)
set_pr "$d" open false 'feat(calc):add the thing' "$GOOD_BODY"
expect_refused "a title without a space after the colon is refused" "$d" "title does not read"

d=$(new_case no-link)
set_pr "$d" open false "$GOOD_TITLE" "Adds the thing. Session ID $DEFAULT_SID."
expect_refused "a description without a session link is refused" "$d" "no session link"

d=$(new_case link-no-id)
set_pr "$d" open false "$GOOD_TITLE" "Adds the thing. https://claude.ai/code/session_ and session ID $DEFAULT_SID."
expect_refused "a description with a link that has no ID is refused" "$d" "no session link"

d=$(new_case no-uuid)
set_pr "$d" open false "$GOOD_TITLE" "Adds the thing. $LINK and no session ID."
expect_refused "a description without a session ID in UUID form is refused" "$d" "no session ID in UUID form"

d=$(new_case null-body)
jq '.body = null' "$d/pr.json" >"$d/pr.tmp" && mv "$d/pr.tmp" "$d/pr.json"
expect_refused "a PR with no description at all is refused" "$d" "no session link"

d=$(new_case commit-no-sid)
printf '[%s,%s]\n' "$(commit_obj c000001111111111111111111111111111111111 "$(good_commit_msg)")" \
  "$(commit_obj d000002222222222222222222222222222222222 $'feat(calc): b\n\nClaude-Session: '"$LINK"$'\nCo-Authored-By: x <x@example.com>\n')" >"$d/commits-1.json"
expect_refused "a commit without a Session-ID trailer is refused, naming its short SHA" "$d" "d000002"
if has "$err" "Session-ID" && ! has "$err" "c000001"; then ok "only the commit that lacks the trailer is named"; else bad "only the commit that lacks the trailer is named" "$err"; fi

d=$(new_case commit-bad-sid)
printf '[%s]\n' "$(commit_obj d000002222222222222222222222222222222222 $'feat(calc): b\n\nClaude-Session: '"$LINK"$'\nSession-ID: not-a-uuid\n')" >"$d/commits-1.json"
set_commit_count "$d" 1
expect_refused "a commit whose Session-ID is not a UUID is refused" "$d" "Session-ID"

d=$(new_case commit-no-link)
printf '[%s,%s]\n' "$(commit_obj c000001111111111111111111111111111111111 "$(good_commit_msg)")" \
  "$(commit_obj e000003333333333333333333333333333333333 $'feat(calc): b\n\nSession-ID: '"$DEFAULT_SID"$'\n')" >"$d/commits-1.json"
expect_refused "a commit without a Claude-Session trailer is refused, naming its short SHA" "$d" "e000003"
if has "$err" "Claude-Session"; then ok "the refusal names the Claude-Session trailer"; else bad "the refusal names the Claude-Session trailer" "$err"; fi

d=$(new_case commit-link-no-id)
printf '[%s]\n' "$(commit_obj e000003333333333333333333333333333333333 $'feat(calc): b\n\nClaude-Session: https://claude.ai/code/session_\nSession-ID: '"$DEFAULT_SID"$'\n')" >"$d/commits-1.json"
set_commit_count "$d" 1
expect_refused "a commit whose Claude-Session link has no ID is refused" "$d" "Claude-Session"

d=$(new_case no-commits)
echo '[]' >"$d/commits-1.json"
set_commit_count "$d" 0
expect_refused "a PR with no commits is refused" "$d" "no commits"

d=$(new_case no-checks)
set_checks "$d/checks-1.json" 0
expect_refused "a head with no check run is refused" "$d" "no check run"

d=$(new_case check-failed)
set_checks "$d/checks-1.json" 2 build completed success bootstrapper-test completed failure
expect_refused "a failed check run is refused" "$d" "bootstrapper-test"

d=$(new_case check-pending)
set_checks "$d/checks-1.json" 2 build in_progress "" bootstrapper-test completed success
expect_refused "a check run that is not completed is refused" "$d" "build"

d=$(new_case check-queued)
set_checks "$d/checks-1.json" 1 build queued ""
expect_refused "a queued check run is refused" "$d" "build"

d=$(new_case check-required-skipped)
set_checks "$d/checks-1.json" 2 build completed success bootstrapper-test completed skipped
expect_refused "a skipped required check run is refused" "$d" "bootstrapper-test"

d=$(new_case check-optional-skipped)
set_checks "$d/checks-1.json" 4 build completed success bootstrapper-test completed success publish completed skipped packs completed skipped
expect_merged "a skipped run that is not required is accepted (the publish and pack jobs skip by design)" "$d"

d=$(new_case check-optional-neutral)
set_checks "$d/checks-1.json" 3 build completed success bootstrapper-test completed success publish completed neutral
expect_refused "a neutral run is refused, whatever its name" "$d" "publish"

d=$(new_case check-optional-failed)
set_checks "$d/checks-1.json" 3 build completed success bootstrapper-test completed success pack-web completed failure
expect_refused "a failed run that is not required is refused" "$d" "pack-web"

d=$(new_case check-optional-cancelled)
set_checks "$d/checks-1.json" 3 build completed success bootstrapper-test completed success pack-web completed cancelled
expect_refused "a cancelled run that is not required is refused" "$d" "pack-web"

d=$(new_case check-optional-pending)
set_checks "$d/checks-1.json" 3 build completed success bootstrapper-test completed success pack-web in_progress ""
expect_refused "a run that is not required and not finished is refused" "$d" "pack-web"

d=$(new_case check-required-missing)
set_checks "$d/checks-1.json" 1 build completed success
expect_refused "a head with no run of bootstrapper-test is refused" "$d" "no run of the required check bootstrapper-test"

d=$(new_case check-required-both-missing)
set_checks "$d/checks-1.json" 1 pack-web completed success
expect_refused "a head with runs but none of the required checks is refused, naming both" "$d" "no run of the required check build"
if has "$err" "no run of the required check bootstrapper-test"; then ok "both missing required checks are named"; else bad "both missing required checks are named" "$err"; fi

d=$(new_case check-description-missing)
NO_DESCRIPTION_RUN=1 set_checks "$d/checks-1.json" 2 build completed success bootstrapper-test completed success
expect_refused "a head with no run of the description check is refused" "$d" "no run of the required check description"

d=$(new_case check-description-skipped)
set_checks "$d/checks-1.json" 3 build completed success bootstrapper-test completed success description completed skipped
expect_refused "a skipped description check is refused, as a skipped build is" "$d" "description"

d=$(new_case check-description-failed)
set_checks "$d/checks-1.json" 3 build completed success bootstrapper-test completed success description completed failure
expect_refused "a failed description check is refused" "$d" "description"

d=$(new_case check-description-green)
set_checks "$d/checks-1.json" 3 build completed success bootstrapper-test completed success description completed success
expect_merged "a green description check is accepted" "$d"

d=$(new_case commit-message-not-string)
printf '[%s,{"sha":"c000002222222222222222222222222222222222","parents":[{"sha":"dddddddddddddddddddddddddddddddddddddddd"}],"commit":{"message":5}}]\n' "$(commit_obj c000001111111111111111111111111111111111 "$(good_commit_msg)")" >"$d/commits-1.json"
expect_refused "a commit whose message is not a string is refused, not counted as having its trailers" "$d" "cannot judge the trailers"

d=$(new_case env-unset)
SID=""
expect_refused "an unset CLAUDE_CODE_SESSION_ID is refused" "$d" "CLAUDE_CODE_SESSION_ID is not set"
SID="$DEFAULT_SID"

d=$(new_case env-bad)
SID="not-a-uuid"
expect_refused "a CLAUDE_CODE_SESSION_ID that is not a UUID is refused" "$d" "CLAUDE_CODE_SESSION_ID is not a UUID"
SID="$DEFAULT_SID"

d=$(new_case message-empty)
: >"$d/message.txt"
expect_refused "an empty message file is refused" "$d" "message file is empty"

d=$(new_case message-blank)
printf '\n  \n\n' >"$d/message.txt"
expect_refused "a message file with only blank lines is refused" "$d" "message file is empty"

d=$(new_case message-missing)
rm -f "$d/message.txt"
expect_refused "a message file that does not exist is refused" "$d" "cannot read the message file"

d=$(new_case message-sid)
printf 'Add it.\n\nSession-ID: %s\n' "$DEFAULT_SID" >"$d/message.txt"
expect_refused "a message file with its own Session-ID line is refused" "$d" "message file has a Session-ID"

d=$(new_case message-link)
printf 'Add it.\n\nClaude-Session: %s\n' "$LINK" >"$d/message.txt"
expect_refused "a message file with its own Claude-Session line is refused" "$d" "message file has a Claude-Session"

d=$(new_case message-co)
printf 'Add it.\n\nCo-Authored-By: x <x@example.com>\n' >"$d/message.txt"
expect_refused "a message file with its own Co-Authored-By line is refused" "$d" "message file has a Co-Authored-By"

d=$(new_case pr-unreadable)
: >"$d/pr-fails"
expect_refused "a PR that cannot be read is refused" "$d" "cannot read PR"

d=$(new_case head-unreadable)
jq '.head.sha = "xyz"' "$d/pr.json" >"$d/pr.tmp" && mv "$d/pr.tmp" "$d/pr.json"
expect_refused "a PR whose head SHA cannot be read is refused" "$d" "cannot read the head commit"
if ! has "$(cat "$d/calls.log")" "check-runs"; then ok "no check runs are asked for when the head SHA is unusable"; else bad "no check runs are asked for when the head SHA is unusable" "$(cat "$d/calls.log")"; fi

d=$(new_case commits-unreadable)
: >"$d/commits-fails"
expect_refused "commits that cannot be read are refused" "$d" "cannot read the commits"

d=$(new_case checks-unreadable)
: >"$d/checks-fails"
expect_refused "check runs that cannot be read are refused" "$d" "cannot read the check runs"

# ---------- the changelog: every merged PR but this one is listed (Process P-4 § 5 (1)) ----------

d=$(new_case changelog-reads)
expect_merged "a PR whose merge result lists every other merged PR merges" "$d"
calls=$(cat "$d/calls.log")
if has "$calls" "contents/CHANGELOG.md?ref=$TEST_MERGE_SHA"; then
  ok "CHANGELOG.md is read at the merge result of the PR, not at the head or the default branch"
else
  bad "CHANGELOG.md is read at the merge result of the PR, not at the head or the default branch" "$calls"
fi
if has "$calls" "pulls?state=closed&sort=updated&direction=desc&per_page=100"; then
  ok "the merged PRs come from the 100 closed PRs updated last"
else
  bad "the merged PRs come from the 100 closed PRs updated last" "$calls"
fi

d=$(new_case changelog-own-line)
set_changelog "$d" 1 2 3 4 5 6 7
expect_merged "a PR that lists itself in the changelog merges (the line of a PR is not refused)" "$d"

d=$(new_case changelog-forms)
cat >"$d/cl.txt" <<'CLEOF'
# Changelog

## [Unreleased]

### Changed
- Backlog: a thing (#1)
- Rules edition `2026-12-07-aaaaaaa` taken (PR #2)
- Two things (PRs #3 and #4)
- Another pair (#5, #6)
CLEOF
jq -n --arg c "$(base64 <"$d/cl.txt" | tr -d '\n')" '{encoding:"base64",content:$c}' >"$d/changelog-contents.json"
expect_merged "a PR is listed by #N in any of the forms the changelog has: (#N), (PR #N), (PRs #N and #M), (#N, #M)" "$d"

d=$(new_case changelog-one-missing)
set_changelog "$d" 1 2 3 4 6
expect_refused "a changelog that lacks one merged PR refuses the merge" "$d" "has no line that names the merged PRs #5"
if has "$err" "Process P-4 § 5 (1)"; then ok "the refusal names the paragraph"; else bad "the refusal names the paragraph" "$err"; fi

d=$(new_case changelog-several-missing)
set_changelog "$d" 1 2 6
expect_refused "a changelog that lacks several merged PRs names them all in one line" "$d" "has no line that names the merged PRs #3, #4, #5"
n=$(error_lines)
if [ "$n" = 1 ]; then ok "the missing PRs are one error line"; else bad "the missing PRs are one error line ($n error lines)" "$err"; fi

d=$(new_case changelog-newer)
set_closed "$d" 9 8 6 5 4 3 2 1
expect_refused "a merged PR with a higher number than this one must be listed too" "$d" "has no line that names the merged PRs #8, #9"

d=$(new_case changelog-unmerged)
set_changelog "$d" 1 2 4 5 6
set_closed "$d" 6 5 4 3- 2 1
expect_merged "a PR that was closed without a merge needs no line" "$d"

d=$(new_case changelog-prefix)
set_changelog "$d" 1 2 3 4 6 15
expect_refused "PR 15 listed does not stand for PR 5" "$d" "has no line that names the merged PRs #5"

d=$(new_case changelog-prefix-tail)
set_changelog "$d" 1 2 3 4 6 50
expect_refused "PR 50 listed does not stand for PR 5 (the closing bracket of the link is part of the match)" "$d" "has no line that names the merged PRs #5"

d=$(new_case changelog-dry-run)
set_changelog "$d" 1 2 3 4 6
expect_refused "a dry run is refused for a missing changelog line too" "$d" "has no line that names the merged PRs #5" --dry-run

d=$(new_case changelog-closed-unreadable)
: >"$d/closed-fails"
expect_refused "closed PRs that cannot be read are refused" "$d" "cannot read the closed PRs"

d=$(new_case changelog-closed-not-array)
printf '{"message":"nope"}\n' >"$d/closed-1.json"
expect_refused "a list of closed PRs that is not a list is refused" "$d" "cannot read the closed PRs"

d=$(new_case changelog-closed-bad-element)
printf '[{"number":5,"merged_at":"2026-12-07T09:00:00Z"},"x"]\n' >"$d/closed-1.json"
expect_refused "a closed list with an element that is not a PR is refused, not read as empty (no fail open)" "$d" "cannot read the closed PRs"

d=$(new_case changelog-closed-bad-merged-at)
printf '[{"number":5,"merged_at":7}]\n' >"$d/closed-1.json"
expect_refused "a closed PR whose merged_at is neither a string nor null is refused" "$d" "cannot read the closed PRs"

d=$(new_case changelog-closed-bad-number)
printf '[{"number":"5","merged_at":"2026-12-07T09:00:00Z"}]\n' >"$d/closed-1.json"
expect_refused "a closed PR whose number is not a number is refused" "$d" "cannot read the closed PRs"

d=$(new_case changelog-closed-no-merged-at)
printf '[{"number":5}]\n' >"$d/closed-1.json"
expect_refused "a closed PR with no merged_at key is refused, not read as unmerged" "$d" "cannot read the closed PRs"

d=$(new_case changelog-closed-fraction-number)
printf '[{"number":5.5,"merged_at":"2026-12-07T09:00:00Z"}]\n' >"$d/closed-1.json"
expect_refused "a closed PR whose number is not a whole number is refused" "$d" "cannot read the closed PRs"

d=$(new_case changelog-closed-negative-number)
printf '[{"number":-5,"merged_at":"2026-12-07T09:00:00Z"}]\n' >"$d/closed-1.json"
expect_refused "a closed PR whose number is not positive is refused" "$d" "cannot read the closed PRs"

d=$(new_case changelog-closed-object)
printf '{}\n' >"$d/closed-1.json"
expect_refused "a closed list that is an empty object, not an array, is refused" "$d" "cannot read the closed PRs"

d=$(new_case changelog-closed-empty)
set_changelog "$d" 1 2 3 4 5 6
printf '[]\n' >"$d/closed-1.json"
expect_merged "an empty list of closed PRs has nothing to check" "$d"

d=$(new_case changelog-unreadable)
: >"$d/changelog-fails"
expect_refused "a changelog that cannot be read is refused" "$d" "cannot read CHANGELOG.md"

d=$(new_case changelog-too-big)
printf '{"type":"file","size":2000000,"encoding":"none","content":""}\n' >"$d/changelog-contents.json"
expect_refused "a changelog the contents API does not return (over 1 MB) is refused" "$d" "cannot read CHANGELOG.md"

d=$(new_case changelog-no-merge-result)
jq '.merge_commit_sha = null' "$d/pr.json" >"$d/pr.tmp" && mv "$d/pr.tmp" "$d/pr.json"
expect_refused "a PR with no merge result (not yet tested by GitHub) is refused" "$d" "cannot read the merge result"

d=$(new_case changelog-merge-result-stale)
set_test_merge "$d" "$BASE_SHA" "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"
expect_refused "a merge result that does not have the head as a parent is refused" "$d" "does not have the head ${HEAD_SHA:0:7} as a parent"

d=$(new_case changelog-merge-result-unreadable)
rm -f "$d/commit-$TEST_MERGE_SHA.json"
expect_refused "a merge result that cannot be read is refused" "$d" "cannot read the merge result"

d=$(new_case changelog-merged-after-head)
set_closed "$d" 9@2026-12-07T12:00:01Z 8@2026-12-07T13:00:00Z 6 5 4 3 2 1
expect_merged "a PR merged after the head commit was made needs no line yet (the next PR lists it)" "$d"

d=$(new_case changelog-merged-at-head)
set_closed "$d" "9@$HEAD_DATE" 6 5 4 3 2 1
expect_merged "a PR merged in the same second as the head commit was made needs no line (strictly before)" "$d"

d=$(new_case changelog-merged-before-head)
set_closed "$d" 9@2026-12-07T11:59:59Z 8@2026-12-07T13:00:00Z 6 5 4 3 2 1
expect_refused "a PR merged before the head commit was made needs its line" "$d" "has no line that names the merged PRs #9"
if ! has "$err" "#8"; then ok "only the PR merged before the head commit is named"; else bad "only the PR merged before the head commit is named" "$err"; fi

d=$(new_case changelog-head-date-earliest)
# three commits with different dates: the middle one in the list is the latest (12:00:00Z, the date of the
# head), the first one listed is the earliest (10:00) and the last one is 11:00; the date that counts is
# the earliest committer date (the first commit of the PR), whatever the order
printf '[%s,%s,%s]\n' \
  "$(jq -cn '{sha:"c000001111111111111111111111111111111111",parents:[{sha:"dddddddddddddddddddddddddddddddddddddddd"}],commit:{message:"x",committer:{date:"2026-12-07T10:00:00Z"}}}')" \
  "$(jq -cn --arg s "$HEAD_SHA" --arg d "$HEAD_DATE" '{sha:$s,parents:[{sha:"dddddddddddddddddddddddddddddddddddddddd"}],commit:{message:"x",committer:{date:$d}}}')" \
  "$(jq -cn '{sha:"c000003333333333333333333333333333333333",parents:[{sha:"dddddddddddddddddddddddddddddddddddddddd"}],commit:{message:"x",committer:{date:"2026-12-07T11:00:00Z"}}}')" >"$d/commits-1.json"
set_closed "$d" 9@2026-12-07T10:30:00Z 8@2026-12-07T09:59:59Z 6 5 4 3 2 1
expect_refused "the changelog is asked for the PRs merged before the earliest commit date of the PR, whatever the order of its commits" "$d" "has no line that names the merged PRs #8"
if ! has "$err" "#9"; then ok "a PR merged after the first commit, before the head, is not named"; else bad "a PR merged after the first commit, before the head, is not named" "$err"; fi

d=$(new_case changelog-merged-during-work)
# the first commit is from 10:00, the head from 12:00; PR 9 merged at 11:00, while the PR was in work
printf '[%s,%s]\n' \
  "$(jq -cn --arg m "$(good_commit_msg)" '{sha:"c000001111111111111111111111111111111111",parents:[{sha:"dddddddddddddddddddddddddddddddddddddddd"}],commit:{message:$m,committer:{date:"2026-12-07T10:00:00Z"}}}')" \
  "$(jq -cn --arg m "$(good_commit_msg)" --arg s "$HEAD_SHA" --arg d "$HEAD_DATE" '{sha:$s,parents:[{sha:"dddddddddddddddddddddddddddddddddddddddd"}],commit:{message:$m,committer:{date:$d}}}')" >"$d/commits-1.json"
set_closed "$d" 9@2026-12-07T11:00:00Z 6 5 4 3 2 1
expect_merged "a PR merged while this PR was in work needs no line here (PBI-1.357: no new head for each merge)" "$d"
set_closed "$d" 9@2026-12-07T09:59:59Z 6 5 4 3 2 1
rm -f "$d/put.args"
expect_refused "a PR merged before the first commit of this PR needs its line" "$d" "has no line that names the merged PRs #9"

d=$(new_case changelog-merged-at-first-commit)
printf '[%s,%s]\n' \
  "$(jq -cn --arg m "$(good_commit_msg)" '{sha:"c000001111111111111111111111111111111111",parents:[{sha:"dddddddddddddddddddddddddddddddddddddddd"}],commit:{message:$m,committer:{date:"2026-12-07T10:00:00Z"}}}')" \
  "$(jq -cn --arg m "$(good_commit_msg)" --arg s "$HEAD_SHA" --arg d "$HEAD_DATE" '{sha:$s,parents:[{sha:"dddddddddddddddddddddddddddddddddddddddd"}],commit:{message:$m,committer:{date:$d}}}')" >"$d/commits-1.json"
set_closed "$d" 9@2026-12-07T10:00:00Z 6 5 4 3 2 1
expect_merged "a PR merged in the same second as the first commit was made needs no line (strictly before)" "$d"

d=$(new_case changelog-head-date-unreadable)
printf '[%s,%s]\n' "$(jq -cn '{sha:"c000001111111111111111111111111111111111",parents:[{sha:"dddddddddddddddddddddddddddddddddddddddd"}],commit:{message:"x"}}')" "$(jq -cn --arg s "$HEAD_SHA" '{sha:$s,parents:[{sha:"dddddddddddddddddddddddddddddddddddddddd"}],commit:{message:"x"}}')" >"$d/commits-1.json"
expect_refused "a commit with no readable date is refused" "$d" "cannot read the date of the first commit"

# ---------- several reasons at once ----------

d=$(new_case several)
set_pr "$d" open true 'Add the thing' "no link here"
printf '[%s]\n' "$(commit_obj d000002222222222222222222222222222222222 'feat(calc): b')" >"$d/commits-1.json"
set_commit_count "$d" 1
set_checks "$d/checks-1.json" 1 build completed failure
SID=""
run_helper "$d"
SID="$DEFAULT_SID"
n=$(error_lines)
if [ "$rc" = 1 ] && [ ! -e "$d/put.args" ] && [ "$n" -ge 8 ] &&
  has "$err" "is a draft" && has "$err" "title does not read" && has "$err" "no session link" &&
  has "$err" "no session ID in UUID form" && has "$err" "d000002" && has "$err" "build" &&
  has "$err" "CLAUDE_CODE_SESSION_ID is not set"; then
  ok "several reasons at once are all reported, one error line each, and nothing is merged"
else
  bad "several reasons at once are all reported, one error line each, and nothing is merged (exit $rc, $n error lines)" "$err"
fi

# ---------- pages ----------

# page_commits <dir> <page> <count> <first index>: a page of good commits
page_commits() {
  local i list=""
  for ((i = $4; i < $4 + $3; i++)); do
    list+="$(commit_obj "$(printf '%040x' "$i")" "$(good_commit_msg)")"$'\n'
  done
  printf '%s' "$list" | jq -cs '.' >"$1/commits-$2.json"
}

d=$(new_case pages-good)
page_commits "$d" 1 100 1
page_commits "$d" 2 1 101
set_commit_count "$d" 101
jq -n '[range(0;100) | {name:(if . == 0 then "build" else "job" + tostring end),status:"completed",conclusion:"success"}] | {total_count:101,check_runs:.}' >"$d/checks-1.json"
jq -n '{total_count:101,check_runs:[{name:"bootstrapper-test",status:"completed",conclusion:"success"},{name:"description",status:"completed",conclusion:"success"}]}' >"$d/checks-2.json"
expect_merged "more than one page of commits and of check runs merges (a required check on page 2 counts)" "$d"
calls=$(cat "$d/calls.log")
if has "$calls" "pulls/7/commits?per_page=100&page=2" && has "$calls" "check-runs?per_page=100&page=2"; then
  ok "page 2 of the commits and of the check runs is read"
else
  bad "page 2 of the commits and of the check runs is read" "$calls"
fi
if ! has "$calls" "page=3"; then ok "reading stops at the first short page"; else bad "reading stops at the first short page" "$calls"; fi

d=$(new_case pages-commit-2)
page_commits "$d" 1 100 1
printf '[%s]\n' "$(commit_obj f000004444444444444444444444444444444444 'feat(calc): late')" >"$d/commits-2.json"
set_commit_count "$d" 101
jq -n '{total_count:2,check_runs:[{name:"build",status:"completed",conclusion:"success"}]}' >"$d/checks-1.json"
expect_refused "a commit on page 2 without trailers is found" "$d" "f000004"

d=$(new_case pages-check-2)
page_commits "$d" 1 2 1
jq -n '[range(0;100) | {name:("job" + tostring),status:"completed",conclusion:"success"}] | {total_count:101,check_runs:.}' >"$d/checks-1.json"
jq -n '{total_count:101,check_runs:[{name:"late-job",status:"completed",conclusion:"failure"}]}' >"$d/checks-2.json"
expect_refused "a failed check run on page 2 is found" "$d" "late-job"

# PBI-1.97 (i): an element of check_runs that is not an object stopped the read of the page without
# a word, and the runs after it were dropped; a failed run after it was never seen. The API does
# not return one today; a response that holds one is unreadable, and the PR is refused.
n_el=0
for bad_el in '"oops"' '7' 'null' '[]'; do
  n_el=$((n_el + 1))
  d=$(new_case "checks-non-object-$n_el")
  jq --argjson e "$bad_el" '.check_runs = [.check_runs[0], $e] + .check_runs[1:] + [{name:"late-job",status:"completed",conclusion:"failure"}] | .total_count += 2' "$d/checks-1.json" >"$d/checks.tmp" && mv "$d/checks.tmp" "$d/checks-1.json"
  expect_refused "a check-runs response with the element $bad_el among the runs is refused as unreadable" "$d" "cannot read the check runs"
done
# check_runs that is an object whose values are good runs is not an array: unreadable as well (the
# array test of the same line; without it the values would be read as the runs).
d=$(new_case checks-object-not-array)
jq '.check_runs = (.check_runs | to_entries | map({key: (.key | tostring), value}) | from_entries)' "$d/checks-1.json" >"$d/checks.tmp" && mv "$d/checks.tmp" "$d/checks-1.json"
expect_refused "a check-runs response whose check_runs is an object of good runs, not an array, is refused as unreadable" "$d" "cannot read the check runs"

d=$(new_case pages-cap)
page_commits "$d" 1 100 1
jq -n '[range(0;100) | {name:("job" + tostring),status:"completed",conclusion:"success"}] | {total_count:5000,check_runs:.}' >"$d/checks-1.json"
for ((i = 2; i <= 50; i++)); do
  cp "$d/commits-1.json" "$d/commits-$i.json"
  cp "$d/checks-1.json" "$d/checks-$i.json"
done
run_helper "$d"
if [ "$rc" = 1 ] && [ ! -e "$d/put.args" ] && has "$err" "50 pages of commits" && has "$err" "more than 5000 check runs" &&
  ! has "$(cat "$d/calls.log")" "page=51"; then
  ok "reading stops at 50 pages of commits and of check runs, and the PR is refused"
else
  bad "reading stops at 50 pages of commits and of check runs, and the PR is refused (exit $rc)" "$err"
fi

# GitHub lists at most 250 commits of a PR (3 pages of 100, then nothing). A PR with more must be
# refused: the commits beyond the 250th are not seen, so they are not checked.
d=$(new_case commits-over-250)
page_commits "$d" 1 100 1
page_commits "$d" 2 100 101
page_commits "$d" 3 50 201
set_commit_count "$d" 300
expect_refused "a PR with 300 commits, of which the API lists 250, is refused" "$d" "says it has 300 commits, but 250 were read"

d=$(new_case commits-250-exact)
page_commits "$d" 1 100 1
page_commits "$d" 2 100 101
page_commits "$d" 3 50 201
set_commit_count "$d" 250
expect_merged "a PR with exactly 250 commits, all listed, merges" "$d"

d=$(new_case commits-short-read)
set_commit_count "$d" 3
expect_refused "a PR whose commit count is larger than the commits read is refused" "$d" "says it has 3 commits, but 2 were read"

d=$(new_case commits-no-count)
jq 'del(.commits)' "$d/pr.json" >"$d/pr.tmp" && mv "$d/pr.tmp" "$d/pr.json"
expect_refused "a PR object without a commit count is refused" "$d" "says it has an unknown number of commits, but 2 were read"

# ---------- dry run ----------

d=$(new_case dry-run)
run_helper "$d" --dry-run
if [ "$rc" = 0 ] && [ ! -e "$d/put.args" ] && has "$out" "$GOOD_TITLE (#7)" && has "$out" "Session-ID: $DEFAULT_SID" &&
  has "$out" "Claude-Session: $LINK" && has "$out" "Co-Authored-By: $CO_DEFAULT"; then
  ok "--dry-run records no PUT and prints the title and the message it would use"
else
  bad "--dry-run records no PUT and prints the title and the message it would use (exit $rc)" "$out $err"
fi
if ! has "$(cat "$d/calls.log")" "git/commits/"; then ok "--dry-run reads no merge commit"; else bad "--dry-run reads no merge commit" "$(cat "$d/calls.log")"; fi

d=$(new_case dry-run-refused)
set_pr "$d" open true "$GOOD_TITLE" "$GOOD_BODY"
expect_refused "--dry-run still refuses a PR that would be refused" "$d" "is a draft" --dry-run

# ---------- the branch, the claim and the approval ----------

d=$(new_case branch-records)
jq '.head.ref = "records/the-thing"' "$d/pr.json" >"$d/pr.tmp" && mv "$d/pr.tmp" "$d/pr.json"
expect_refused "a branch with a type that P-2 § 1 (3) does not list is refused" "$d" "branch"

d=$(new_case branch-no-slash)
jq '.head.ref = "thething"' "$d/pr.json" >"$d/pr.tmp" && mv "$d/pr.tmp" "$d/pr.json"
expect_refused "a branch without a type and a slash is refused" "$d" "branch"

d=$(new_case branch-empty-description)
jq '.head.ref = "docs/"' "$d/pr.json" >"$d/pr.tmp" && mv "$d/pr.tmp" "$d/pr.json"
expect_refused "a branch with no short description is refused" "$d" "branch"

for t in feat fix docs style refactor perf test build ci chore revert; do
  d=$(new_case "branch-type-$t")
  jq --arg r "$t/the-thing" '.head.ref = $r' "$d/pr.json" >"$d/pr.tmp" && mv "$d/pr.tmp" "$d/pr.json"
  expect_merged "the branch type $t is accepted" "$d"
done

d=$(new_case branch-tool)
jq '.head.ref = "claude/the-thing-AbC123"' "$d/pr.json" >"$d/pr.tmp" && mv "$d/pr.tmp" "$d/pr.json"
expect_merged "a branch name that a tool assigns (claude/...) is accepted" "$d"

d=$(new_case claim-files)
jq -n '{files:[{filename:"src/a.ts"}]}' >"$d/commit-c000001111111111111111111111111111111111.json"
expect_refused "a PR whose first commit holds files (not claimed first) is refused" "$d" "first commit"

d=$(new_case claim-later-commit-files)
jq -n '{files:[{filename:"src/a.ts"}]}' >"$d/commit-c000002222222222222222222222222222222222.json"
expect_merged "files in a later commit do not matter for the claim" "$d"

d=$(new_case claim-read-fails)
: >"$d/commit-fails"
expect_refused "a first commit that cannot be read refuses the merge" "$d" "first commit"

d=$(new_case claim-sha-malformed)
python3 -I - "$d" <<'PYEOF2'
import json, sys
d = sys.argv[1]
c = json.load(open(d + "/commits-1.json"))
c[0]["sha"] = "not-a-sha"
json.dump(c, open(d + "/commits-1.json", "w"))
PYEOF2
expect_refused "a first commit whose sha is not 40 hex characters refuses the merge" "$d" "cannot read the first commit"

# ---------- the title carried [claim] (Process P-2 § 4 (3)) ----------

d=$(new_case claim-title-renamed)
expect_merged "a PR whose title was renamed from a [claim] title merges" "$d"

d=$(new_case claim-title-no-events)
set_timeline "$d" 1 commented "" ""
expect_refused "a PR whose timeline has no rename is refused: its title never started with [claim]" "$d" "never started with [claim]"

d=$(new_case claim-title-empty-timeline)
printf '[]\n' >"$d/timeline-1.json"
expect_refused "a PR with an empty timeline is refused" "$d" "never started with [claim]"

d=$(new_case claim-title-other-rename)
set_timeline "$d" 1 renamed "docs(x): first wording" "$GOOD_TITLE"
expect_refused "a rename from a title that does not start with [claim] does not count" "$d" "never started with [claim]"

d=$(new_case claim-title-marker-inside)
set_timeline "$d" 1 renamed "feat(calc): [claim] the thing" "$GOOD_TITLE"
expect_refused "a [claim] that is not at the start of the old title does not count" "$d" "never started with [claim]"

d=$(new_case claim-title-not-a-rename-event)
python3 -I - "$d" <<'PYEOF7'
import json, sys
d = sys.argv[1]
json.dump([{"event": "commented", "rename": {"from": "[claim] feat(calc): add the thing", "to": "feat(calc): add the thing"}}], open(d + "/timeline-1.json", "w"))
PYEOF7
expect_refused "an event that is not a rename does not count, whatever it carries" "$d" "never started with [claim]"

d=$(new_case claim-title-bracket-not-closed)
set_timeline "$d" 1 renamed "[claimed] feat(calc): add the thing" "$GOOD_TITLE"
expect_refused "an old title that starts with [claimed] does not count (the closing bracket is part of the marker)" "$d" "never started with [claim]"

d=$(new_case claim-title-second-page)
python3 -I - "$d" <<'PYEOF3'
import json, sys
d = sys.argv[1]
json.dump([{"event": "commented"} for _ in range(100)], open(d + "/timeline-1.json", "w"))
json.dump([{"event": "renamed", "rename": {"from": "[claim] feat(calc): add the thing", "to": "feat(calc): add the thing"}}], open(d + "/timeline-2.json", "w"))
PYEOF3
expect_merged "the rename from [claim] on the second page of the timeline counts" "$d"

d=$(new_case claim-title-first-page-then-clean-page)
python3 -I - "$d" <<'PYEOF6'
import json, sys
d = sys.argv[1]
json.dump([{"event": "renamed", "rename": {"from": "[claim] feat(calc): add the thing", "to": "feat(calc): add the thing"}}] + [{"event": "commented"} for _ in range(99)], open(d + "/timeline-1.json", "w"))
json.dump([{"event": "commented"}], open(d + "/timeline-2.json", "w"))
PYEOF6
expect_merged "a rename from [claim] on a full first page still counts after a clean second page" "$d"

d=$(new_case claim-title-read-fails)
: >"$d/timeline-fails"
expect_refused "a timeline that cannot be read refuses the merge" "$d" "cannot read the timeline"

d=$(new_case claim-title-not-an-array)
printf '{"message":"odd"}\n' >"$d/timeline-1.json"
expect_refused "a timeline that is not a list refuses the merge" "$d" "cannot read the timeline"

d=$(new_case claim-title-entry-not-an-object)
printf '[1]\n' >"$d/timeline-1.json"
expect_refused "a timeline page with an entry that is not an object refuses the merge" "$d" "cannot read the rename events"

d=$(new_case claim-title-rename-not-an-object)
printf '[{"event":"renamed","rename":"x"}]\n' >"$d/timeline-1.json"
expect_refused "a rename event whose rename is not an object refuses the merge" "$d" "cannot read the rename events"

d=$(new_case claim-title-from-not-a-string)
printf '[{"event":"renamed","rename":{"from":5,"to":"x"}}]\n' >"$d/timeline-1.json"
expect_refused "a rename event whose old title is not a string refuses the merge" "$d" "cannot read the rename events"

d=$(new_case claim-title-bad-second-page)
python3 -I - "$d" <<'PYEOF5'
import json, sys
d = sys.argv[1]
json.dump([{"event": "renamed", "rename": {"from": "[claim] feat(calc): add the thing", "to": "feat(calc): add the thing"}}] + [{"event": "commented"} for _ in range(99)], open(d + "/timeline-1.json", "w"))
json.dump([1], open(d + "/timeline-2.json", "w"))
PYEOF5
expect_refused "a good rename on page 1 does not hide a malformed page 2" "$d" "cannot read the rename events"

d=$(new_case claim-title-too-long)
python3 -I - "$d" <<'PYEOF4'
import json, sys
d = sys.argv[1]
for n in range(1, 31):
    json.dump([{"event": "commented"} for _ in range(100)], open("%s/timeline-%d.json" % (d, n), "w"))
PYEOF4
expect_refused "a timeline of more than 30 full pages refuses the merge" "$d" "30 pages"

d=$(new_case gate-notices-need-verdict)
set_files "$d" THIRD-PARTY-NOTICES.md
expect_refused "THIRD-PARTY-NOTICES.md is not a records file and needs a verdict" "$d" "Crog review"

d=$(new_case gate-code-no-verdict)
set_files "$d" src/main.ts
expect_refused "a PR that changes code and has no verdict is refused" "$d" "Crog review"

d=$(new_case gate-code-good)
set_files "$d" src/main.ts
set_comments "$d" "$GOOD_VERDICT" "$AFTER_CI"
expect_merged "a PR that changes code merges with a good verdict" "$d"

d=$(new_case gate-spec)
set_files "$d" docs/SPEC.md
expect_refused "a PR that changes docs/SPEC.md and has no verdict is refused" "$d" "Crog review"

d=$(new_case gate-design)
set_files "$d" docs/design/live-data-providers.md
expect_refused "a PR that changes a design document and has no verdict is refused" "$d" "Crog review"

d=$(new_case gate-workflow)
set_files "$d" .github/workflows/ci.yml
expect_refused "a PR that changes a workflow and has no verdict is refused" "$d" "Crog review"

d=$(new_case gate-records-only)
set_files "$d" docs/BACKLOG.md STATUS.md CHANGELOG.md memory/decisions.md docs/NEXT_SESSION.md
set_status "$d" 'Last update: 2026-12-07'
expect_merged "a PR that changes only records files needs no verdict" "$d"

d=$(new_case gate-backlog-done)
set_done_files "$d" $'@@ -1,2 +1,2 @@\n-An old line.\n+A new line.\n # Backlog, done'
expect_merged "docs/BACKLOG-DONE.md is a records file and needs no verdict" "$d"

# edition_case <name>: a Rules edition PR (RULES.md L § 8), which has no claim, no changelog line of
# earlier PRs and no review: its first commit holds files, its title never started with [claim], its
# changelog lacks PR 3, and it changes only files under bootstrap/stubs/rules/
edition_case() {
  local ed
  ed=$(new_case "$1")
  jq '.title = "chore(rules): take Rules edition 2026-12-18-abcdef0" | .head.ref = "chore/rules-edition-2026-12-18-abcdef0"' "$ed/pr.json" >"$ed/pr.tmp" && mv "$ed/pr.tmp" "$ed/pr.json"
  set_files "$ed" bootstrap/stubs/rules/RULES.md bootstrap/stubs/rules/EDITION
  jq -n '{files:[{filename:"bootstrap/stubs/rules/EDITION"}]}' >"$ed/commit-c000001111111111111111111111111111111111.json"
  printf '[]\n' >"$ed/timeline-1.json"
  set_changelog "$ed" 1 2 4 5 6
  echo "$ed"
}

d=$(edition_case edition-good)
expect_merged "a Rules edition PR merges with no claim, no changelog line of earlier PRs and no review" "$d"
if ! has "$(cat "$d/calls.log")" "contents/CHANGELOG.md"; then ok "an edition PR does not read the changelog"; else bad "an edition PR does not read the changelog" "$(cat "$d/calls.log")"; fi

d=$(edition_case edition-no-sid)
printf '[%s]\n' "$(commit_obj c000001111111111111111111111111111111111 'chore(rules): take it')" >"$d/commits-1.json"
set_commit_count "$d" 1
expect_refused "an edition PR still needs the trailers on its commits" "$d" "c000001"

d=$(edition_case edition-no-link)
set_pr "$d" open false "chore(rules): take Rules edition 2026-12-18-abcdef0" "no link here"
jq '.head.ref = "chore/rules-edition-2026-12-18-abcdef0"' "$d/pr.json" >"$d/pr.tmp" && mv "$d/pr.tmp" "$d/pr.json"
expect_refused "an edition PR still needs the session link in its description" "$d" "no session link"

d=$(edition_case edition-red)
set_checks "$d/checks-1.json" 2 build completed success bootstrapper-test completed failure
expect_refused "an edition PR still needs green required checks" "$d" "bootstrapper-test"

d=$(edition_case edition-extra-file)
set_files "$d" bootstrap/stubs/rules/RULES.md docs/BACKLOG.md
expect_refused "a PR on the edition branch that also changes another file is not an edition PR (claim asked)" "$d" "first commit"

d=$(edition_case edition-extra-code)
set_files "$d" bootstrap/stubs/rules/RULES.md tools/check-status.sh
expect_refused "a PR on the edition branch that also changes code is not an edition PR (verdict asked)" "$d" "Crog review"

d=$(edition_case edition-lookalike-folder)
set_files "$d" bootstrap/stubs/rules-extra/RULES.md
expect_refused "a folder that only starts like the edition folder is not it" "$d" "first commit"

d=$(edition_case edition-rename-out)
echo '[{"filename":"bootstrap/stubs/rules/a.md","previous_filename":"docs/a.md","status":"renamed"}]' >"$d/files-1.json"
expect_refused "a rename into the edition folder from another folder is not an edition PR" "$d" "first commit"

d=$(edition_case edition-wrong-branch)
jq '.head.ref = "chore/other-thing"' "$d/pr.json" >"$d/pr.tmp" && mv "$d/pr.tmp" "$d/pr.json"
expect_refused "the edition files on another branch are not an edition PR" "$d" "first commit"

d=$(edition_case edition-wrong-title)
jq '.title = "chore(rules): change the rules"' "$d/pr.json" >"$d/pr.tmp" && mv "$d/pr.tmp" "$d/pr.json"
expect_refused "the edition files under another title are not an edition PR" "$d" "first commit"

d=$(edition_case edition-no-files)
printf '[]\n' >"$d/files-1.json"
expect_refused "a PR that changes no file is not an edition PR, whatever its branch and title" "$d" "first commit"

d=$(edition_case edition-files-unreadable)
: >"$d/files-fails"
expect_refused "an edition PR whose files cannot be read is refused" "$d" "files of PR"
if has "$err" "first commit"; then ok "and it is not taken for an edition PR"; else bad "and it is not taken for an edition PR" "$err"; fi

d=$(new_case gate-mixed)
set_files "$d" docs/BACKLOG.md src/main.ts
expect_refused "a PR that changes a records file and a code file needs a verdict" "$d" "Crog review"

d=$(new_case gate-look-alike)
set_files "$d" docs/BACKLOG.md.bak memory-notes/x.md
expect_refused "a path that only starts like a records file is not one" "$d" "Crog review"

d=$(new_case gate-no-files)
expect_merged "a PR with no changed files needs no verdict" "$d"

d=$(new_case gate-files-page-2)
python3 -I - "$d" <<'PYEOF'
import json, sys
d = sys.argv[1]
json.dump([{"filename": "docs/BACKLOG.md"} for _ in range(100)], open(d + "/files-1.json", "w"))
json.dump([{"filename": "src/late.ts"}], open(d + "/files-2.json", "w"))
PYEOF
expect_refused "a gated file on page 2 of the files is found" "$d" "Crog review"

d=$(new_case gate-files-read-fails)
: >"$d/files-fails"
expect_refused "files that cannot be read refuse the merge" "$d" "files of PR"

d=$(new_case gate-rename-out-of-code)
echo '[{"filename":"memory/foo.ts","previous_filename":"src/foo.ts","status":"renamed"}]' >"$d/files-1.json"
expect_refused "a rename out of src/ into memory/ is a change of src/ and needs a verdict" "$d" "Crog review"

d=$(new_case gate-rename-into-code)
echo '[{"filename":"src/foo.ts","previous_filename":"memory/foo.ts","status":"renamed"}]' >"$d/files-1.json"
expect_refused "a rename into src/ needs a verdict" "$d" "Crog review"

d=$(new_case gate-rename-records)
echo '[{"filename":"docs/BACKLOG.md","previous_filename":"memory/old.md","status":"renamed"}]' >"$d/files-1.json"
expect_merged "a rename between two records files needs no verdict" "$d"

d=$(new_case gate-filename-not-string)
echo '[{"filename":5}]' >"$d/files-1.json"
expect_refused "a file name that is not a string is judged as a file that needs a verdict" "$d" "Crog review"

d=$(new_case gate-file-not-object)
echo '[5]' >"$d/files-1.json"
expect_refused "a files list that jq cannot judge refuses the merge instead of passing it" "$d" "cannot tell which files"

d=$(new_case gate-files-cap)
python3 -I - "$d" <<'PYEOF2'
import json, sys
d = sys.argv[1]
for i in range(1, 32):
    json.dump([{"filename": "docs/BACKLOG.md"} for _ in range(100)], open(d + "/files-%d.json" % i, "w"))
PYEOF2
run_helper "$d"
if [ "$rc" = 1 ] && [ ! -e "$d/put.args" ] && has "$err" "30 pages" && ! has "$(cat "$d/calls.log")" "files?per_page=100&page=31"; then
  ok "reading the files stops at 30 pages and the PR is refused"
else
  bad "reading the files stops at 30 pages and the PR is refused (exit $rc)" "$err"
fi

d=$(new_case gate-comments-page-2)
set_files "$d" src/main.ts
python3 -I - "$d" "$GOOD_VERDICT" "$AFTER_CI" <<'PYEOF2'
import json, sys
d, good, t = sys.argv[1:4]
json.dump([{"body": "chat %d" % i, "created_at": "2026-12-07T09:00:00Z"} for i in range(100)], open(d + "/comments-1.json", "w"))
json.dump([{"body": good, "created_at": t, "author_association": "MEMBER"}], open(d + "/comments-2.json", "w"))
PYEOF2
expect_merged "a verdict on page 2 of the comments is found" "$d"

d=$(new_case gate-comments-cap)
set_files "$d" src/main.ts
python3 -I - "$d" <<'PYEOF2'
import json, sys
d = sys.argv[1]
for i in range(1, 52):
    json.dump([{"body": "chat", "created_at": "2026-12-07T09:00:00Z"} for _ in range(100)], open(d + "/comments-%d.json" % i, "w"))
PYEOF2
run_helper "$d"
if [ "$rc" = 1 ] && [ ! -e "$d/put.args" ] && has "$err" "50 pages" && ! has "$(cat "$d/calls.log")" "comments?per_page=100&page=51"; then
  ok "reading the comments stops at 50 pages and the PR is refused"
else
  bad "reading the comments stops at 50 pages and the PR is refused (exit $rc)" "$err"
fi

d=$(new_case gate-verdict-list-order)
set_files "$d" src/main.ts
set_comments "$d" "$GOOD_VERDICT" "$AFTER_CI" "$(verdict_body "${HEAD_SHA:0:7}" 'Crog review: CHANGES NEEDED' yes yes yes)" '2026-12-07T10:01:00Z'
expect_merged "the latest verdict is the one with the latest time, not the last in the list" "$d"

d=$(new_case gate-only-description-run)
set_files "$d" src/main.ts
set_checks "$d/checks-1.json" 1 description completed success
set_comments "$d" "$GOOD_VERDICT" "$AFTER_CI"
expect_refused "a verdict cannot be shown to follow CI when no check run other than description exists" "$d" "not after the last check run"

d=$(new_case gate-comments-read-fails)
set_files "$d" src/main.ts
: >"$d/comments-fails"
expect_refused "comments that cannot be read refuse a gated merge" "$d" "comments of PR"

d=$(new_case gate-wrong-head)
set_files "$d" src/main.ts
set_comments "$d" "$(verdict_body 1234567 'Crog review: APPROVE' yes yes yes)" "$AFTER_CI"
expect_refused "a verdict that names another head is refused" "$d" "head"

d=$(new_case gate-no-link)
set_files "$d" src/main.ts
set_comments "$d" "$(verdict_body "${HEAD_SHA:0:7}" 'Crog review: APPROVE' no yes yes)" "$AFTER_CI"
expect_refused "a verdict without the session link is refused" "$d" "session link"

d=$(new_case gate-no-id)
set_files "$d" src/main.ts
set_comments "$d" "$(verdict_body "${HEAD_SHA:0:7}" 'Crog review: APPROVE' yes no yes)" "$AFTER_CI"
expect_refused "a verdict without the session ID is refused" "$d" "session ID"

d=$(new_case gate-no-threat)
set_files "$d" src/main.ts
set_comments "$d" "$(verdict_body "${HEAD_SHA:0:7}" 'Crog review: APPROVE' yes yes no)" "$AFTER_CI"
expect_refused "a verdict without a statement of the threat model is refused" "$d" "threat model"

d=$(new_case gate-changes-needed)
set_files "$d" src/main.ts
set_comments "$d" "$(verdict_body "${HEAD_SHA:0:7}" 'Crog review: CHANGES NEEDED' yes yes yes)" "$AFTER_CI"
expect_refused "a latest verdict of CHANGES NEEDED is refused" "$d" "APPROVE"

d=$(new_case gate-approve-then-changes)
set_files "$d" src/main.ts
set_comments "$d" "$GOOD_VERDICT" "$AFTER_CI" "$(verdict_body "${HEAD_SHA:0:7}" 'Crog review: CHANGES NEEDED' yes yes yes)" '2026-12-07T10:10:00Z'
expect_refused "a CHANGES NEEDED after an APPROVE blocks the merge" "$d" "APPROVE"

d=$(new_case gate-changes-then-approve)
set_files "$d" src/main.ts
set_comments "$d" "$(verdict_body "${HEAD_SHA:0:7}" 'Crog review: CHANGES NEEDED' yes yes yes)" '2026-12-07T10:01:00Z' "$GOOD_VERDICT" "$AFTER_CI"
expect_merged "an APPROVE after a CHANGES NEEDED merges" "$d"

d=$(new_case gate-before-ci)
set_files "$d" src/main.ts
set_comments "$d" "$GOOD_VERDICT" '2026-12-07T09:59:59Z'
expect_refused "a verdict posted before the last check run finished is refused" "$d" "after"

d=$(new_case gate-description-run-later)
set_files "$d" src/main.ts
set_checks "$d/checks-1.json" 3 build completed success bootstrapper-test completed success description completed success
jq '.check_runs[2].completed_at = "2026-12-07T10:30:00Z"' "$d/checks-1.json" >"$d/checks.tmp" && mv "$d/checks.tmp" "$d/checks-1.json"
set_comments "$d" "$GOOD_VERDICT" "$AFTER_CI"
expect_merged "a later run of the description check does not outdate the verdict" "$d"

# ---------- PBI-1.96: a verdict counts only from an account that may review ----------

STRANGER_ASSOCS="NONE CONTRIBUTOR FIRST_TIME_CONTRIBUTOR FIRST_TIMER MANNEQUIN member Member"
for assoc in OWNER MEMBER COLLABORATOR; do
  d=$(new_case "gate-assoc-$assoc")
  set_files "$d" src/main.ts
  set_comments_assoc "$d" "$GOOD_VERDICT" "$AFTER_CI" "$assoc"
  expect_merged "a verdict of an account with the association $assoc counts" "$d"
done
for assoc in $STRANGER_ASSOCS; do
  d=$(new_case "gate-assoc-$assoc")
  set_files "$d" src/main.ts
  set_comments_assoc "$d" "$GOOD_VERDICT" "$AFTER_CI" "$assoc"
  expect_refused "a verdict of an account with the association $assoc does not count" "$d" "no Crog review: comment"
done
d=$(new_case gate-assoc-missing)
set_files "$d" src/main.ts
set_comments_assoc "$d" "$GOOD_VERDICT" "$AFTER_CI" -
expect_refused "a verdict whose comment has no association does not count" "$d" "no Crog review: comment"

d=$(new_case gate-assoc-stranger-after-approve)
set_files "$d" src/main.ts
set_comments_assoc "$d" "$GOOD_VERDICT" "$AFTER_CI" MEMBER "$(verdict_body "${HEAD_SHA:0:7}" 'Crog review: CHANGES NEEDED' yes yes yes)" '2026-12-07T10:10:00Z' NONE
expect_merged "a stranger's later CHANGES NEEDED does not replace the latest verdict" "$d"

d=$(new_case gate-assoc-stranger-over-changes)
set_files "$d" src/main.ts
set_comments_assoc "$d" "$(verdict_body "${HEAD_SHA:0:7}" 'Crog review: CHANGES NEEDED' yes yes yes)" '2026-12-07T10:01:00Z' MEMBER "$GOOD_VERDICT" "$AFTER_CI" NONE
expect_refused "a stranger's APPROVE does not replace a CHANGES NEEDED of a member" "$d" "is not an APPROVE"

d=$(new_case gate-assoc-stranger-no-threat)
set_files "$d" src/main.ts
set_comments_assoc "$d" "Crog review: APPROVE" '2026-12-07T09:00:00Z' NONE "$GOOD_VERDICT" "$AFTER_CI" MEMBER
expect_merged "a stranger's Crog review: comment with no threat model does not block a merge" "$d"

d=$(new_case gate-assoc-stranger-no-threat-ungated)
set_comments_assoc "$d" "Crog review: APPROVE" '2026-12-07T09:00:00Z' NONE
expect_merged "a stranger's Crog review: comment on a PR that needs no review does not block a merge" "$d"

d=$(new_case gate-assoc-member-no-threat)
set_comments_assoc "$d" "Crog review: APPROVE" '2026-12-07T09:00:00Z' MEMBER
expect_refused "a member's Crog review: comment with no threat model still blocks a merge" "$d" "threat model"

d=$(new_case gate-other-comments)
set_files "$d" src/main.ts
set_comments "$d" 'A note from the author.' '2026-12-07T09:00:00Z' "$GOOD_VERDICT" "$AFTER_CI" 'Thanks, merging.' '2026-12-07T10:20:00Z'
expect_merged "comments that are not verdicts do not matter" "$d"

d=$(new_case gate-full-head)
set_files "$d" src/main.ts
set_comments "$d" "$(verdict_body "$HEAD_SHA" 'Crog review: APPROVE' yes yes yes)" "$AFTER_CI"
expect_merged "a verdict that names the full head merges" "$d"

d=$(new_case gate-all-reasons)
set_files "$d" src/main.ts
jq '.head.ref = "records/x"' "$d/pr.json" >"$d/pr.tmp" && mv "$d/pr.tmp" "$d/pr.json"
jq -n '{files:[{filename:"src/a.ts"}]}' >"$d/commit-c000001111111111111111111111111111111111.json"
run_helper "$d"
if [ "$rc" = 1 ] && [ ! -e "$d/put.args" ] && [ "$(error_lines)" -ge 3 ] && has "$err" "branch" && has "$err" "first commit" && has "$err" "Crog review"; then
  ok "all three new reasons are listed together"
else
  bad "all three new reasons are listed together (exit $rc)" "$err"
fi

# ---------- after the PUT ----------

d=$(new_case verify-none)
printf 'feat(calc): add the thing (#7)\n\nBody without trailers.\n' >"$d/gitcommit-message"
run_helper "$d"
if [ "$rc" = 1 ] && [ -e "$d/put.args" ] && has "$err" "error:" && has "$err" "$MERGE_SHA" && has "$err" "already merged"; then
  ok "a merge commit without the trailers exits 1 and says that the merge is done"
else
  bad "a merge commit without the trailers exits 1 and says that the merge is done (exit $rc)" "$err"
fi

d=$(new_case verify-no-sid)
printf 'feat(calc): add the thing (#7)\n\nBody.\n\nClaude-Session: %s\nCo-Authored-By: x <x@example.com>\n' "$LINK" >"$d/gitcommit-message"
run_helper "$d"
if [ "$rc" = 1 ] && has "$err" "Session-ID"; then ok "a merge commit without the Session-ID trailer exits 1"; else bad "a merge commit without the Session-ID trailer exits 1 (exit $rc)" "$err"; fi

d=$(new_case verify-no-link)
printf 'feat(calc): add the thing (#7)\n\nBody.\n\nSession-ID: %s\nCo-Authored-By: x <x@example.com>\n' "$DEFAULT_SID" >"$d/gitcommit-message"
run_helper "$d"
if [ "$rc" = 1 ] && has "$err" "Claude-Session"; then ok "a merge commit without the Claude-Session trailer exits 1"; else bad "a merge commit without the Claude-Session trailer exits 1 (exit $rc)" "$err"; fi

d=$(new_case merge-refused)
: >"$d/merge-refused"
run_helper "$d"
if [ "$rc" = 1 ] && has "$err" "error:" && has "$err" "nothing was merged" && ! has "$(cat "$d/calls.log")" "git/commits/"; then
  ok "a merge that GitHub refuses exits 1 and the merge commit is not read"
else
  bad "a merge that GitHub refuses exits 1 and the merge commit is not read (exit $rc)" "$err"
fi

# ---------- arguments ----------

d=$(new_case usage)
out=$(cd "$d" && env FAKE_DIR="$d" PATH="$tmp/fakebin:$PATH" CLAUDE_CODE_SESSION_ID="$DEFAULT_SID" bash "$HELPER" --session-link "$LINK" --message-file "$d/message.txt" 2>"$d/stderr")
rc=$?
if [ "$rc" = 2 ] && has "$(cat "$d/stderr")" "error:" && [ ! -e "$d/calls.log" ]; then ok "no PR number is a usage error (exit 2) before any call"; else bad "no PR number is a usage error (exit 2) before any call (exit $rc)" "$(cat "$d/stderr")"; fi

d=$(new_case usage-flag)
run_helper "$d" --force
if [ "$rc" = 2 ] && has "$err" "error:" && [ ! -e "$d/put.args" ]; then ok "an unknown flag is a usage error (exit 2)"; else bad "an unknown flag is a usage error (exit 2) (exit $rc)" "$err"; fi

d=$(new_case usage-no-link)
out=$(cd "$d" && env FAKE_DIR="$d" PATH="$tmp/fakebin:$PATH" CLAUDE_CODE_SESSION_ID="$DEFAULT_SID" bash "$HELPER" 7 --message-file "$d/message.txt" 2>"$d/stderr")
rc=$?
if [ "$rc" = 2 ] && has "$(cat "$d/stderr")" "--session-link"; then ok "a missing --session-link is a usage error (exit 2)"; else bad "a missing --session-link is a usage error (exit 2) (exit $rc)" "$(cat "$d/stderr")"; fi

d=$(new_case usage-no-message)
out=$(cd "$d" && env FAKE_DIR="$d" PATH="$tmp/fakebin:$PATH" CLAUDE_CODE_SESSION_ID="$DEFAULT_SID" bash "$HELPER" 7 --session-link "$LINK" 2>"$d/stderr")
rc=$?
if [ "$rc" = 2 ] && has "$(cat "$d/stderr")" "--message-file"; then ok "a missing --message-file is a usage error (exit 2)"; else bad "a missing --message-file is a usage error (exit 2) (exit $rc)" "$(cat "$d/stderr")"; fi

d=$(new_case usage-bad-pr)
out=$(cd "$d" && env FAKE_DIR="$d" PATH="$tmp/fakebin:$PATH" CLAUDE_CODE_SESSION_ID="$DEFAULT_SID" bash "$HELPER" seven --session-link "$LINK" --message-file "$d/message.txt" 2>"$d/stderr")
rc=$?
if [ "$rc" = 2 ] && has "$(cat "$d/stderr")" "error:"; then ok "a PR number that is not a number is a usage error (exit 2)"; else bad "a PR number that is not a number is a usage error (exit 2) (exit $rc)" "$(cat "$d/stderr")"; fi

d=$(new_case usage-bad-link)
run_helper "$d" --session-link 'https://example.com/x'
if [ "$rc" = 2 ] && has "$err" "--session-link" && [ ! -e "$d/put.args" ]; then ok "a --session-link that is not a session link is a usage error (exit 2)"; else bad "a --session-link that is not a session link is a usage error (exit 2) (exit $rc)" "$err"; fi

d=$(new_case usage-bad-repo)
run_helper "$d" --repo 'not a repo'
if [ "$rc" = 2 ] && has "$err" "--repo"; then ok "a --repo that is not OWNER/REPO is a usage error (exit 2)"; else bad "a --repo that is not OWNER/REPO is a usage error (exit 2) (exit $rc)" "$err"; fi

d=$(new_case usage-bad-co)
run_helper "$d" --co-author 'someone'
if [ "$rc" = 2 ] && has "$err" "--co-author"; then ok "a --co-author that is not NAME <EMAIL> is a usage error (exit 2)"; else bad "a --co-author that is not NAME <EMAIL> is a usage error (exit 2) (exit $rc)" "$err"; fi

# ---------- --expect-head: the head that was reviewed ----------

d=$(new_case expect-head-full)
expect_merged "--expect-head with the full SHA of the head merges" "$d" --expect-head "$HEAD_SHA"

d=$(new_case expect-head-short)
expect_merged "--expect-head with the first 7 characters of the head merges" "$d" --expect-head "${HEAD_SHA:0:7}"

d=$(new_case expect-head-upper)
jq '.head.sha = "abcdef0123456789abcdef0123456789abcdef01"' "$d/pr.json" >"$d/pr.tmp" && mv "$d/pr.tmp" "$d/pr.json"
jq -n '{files:[]}' >"$d/commit-abcdef0123456789abcdef0123456789abcdef01.json"
set_test_merge "$d" "$BASE_SHA" abcdef0123456789abcdef0123456789abcdef01
set_checks "$d/checks-1.json" 2 build completed success bootstrapper-test completed success
expect_merged "--expect-head is read in either letter case" "$d" --expect-head ABCDEF0

d=$(new_case expect-head-other)
expect_refused "--expect-head with another SHA refuses, naming the head it read" "$d" "$HEAD_SHA" --expect-head 1234567
if has "$err" "1234567"; then ok "the refusal names the expected head too"; else bad "the refusal names the expected head too" "$err"; fi

d=$(new_case expect-head-not-prefix)
jq '.head.sha = "abcdef0123456789abcdef0123456789abcdef01"' "$d/pr.json" >"$d/pr.tmp" && mv "$d/pr.tmp" "$d/pr.json"
jq -n '{files:[]}' >"$d/commit-abcdef0123456789abcdef0123456789abcdef01.json"
set_test_merge "$d" "$BASE_SHA" abcdef0123456789abcdef0123456789abcdef01
# "bcdef01" is inside the head (from its second character) but is not the start of it
expect_refused "--expect-head must match the start of the head, not any part of it" "$d" "expected" --expect-head bcdef01

d=$(new_case expect-head-differs-late)
# the first 7 characters are the head's, the last one is not: the whole value is compared
expect_refused "--expect-head compares all the characters it is given, not the first 7" "$d" "expected" --expect-head "${HEAD_SHA:0:39}b"

d=$(new_case expect-head-dry-run)
run_helper "$d" --expect-head 1234567 --dry-run
if [ "$rc" = 1 ] && [ ! -e "$d/put.args" ] && has "$err" "expected"; then ok "a dry run refuses a head that is not the expected one too"; else bad "a dry run refuses a head that is not the expected one too (exit $rc)" "$err"; fi

d=$(new_case expect-head-with-others)
set_pr "$d" open true "$GOOD_TITLE" "$GOOD_BODY"
run_helper "$d" --expect-head 1234567
if [ "$rc" = 1 ] && [ "$(error_lines)" -ge 2 ] && has "$err" "is a draft" && has "$err" "expected"; then ok "the expected-head refusal is one reason among the others, all reported"; else bad "the expected-head refusal is one reason among the others, all reported (exit $rc, error lines $(error_lines))" "$err"; fi

for v in abc12 abcdef 12345g7 "" 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'; do
  d=$(new_case "expect-head-bad-$v")
  run_helper "$d" --expect-head "$v"
  if [ "$rc" = 2 ] && has "$err" "7 to 40 hexadecimal" && [ ! -e "$d/put.args" ]; then ok "--expect-head '$v' is a usage error (exit 2)"; else bad "--expect-head '$v' is a usage error (exit 2) (exit $rc)" "$err"; fi
done

d=$(new_case expect-head-no-value)
out=$(cd "$d" && env FAKE_DIR="$d" PATH="$tmp/fakebin:$PATH" CLAUDE_CODE_SESSION_ID="$DEFAULT_SID" bash "$HELPER" 7 --session-link "$LINK" --message-file "$d/message.txt" --expect-head 2>"$d/stderr")
rc=$?
if [ "$rc" = 2 ] && has "$(cat "$d/stderr")" "--expect-head needs a value"; then ok "--expect-head with no value is a usage error (exit 2)"; else bad "--expect-head with no value is a usage error (exit 2) (exit $rc)" "$(cat "$d/stderr")"; fi

# ---------- PBI-1.92 (a): a force-push is refused (P-2 § 7 (2)) ----------

d=$(new_case force-push)
set_timeline "$d" 1 renamed "[claim] $GOOD_TITLE" "$GOOD_TITLE" head_ref_force_pushed "" ""
expect_refused "a PR whose head was force-pushed is refused" "$d" "force-pushed"

d=$(new_case force-push-page-2)
python3 -I - "$d" <<'PY'
import json, sys
d = sys.argv[1]
json.dump([{"event": "renamed", "rename": {"from": "[claim] feat(calc): add the thing", "to": "feat(calc): add the thing"}}] + [{"event": "commented"} for _ in range(99)], open(d + "/timeline-1.json", "w"))
json.dump([{"event": "head_ref_force_pushed"}], open(d + "/timeline-2.json", "w"))
PY
expect_refused "a force-push on the second page of the timeline is found" "$d" "force-pushed"

d=$(new_case force-push-other-events)
set_timeline "$d" 1 renamed "[claim] $GOOD_TITLE" "$GOOD_TITLE" head_ref_deleted "" "" head_ref_restored "" "" committed "" ""
expect_merged "other branch events are not a force-push" "$d"

d=$(edition_case force-push-edition)
set_timeline "$d" 1 head_ref_force_pushed "" ""
expect_refused "a Rules edition PR whose head was force-pushed is refused too" "$d" "force-pushed"

d=$(edition_case edition-timeline-unreadable)
: >"$d/timeline-fails"
expect_refused "an edition PR whose timeline cannot be read is refused" "$d" "cannot read the timeline"

# ---------- F24 (PBI-1.100): a PR that was a draft is refused (P-2 § 4 (2)) ----------

d=$(new_case draft-claim)
set_timeline "$d" 1 renamed "[claim] $GOOD_TITLE" "$GOOD_TITLE" ready_for_review "" ""
expect_refused "a PR whose timeline has a ready_for_review event is refused: it was opened as a draft" "$d" "opened as a draft"
if has "$err" "Process P-2 § 4 (2)"; then ok "the reason names Process P-2 § 4 (2)"; else bad "the reason names Process P-2 § 4 (2)" "$err"; fi

d=$(new_case draft-claim-converted)
set_timeline "$d" 1 renamed "[claim] $GOOD_TITLE" "$GOOD_TITLE" convert_to_draft "" "" ready_for_review "" ""
expect_refused "a PR converted to draft and back is refused too (every PR is a claim)" "$d" "opened as a draft"

d=$(new_case draft-claim-convert-only)
set_timeline "$d" 1 renamed "[claim] $GOOD_TITLE" "$GOOD_TITLE" convert_to_draft "" ""
expect_merged "a convert_to_draft event alone is not a ready_for_review event" "$d"

d=$(new_case draft-claim-other-events)
set_timeline "$d" 1 renamed "[claim] $GOOD_TITLE" "$GOOD_TITLE" committed "" "" labeled "" "" review_requested "" "" reviewed "" "" commented "" ""
expect_merged "a PR whose timeline has events of other kinds merges" "$d"

d=$(new_case draft-claim-lookalike)
printf '%s\n' '[{"event":"renamed","rename":{"from":"[claim] feat(calc): add the thing","to":"feat(calc): add the thing"}},{"event":"commented","ready_for_review":true,"body":"ready_for_review","state":"ready_for_review"},{"event":"labeled","label":{"name":"ready_for_review"}}]' >"$d/timeline-1.json"
expect_merged "an event of another kind that carries a field or text named like the event does not count" "$d"

d=$(new_case draft-claim-first-page)
python3 -I - "$d" <<'PYEOF8'
import json, sys
d = sys.argv[1]
json.dump([{"event": "ready_for_review"}] + [{"event": "commented"} for _ in range(99)], open(d + "/timeline-1.json", "w"))
json.dump([{"event": "renamed", "rename": {"from": "[claim] feat(calc): add the thing", "to": "feat(calc): add the thing"}}], open(d + "/timeline-2.json", "w"))
PYEOF8
expect_refused "a ready_for_review event on the first of two pages counts" "$d" "opened as a draft"

d=$(new_case draft-claim-second-page)
python3 -I - "$d" <<'PYEOF9'
import json, sys
d = sys.argv[1]
json.dump([{"event": "renamed", "rename": {"from": "[claim] feat(calc): add the thing", "to": "feat(calc): add the thing"}}] + [{"event": "commented"} for _ in range(99)], open(d + "/timeline-1.json", "w"))
json.dump([{"event": "ready_for_review"}], open(d + "/timeline-2.json", "w"))
PYEOF9
expect_refused "a ready_for_review event on the second page of the timeline is found" "$d" "opened as a draft"

d=$(new_case draft-claim-clean-pages)
python3 -I - "$d" <<'PYEOF10'
import json, sys
d = sys.argv[1]
json.dump([{"event": "renamed", "rename": {"from": "[claim] feat(calc): add the thing", "to": "feat(calc): add the thing"}}] + [{"event": "commented"} for _ in range(99)], open(d + "/timeline-1.json", "w"))
json.dump([{"event": "commented"}], open(d + "/timeline-2.json", "w"))
PYEOF10
expect_merged "two pages of the timeline with no ready_for_review event merge" "$d"

d=$(new_case draft-claim-read-fails)
: >"$d/timeline-fails"
expect_refused "a timeline that cannot be read refuses; the PR is not judged a draft claim on a read that failed" "$d" "cannot read the timeline"
if ! has "$err" "opened as a draft"; then ok "an unreadable timeline gives the read reason and no draft reason"; else bad "an unreadable timeline gives the read reason and no draft reason" "$err"; fi

d=$(new_case draft-claim-bad-second-page)
python3 -I - "$d" <<'PYEOF11'
import json, sys
d = sys.argv[1]
json.dump([{"event": "renamed", "rename": {"from": "[claim] feat(calc): add the thing", "to": "feat(calc): add the thing"}}, {"event": "ready_for_review"}] + [{"event": "commented"} for _ in range(98)], open(d + "/timeline-1.json", "w"))
json.dump([1], open(d + "/timeline-2.json", "w"))
PYEOF11
expect_refused "a ready_for_review event is reported although a later page cannot be read" "$d" "opened as a draft"
if has "$err" "cannot read the rename events"; then ok "and the unreadable page is reported with it"; else bad "and the unreadable page is reported with it" "$err"; fi

d=$(new_case draft-claim-and-not-claimed)
set_timeline "$d" 1 ready_for_review "" ""
run_helper "$d"
if [ "$rc" = 1 ] && has "$err" "opened as a draft" && has "$err" "never started with [claim]"; then ok "the draft reason and the claim-title reason are given together"; else bad "the draft reason and the claim-title reason are given together (exit $rc)" "$err"; fi

d=$(edition_case draft-claim-edition)
set_timeline "$d" 1 ready_for_review "" ""
expect_merged "a Rules edition PR with a ready_for_review event is not refused for it (it is no claim)" "$d"

# ---------- PBI-1.92 (b): every verdict holds a threat model (P-3 § 3 (1)) ----------

d=$(new_case gate-earlier-no-threat)
set_files "$d" src/main.ts
set_comments "$d" "$(verdict_body "${HEAD_SHA:0:7}" 'Crog review: CHANGES NEEDED' yes yes no)" '2026-12-07T10:01:00Z' "$GOOD_VERDICT" "$AFTER_CI"
expect_refused "an earlier verdict without a threat model is refused although the latest has one" "$d" "threat model"

d=$(new_case gate-earlier-no-threat-count)
set_files "$d" src/main.ts
set_comments "$d" "$(verdict_body "${HEAD_SHA:0:7}" 'Crog review: CHANGES NEEDED' yes yes no)" '2026-12-07T10:01:00Z' "$GOOD_VERDICT" "$AFTER_CI"
run_helper "$d"
if [ "$(error_lines)" = 1 ]; then ok "one earlier verdict without a threat model is one reason"; else bad "one earlier verdict without a threat model is one reason (error lines $(error_lines))" "$err"; fi

d=$(new_case gate-latest-no-threat-once)
set_files "$d" src/main.ts
set_comments "$d" "$(verdict_body "${HEAD_SHA:0:7}" 'Crog review: APPROVE' yes yes no)" "$AFTER_CI"
run_helper "$d"
if [ "$(error_lines)" = 1 ]; then ok "a latest verdict without a threat model is one reason, not two"; else bad "a latest verdict without a threat model is one reason, not two (error lines $(error_lines))" "$err"; fi

d=$(new_case threat-records-earlier)
set_files "$d" docs/BACKLOG.md
set_comments "$d" "$(verdict_body "${HEAD_SHA:0:7}" 'Crog review: CHANGES NEEDED' yes yes no)" '2026-12-07T10:01:00Z' "$GOOD_VERDICT" "$AFTER_CI"
expect_refused "on a records PR an earlier verdict without a threat model is refused" "$d" "threat model"

d=$(new_case threat-records-only)
set_files "$d" docs/BACKLOG.md
set_comments "$d" "$(verdict_body "${HEAD_SHA:0:7}" 'Crog review: APPROVE' yes yes no)" "$AFTER_CI"
expect_refused "on a records PR a verdict without a threat model is refused" "$d" "threat model"

d=$(edition_case threat-edition)
set_comments "$d" "$(verdict_body "${HEAD_SHA:0:7}" 'Crog review: APPROVE' yes yes no)" "$AFTER_CI"
expect_refused "on an edition PR a verdict without a threat model is refused" "$d" "threat model"

d=$(new_case threat-records-good)
set_files "$d" docs/BACKLOG.md
set_comments "$d" "$GOOD_VERDICT" "$AFTER_CI"
expect_merged "on a records PR a verdict with a threat model merges" "$d"

d=$(new_case gate-all-threat)
set_files "$d" src/main.ts
set_comments "$d" "$(verdict_body "${HEAD_SHA:0:7}" 'Crog review: CHANGES NEEDED' yes yes yes)" '2026-12-07T10:01:00Z' "$(verdict_body "${HEAD_SHA:0:7}" 'Crog review: CHANGES NEEDED' yes yes yes)" '2026-12-07T10:02:00Z' "$GOOD_VERDICT" "$AFTER_CI"
expect_merged "verdicts that all hold a threat model merge" "$d"

# ---------- PBI-1.92 (c): the author's comments name the session (P-2 § 4 (5)) ----------

d=$(new_case author-comment-none)
set_comments_by "$d" 'Merging now.' '2026-12-07T10:20:00Z' author-a
expect_refused "a comment of the author's account with no session link and ID is refused" "$d" "comment"

d=$(new_case author-comment-no-id)
set_comments_by "$d" "A note. Session $LINK." '2026-12-07T10:20:00Z' author-a
expect_refused "a comment of the author's account with no session ID is refused" "$d" "session ID"

d=$(new_case author-comment-no-link)
set_comments_by "$d" "A note. Session ID $DEFAULT_SID." '2026-12-07T10:20:00Z' author-a
expect_refused "a comment of the author's account with no session link is refused" "$d" "session link"

d=$(new_case author-comment-both)
set_comments_by "$d" "A note. Session $LINK, session ID $DEFAULT_SID." '2026-12-07T10:20:00Z' author-a
expect_merged "a comment of the author's account with the link and the ID merges" "$d"

d=$(new_case other-account-comment)
set_comments_by "$d" 'Looks fine to me.' '2026-12-07T10:20:00Z' someone-else
expect_merged "a comment of another account is not asked for a session name" "$d"

d=$(new_case author-comment-no-user)
set_comments "$d" 'A comment with no account.' '2026-12-07T10:20:00Z'
expect_merged "a comment with no account is not asked for a session name" "$d"

d=$(new_case author-comment-gated)
set_files "$d" src/main.ts
set_comments_by "$d" "$GOOD_VERDICT" "$AFTER_CI" author-a "A thanks with no session." '2026-12-07T10:20:00Z' author-a
expect_refused "on a PR that needs a verdict the author's bare comment is refused too" "$d" "comment"

d=$(new_case comments-unreadable-records)
: >"$d/comments-fails"
expect_refused "the comments of a records PR are read, and a failed read refuses" "$d" "cannot read the comments"

d=$(new_case author-unknown)
jq 'del(.user)' "$d/pr.json" >"$d/pr.tmp" && mv "$d/pr.tmp" "$d/pr.json"
expect_refused "a PR object with no author refuses: the comments cannot be judged" "$d" "account that opened"

# ---------- PBI-1.92 (d): STATUS.md "Last update" is not older than the claim (P-9 § 6 (4)) ----------

d=$(new_case status-same-day)
set_files "$d" STATUS.md
set_status "$d" 'Last update: 2026-12-07'
expect_merged "STATUS.md with the date of the claim as its Last update merges" "$d"

d=$(new_case status-later)
set_files "$d" STATUS.md
set_status "$d" 'Last update: 2026-12-09'
expect_merged "STATUS.md with a later Last update merges" "$d"

d=$(new_case status-stale)
set_files "$d" STATUS.md
set_status "$d" 'Last update: 2026-12-06'
expect_refused "STATUS.md with a Last update before the day of the claim is refused" "$d" "Last update"

d=$(new_case status-not-changed)
set_files "$d" docs/BACKLOG.md
set_status "$d" 'Last update: 2026-01-01'
expect_merged "an old Last update does not matter when the PR does not change STATUS.md" "$d"

d=$(new_case status-in-folder)
set_files "$d" memory/STATUS.md
set_status "$d" 'Last update: 2026-01-01'
: >"$d/status-fails"
expect_merged "a STATUS.md in a folder is not the status file: a stale date there does not refuse" "$d"
if ! has "$(cat "$d/calls.log" 2>/dev/null)" "contents/STATUS.md"; then ok "a STATUS.md in a folder is not read"; else bad "a STATUS.md in a folder is not read"; fi

d=$(new_case status-no-line)
set_files "$d" STATUS.md
set_status "$d" 'Updated: 2026-12-07'
expect_refused "STATUS.md with no Last update line is refused" "$d" "Last update"

d=$(new_case status-bad-date)
set_files "$d" STATUS.md
set_status "$d" 'Last update: yesterday'
expect_refused "STATUS.md with a Last update that is not a date is refused" "$d" "Last update"

d=$(new_case status-unreadable)
set_files "$d" STATUS.md
: >"$d/status-fails"
expect_refused "STATUS.md that cannot be read refuses" "$d" "cannot read STATUS.md"

d=$(new_case status-no-commit-date)
set_files "$d" STATUS.md
set_status "$d" 'Last update: 2026-12-07'
printf '[{"sha":"c000001111111111111111111111111111111111","parents":[{"sha":"dddddddddddddddddddddddddddddddddddddddd"}],"commit":{"message":"x","committer":{}}}]\n' >"$d/commits-1.json"
expect_refused "STATUS.md is not judged when no commit has a date, and the merge is refused" "$d" "Last update of STATUS.md cannot be checked"

d=$(new_case comments-not-judged)
printf '[1]\n' >"$d/comments-1.json"
expect_refused "comments of an unexpected shape are refused, not passed" "$d" "cannot judge the comments"

d=$(new_case status-renamed-away)
printf '[{"filename":"memory/status.md","previous_filename":"STATUS.md"}]\n' >"$d/files-1.json"
: >"$d/status-fails"
expect_refused "a rename of STATUS.md is a change of it (the file is read at the head and is not there)" "$d" "cannot read STATUS.md"

# ---------- F27 (PBI-1.103): a done entry that the Next step of STATUS.md still names is refused (P-9 § 6 (4)) ----------

# f27_case <name> <Next step text> <ID>...: a PR that adds a DONE entry to docs/BACKLOG-DONE.md for
# each ID, and a STATUS.md at its head whose Next step is the text
f27_case() {
  local c next="$2"
  c=$(new_case "$1")
  shift 2
  set_done_files "$c" "$(done_patch "$@")"
  set_status_text "$c" "$(status_with_next "$next")"
  echo "$c"
}

# the Next step of STATUS.md as it stood when #608 marked PBI-1.73 and PBI-1.79 to PBI-1.89 done
read -r -d '' NEXT_STEP_608 <<'TEXT'
PBI-1.73 and PBI-1.79 to PBI-1.84 in [`docs/BACKLOG.md`](https://github.com/factoincognito/ai-project-template-v2/blob/main/docs/BACKLOG.md), due 2026-12-28: the conditions of the conditional accept after the incremental audit of 2026-12-18. PBI-1.90, the port of acuteping's merge script and PR description check (product office PO-226), is done ([#567](https://github.com/factoincognito/ai-project-template-v2/pull/567)): a merge here goes through `.github/scripts/merge-pr.sh` (`RULES.md` L § 14). PBI-1.92, the checks for the findings the script did not yet prevent, is done ([#571](https://github.com/factoincognito/ai-project-template-v2/pull/571)): the script refuses a force-pushed head, a verdict without a threat model, a bare comment of the author's account and a stale "Last update", and `tools/merge-main.sh` updates a branch with the trailers (`RULES.md` L § 14 (4)). PBI-1.91, the PR template that ships with a bootstrapped project, is done ([#574](https://github.com/factoincognito/ai-project-template-v2/pull/574)): it has the parts the description check demands.
TEXT

d=$(f27_case f27-single "PBI-1.73 in docs/BACKLOG.md, due 2026-12-28." PBI-1.73)
expect_refused "a PR that adds a DONE entry whose ID the Next step names is refused" "$d" "still names"
if has "$err" "Process P-9 § 6 (4)" && has "$err" "PBI-1.73" && has "$err" "docs/BACKLOG-DONE.md" && has "$err" "Next step"; then
  ok "the reason names Process P-9 § 6 (4), the ID, the file and the Next step"
else
  bad "the reason names Process P-9 § 6 (4), the ID, the file and the Next step" "$err"
fi
if [ "$(error_lines)" = 1 ]; then ok "one stale Next step is one reason"; else bad "one stale Next step is one reason (error lines $(error_lines))" "$err"; fi

d=$(f27_case f27-in-range "PBI-1.79 to PBI-1.84 in docs/BACKLOG.md." PBI-1.82)
expect_refused "an ID inside a range of the Next step is named by it" "$d" "PBI-1.82"

d=$(f27_case f27-608 "$NEXT_STEP_608" PBI-1.73 PBI-1.79 PBI-1.80 PBI-1.81 PBI-1.82 PBI-1.83 PBI-1.84 PBI-1.85 PBI-1.86 PBI-1.87 PBI-1.88 PBI-1.89)
expect_refused "the Next step of #608 against the 12 entries it marked done is refused (it was not)" "$d" "still names"
all_named=1
for i in PBI-1.73 PBI-1.79 PBI-1.80 PBI-1.81 PBI-1.82 PBI-1.83 PBI-1.84; do has "$err" "$i" || all_named=0; done
if [ "$all_named" = 1 ] && ! has "$err" "PBI-1.85" && ! has "$err" "PBI-1.89" && [ "$(error_lines)" = 1 ]; then
  ok "#608: the one reason lists the 7 IDs the Next step names (the single and the range) and not the 5 it does not"
else
  bad "#608: the one reason lists the 7 IDs the Next step names (the single and the range) and not the 5 it does not" "$err"
fi

d=$(f27_case f27-other-ids "PBI-1.100 to PBI-1.104 in docs/BACKLOG.md, due 2026-12-28." PBI-1.73 PBI-1.79 PBI-1.89)
expect_merged "a Next step that names other IDs does not refuse the entries the PR marks done" "$d"

d=$(f27_case f27-other-sections "PBI-1.100 in docs/BACKLOG.md." PBI-1.73 PBI-1.74 PBI-1.76)
expect_merged "an ID named only in Phase, Current focus or Blockers is not named by the Next step" "$d"

d=$(f27_case f27-last-section "PBI-1.73 is next." PBI-1.73)
set_status_text "$d" $'# Status\n\nLast update: 2026-12-07\n\n## Blockers\nNone.\n\n## Next step\nPBI-1.73 is next.'
expect_refused "a Next step that is the last section, with no newline at the end of the file, is read to the end" "$d" "PBI-1.73"

d=$(f27_case f27-subheading "x" PBI-1.73)
set_status_text "$d" $'# Status\n\n## Next step\nSee below.\n\n### Detail\nPBI-1.73 first.\n\n## Blockers\nNone.\n'
expect_refused "a sub-heading (###) does not end the Next step" "$d" "PBI-1.73"

d=$(f27_case f27-crlf "x" PBI-1.73)
set_status_text "$d" "$(status_with_next 'PBI-1.73 is next.' | sed 's/$/\r/')"
expect_refused "a STATUS.md with CR LF line ends has its Next step read" "$d" "PBI-1.73"

d=$(f27_case f27-heading-trailing-space "x" PBI-1.73)
set_status_text "$d" $'# Status\n\n## Next step  \nPBI-1.73 is next.\n\n## Blockers\nNone.\n'
expect_refused "a Next step heading with trailing spaces is the heading" "$d" "PBI-1.73"

d=$(f27_case f27-no-section "x" PBI-1.73)
set_status_text "$d" $'# Status\n\n## Phase\nPBI-1.73 is under way.\n\n## Blockers\nNone.\n'
expect_merged "a STATUS.md with no Next step section does not refuse" "$d"

d=$(f27_case f27-empty-status "x" PBI-1.73)
set_status_text "$d" ''
expect_merged "an empty STATUS.md has no Next step section and does not refuse" "$d"

d=$(f27_case f27-status-missing "PBI-1.73 is next." PBI-1.73)
: >"$d/status-fails"
expect_merged "a head with no STATUS.md (404) is not refused: the rule does not apply" "$d"

d=$(f27_case f27-status-unreadable "PBI-1.73 is next." PBI-1.73)
: >"$d/status-error"
expect_refused "a STATUS.md that cannot be read (HTTP 500) refuses" "$d" "cannot read STATUS.md"
if has "$err" "Process P-9 § 6 (4)" && [ "$(error_lines)" = 1 ]; then ok "the unreadable STATUS.md gives one reason and names Process P-9 § 6 (4)"; else bad "the unreadable STATUS.md gives one reason and names Process P-9 § 6 (4)" "$err"; fi

d=$(f27_case f27-status-no-content "PBI-1.73 is next." PBI-1.73)
printf '{"encoding":"none","content":""}\n' >"$d/status-contents.json"
expect_refused "a STATUS.md that the API gives with no content (a file over 1 MB) refuses" "$d" "cannot read STATUS.md"

d=$(f27_case f27-status-not-json "PBI-1.73 is next." PBI-1.73)
printf 'this is not json\n' >"$d/status-contents.json"
expect_refused "an answer for STATUS.md that is not JSON refuses" "$d" "cannot read STATUS.md"

# a PR that adds no DONE entry is not affected, and STATUS.md is not read for it

d=$(new_case f27-no-files)
set_status_text "$d" "$(status_with_next 'PBI-1.73 is next.')"
expect_merged "a PR that changes no file is not affected" "$d"
if ! has "$(cat "$d/calls.log")" "contents/STATUS.md"; then ok "STATUS.md is not read for a PR that changes no file"; else bad "STATUS.md is not read for a PR that changes no file"; fi

d=$(new_case f27-done-no-entry)
set_done_files "$d" $'@@ -3,2 +3,2 @@\n-Entries of the first phase.\n+Entries of phase 1.\n # Backlog, done'
set_status_text "$d" "$(status_with_next 'PBI-1.1 is next.')"
expect_merged "a PR that changes docs/BACKLOG-DONE.md and adds no entry is not affected" "$d"
if ! has "$(cat "$d/calls.log")" "contents/STATUS.md"; then ok "STATUS.md is not read for a PR that adds no DONE entry"; else bad "STATUS.md is not read for a PR that adds no DONE entry"; fi

d=$(new_case f27-done-removed)
set_done_files "$d" $'@@ -9,3 +9,2 @@\n ## Findings\n-- **[DONE] PBI-1.73** (2026-12-20) — a title\n - **[DONE] PBI-1.1** — old'
set_status_text "$d" "$(status_with_next 'PBI-1.73 is next.')"
expect_merged "a PR that removes a DONE entry adds none" "$d"

d=$(new_case f27-not-done-line)
set_done_files "$d" $'@@ -9,3 +9,7 @@\n ## Findings\n+## Phase PBI-1.73\n+### PBI-1.73\n+- **[NEXT] PBI-1.73** — still open\n+- **[BLOCKED] PBI-1.73** — blocked\n+  - **[DONE] PBI-1.73** — an indented line is detail, not an entry\n+Some text: - **[DONE] PBI-1.73** — in a sentence\n+  **[DONE] PBI-1.73**\n - **[DONE] PBI-1.1** — old'
set_status_text "$d" "$(status_with_next 'PBI-1.73 is next.')"
expect_merged "added lines that are not a [DONE] entry line (headings, other markers, indented, in a sentence) do not count" "$d"

d=$(new_case f27-changed-old-entry)
set_done_files "$d" $'@@ -9,3 +9,3 @@\n ## Findings\n-- **[DONE] PBI-1.73** (2026-12-01) — an old title\n+- **[DONE] PBI-1.73** (2026-12-01, PR #5) — an old title, with its PR\n - **[DONE] PBI-1.1** — old'
set_status_text "$d" "$(status_with_next 'PBI-1.73 is next.')"
expect_merged "a changed line of an old entry (removed and added with the same ID) is not an added entry" "$d"

d=$(new_case f27-moved-entry)
set_done_files "$d" $'@@ -9,2 +9,1 @@\n ## Findings\n-- **[DONE] PBI-1.73** (2026-12-01) — a title\n@@ -40,1 +39,2 @@\n ## Another section\n+- **[DONE] PBI-1.73** (2026-12-01) — a title'
set_status_text "$d" "$(status_with_next 'PBI-1.73 is next.')"
expect_merged "an entry moved inside the file (removed in one hunk, added in another) is not an added entry" "$d"

d=$(new_case f27-changed-and-new)
set_done_files "$d" $'@@ -9,3 +9,4 @@\n ## Findings\n-- **[DONE] PBI-1.73** (2026-12-01) — an old title\n+- **[DONE] PBI-1.73** (2026-12-01, PR #5) — an old title\n+- **[DONE] PBI-1.74** (2026-12-20) — a new entry'
set_status_text "$d" "$(status_with_next 'PBI-1.73 and PBI-1.74 are next.')"
expect_refused "next to a changed old entry, a new entry is still judged" "$d" "PBI-1.74"
if ! has "$err" "PBI-1.73"; then ok "the changed old entry is not named in the reason"; else bad "the changed old entry is not named in the reason" "$err"; fi

d=$(f27_case f27-one-reason-many-ids "PBI-1.73, PBI-1.80 and PBI-1.90 are next." PBI-1.90 PBI-1.80 PBI-1.73 PBI-1.73)
expect_refused "several IDs named are one reason" "$d" "PBI-1.90, PBI-1.80, PBI-1.73"
if [ "$(error_lines)" = 1 ] && [ "$(grep -o 'PBI-1.73' <<<"$err" | wc -l | tr -d '[:space:]')" = 1 ]; then
  ok "the IDs are listed in the order of the patch, each once, in one reason"
else
  bad "the IDs are listed in the order of the patch, each once, in one reason" "$err"
fi

d=$(f27_case f27-other-file-name "PBI-1.73 is next." PBI-1.73)
printf '[{"filename":"memory/docs/BACKLOG-DONE.md","status":"modified"},{"filename":"memory/docs/BACKLOG-DONE.md.orig","status":"modified"}]\n' >"$d/files-1.json"
expect_merged "only docs/BACKLOG-DONE.md is the done file: another path, with or without a patch, is not judged" "$d"
if ! has "$(cat "$d/calls.log")" "contents/STATUS.md"; then ok "STATUS.md is not read for another path"; else bad "STATUS.md is not read for another path"; fi

# the edges of the ranges and of the IDs, one case for each line: <Next step text>|<IDs added>|<refused or merged>|<what it shows>
n=0
while IFS='|' read -r next added want what; do
  n=$((n + 1))
  read -ra ids <<<"$added"
  d=$(f27_case "f27-edge-$n" "$next" "${ids[@]}")
  if [ "$want" = refused ]; then
    expect_refused "$what" "$d" "still names"
  else
    expect_merged "$what" "$d"
  fi
done <<'EDGES'
PBI-1.9 to PBI-1.11|PBI-1.10|refused|a range is read by number: PBI-1.10 is inside PBI-1.9 to PBI-1.11
PBI-1.9 to PBI-1.11|PBI-1.9|refused|the first end of a range is named
PBI-1.9 to PBI-1.11|PBI-1.11|refused|the last end of a range is named
PBI-1.9 to PBI-1.11|PBI-1.12|merged|the ID after a range is not named
PBI-1.9 to PBI-1.11|PBI-1.8|merged|the ID before a range is not named
PBI-1.9 to PBI-1.11|PBI-1.1|merged|PBI-1.1 is not inside PBI-1.9 to PBI-1.11 although it starts PBI-1.11
PBI-1.5 to PBI-1.5|PBI-1.5|refused|a range with equal ends names its ID
PBI-1.5 to PBI-1.5|PBI-1.6|merged|a range with equal ends names nothing else
PBI-1.84 to PBI-1.79|PBI-1.80|merged|a range with reversed ends is not expanded: an ID between them is not named
PBI-1.84 to PBI-1.79|PBI-1.79|refused|a range with reversed ends names its first ID
PBI-1.84 to PBI-1.79|PBI-1.84|refused|a range with reversed ends names its second ID
PBI-1.9 to PBI-2.11|PBI-1.10|merged|a range across two phases is not expanded: PBI-1.10 is not named
PBI-1.9 to PBI-2.11|PBI-2.10|merged|a range across two phases is not expanded: PBI-2.10 is not named
PBI-1.9 to PBI-2.11|PBI-1.9|refused|a range across two phases names its first ID
PBI-1.9 to PBI-2.11|PBI-2.11|refused|a range across two phases names its second ID
PBI-1.79 to PBI-1.x|PBI-1.80|merged|a range with a non-numeric end is read as one ID: PBI-1.80 is not named
PBI-1.79 to PBI-1.x|PBI-1.79|refused|a range with a non-numeric end names its first ID
PBI-1.730 is next|PBI-1.73|merged|PBI-1.730 does not name PBI-1.73
PBI-1.7 is next|PBI-1.73|merged|PBI-1.7 does not name PBI-1.73
see PBI-1.73.|PBI-1.73|refused|an ID at the end of a sentence is named
PBI-1.1 to PBI-1.99999999999999999999|PBI-1.5|refused|a range with a huge end names an ID inside it (and is not expanded)
PBI-1.1 to PBI-1.3 and PBI-1.7 to PBI-1.9|PBI-1.5|merged|an ID in the gap between two ranges is not named
PBI-1.1 to PBI-1.3 and PBI-1.7 to PBI-1.9|PBI-1.8|refused|an ID in the second of two ranges is named
PBI-1.73,PBI-1.80,PBI-1.90|PBI-1.80|refused|IDs separated by commas are read one by one
[PBI-1.73](https://example.com/PBI-1.73)|PBI-1.73|refused|an ID in a link is named
PBI-P.1 is next|PBI-P.1|refused|an ID of a phase that is not a number is named
PBI-P.1 is next|PBI-1.1|merged|PBI-P.1 does not name PBI-1.1
EDGES

# a range is the same range whatever whitespace joins its words: a line end, two spaces or a tab (a
# Next step is prose that a session wraps); for each form an ID between the ends is named, one
# outside is not
n=0
for form in 'wrapped and indented|PBI-1.79 to\n  PBI-1.84' 'wrapped before "to"|PBI-1.79\nto PBI-1.84' 'wrapped after "to"|PBI-1.79 to\nPBI-1.84' 'wrapped on both sides of "to"|PBI-1.79\nto\nPBI-1.84' 'two spaces|PBI-1.79  to  PBI-1.84' 'a tab|PBI-1.79\tto\tPBI-1.84' 'CR LF|PBI-1.79 to\r\nPBI-1.84'; do
  n=$((n + 1))
  what="${form%%|*}"
  text="$(printf '%b are open.' "${form#*|}")"
  d=$(f27_case "f27-ws-in-$n" "$text" PBI-1.80)
  expect_refused "a range $what names the ID between its ends" "$d" "PBI-1.80"
  d=$(f27_case "f27-ws-out-$n" "$text" PBI-1.85)
  expect_merged "a range $what does not name an ID outside it" "$d"
done

# the patch of docs/BACKLOG-DONE.md is read from the list of files, all pages, and a patch that is left out refuses

d=$(f27_case f27-no-patch "PBI-1.100 is next." PBI-1.73)
printf '[{"filename":"docs/BACKLOG-DONE.md","status":"modified","additions":900,"deletions":3,"changes":903}]\n' >"$d/files-1.json"
expect_refused "docs/BACKLOG-DONE.md with no patch (GitHub leaves it out of a large file) refuses, also when the Next step names nothing of it" "$d" "cannot be read"
if has "$err" "Process P-9 § 6 (4)" && has "$err" "patch" && [ "$(error_lines)" = 1 ]; then ok "the reason names the patch and Process P-9 § 6 (4)"; else bad "the reason names the patch and Process P-9 § 6 (4)" "$err"; fi

d=$(f27_case f27-patch-null "PBI-1.100 is next." PBI-1.73)
printf '[{"filename":"docs/BACKLOG-DONE.md","status":"modified","patch":null}]\n' >"$d/files-1.json"
expect_refused "docs/BACKLOG-DONE.md with a patch that is null refuses" "$d" "cannot be read"

d=$(f27_case f27-patch-number "PBI-1.100 is next." PBI-1.73)
printf '[{"filename":"docs/BACKLOG-DONE.md","status":"modified","patch":5}]\n' >"$d/files-1.json"
expect_refused "docs/BACKLOG-DONE.md with a patch that is not a string refuses" "$d" "cannot be read"

d=$(f27_case f27-patch-empty-string "PBI-1.73 is next." PBI-1.73)
printf '[{"filename":"docs/BACKLOG-DONE.md","status":"modified","patch":""}]\n' >"$d/files-1.json"
expect_merged "an empty patch string is a patch that adds nothing" "$d"

d=$(f27_case f27-no-patch-no-status "PBI-1.100 is next." PBI-1.73)
printf '[{"filename":"docs/BACKLOG-DONE.md","status":"modified"}]\n' >"$d/files-1.json"
: >"$d/status-fails"
expect_refused "a missing patch refuses also when STATUS.md is not at the head" "$d" "cannot be read"

d=$(f27_case f27-page-2 "PBI-1.73 is next." PBI-1.73)
jq -nc '[range(0; 100) | {filename: ("memory/note-\(.).md")}]' >"$d/files-1.json"
jq -nc --arg p "$(done_patch PBI-1.73)" '[{filename:"docs/BACKLOG-DONE.md",status:"modified",patch:$p}]' >"$d/files-2.json"
expect_refused "docs/BACKLOG-DONE.md on the second page of the files is found" "$d" "PBI-1.73"

d=$(f27_case f27-page-2-unreadable "PBI-1.73 is next." PBI-1.73)
jq -nc '[range(0; 100) | {filename: ("memory/note-\(.).md")}]' >"$d/files-1.json"
: >"$d/files-fails-2"
expect_refused "a second page of the files that cannot be read refuses with the read reason" "$d" "cannot read the files of PR #7 (page 2)"
if ! has "$err" "still names"; then ok "an unreadable list of files gives no second, misleading reason"; else bad "an unreadable list of files gives no second, misleading reason" "$err"; fi

d=$(f27_case f27-files-unreadable "PBI-1.73 is next." PBI-1.73)
: >"$d/files-fails"
expect_refused "a list of files that cannot be read refuses" "$d" "cannot read the files"

# a PR that changes STATUS.md too: the file is read once, and the two rules are separate

# set_files_both <dir>: the PR changes STATUS.md and adds a DONE entry for PBI-1.73
set_files_both() {
  jq -n --arg p "$(done_patch PBI-1.73)" '[{filename:"STATUS.md",status:"modified"},{filename:"docs/BACKLOG-DONE.md",status:"modified",patch:$p}]' >"$1/files-1.json"
}

d=$(f27_case f27-status-changed-fixed "PBI-1.100 is next." PBI-1.73)
set_files_both "$d"
expect_merged "a PR that marks an entry done and fixes the Next step in STATUS.md merges" "$d"
if [ "$(grep -c 'contents/STATUS.md' "$d/calls.log")" = 1 ]; then ok "STATUS.md is read once for both rules"; else bad "STATUS.md is read once for both rules" "$(cat "$d/calls.log")"; fi

d=$(f27_case f27-status-changed-stale "PBI-1.73 is next." PBI-1.73)
set_files_both "$d"
expect_refused "a PR that changes STATUS.md and leaves the Next step naming the entry is refused" "$d" "still names"
if [ "$(error_lines)" = 1 ] && ! has "$err" "Last update"; then ok "the Last update rule and this rule are separate: a good Last update gives no reason"; else bad "the Last update rule and this rule are separate: a good Last update gives no reason" "$err"; fi

d=$(f27_case f27-both-rules "PBI-1.73 is next." PBI-1.73)
set_files_both "$d"
set_status_text "$d" $'# Status\n\nLast update: 2026-12-06\n\n## Next step\nPBI-1.73 is next.\n'
expect_refused "a stale Last update and a stale Next step are two reasons" "$d" "still names"
if [ "$(error_lines)" = 2 ] && has "$err" "Last update"; then ok "both reasons are given"; else bad "both reasons are given (error lines $(error_lines))" "$err"; fi

d=$(f27_case f27-status-changed-unreadable "PBI-1.73 is next." PBI-1.73)
set_files_both "$d"
: >"$d/status-error"
expect_refused "a PR that changes STATUS.md that cannot be read refuses" "$d" "cannot read STATUS.md"
if [ "$(error_lines)" = 1 ]; then ok "one unreadable STATUS.md is one reason, not one for each rule"; else bad "one unreadable STATUS.md is one reason, not one for each rule (error lines $(error_lines))" "$err"; fi

d=$(f27_case f27-status-changed-missing "PBI-1.73 is next." PBI-1.73)
set_files_both "$d"
: >"$d/status-fails"
expect_refused "a PR that changes STATUS.md that is not at the head is still refused by the Last update rule" "$d" "cannot read STATUS.md"

# ---------- F26 (PBI-1.102): a conflict merge that the PR does not state is refused (P-2 § 7 (3)) ----------

MERGE_SHORT='f0000aa'
MERGE_FULL='f0000aa111111111111111111111111111111111'
MERGE2_FULL='f0000bb222222222222222222222222222222222'

# conflict_case <name> <path>...: a PR whose second commit is a merge of main that resolved conflicts
# in the paths, as its message lists them; the description states nothing yet
conflict_case() {
  local c
  c=$(new_case "$1")
  shift
  printf '[%s,%s]\n' "$(commit_obj c000001111111111111111111111111111111111 "$(good_commit_msg)")" \
    "$(merge_commit_obj "$MERGE_FULL" "$(conflict_msg "$@")")" >"$c/commits-1.json"
  echo "$c"
}

# set_body <dir> <text>: the description of the PR is the good one and then the text
set_body() {
  jq --arg b "$GOOD_BODY"$'\n\n'"$2" '.body = $b' "$1/pr.json" >"$1/pr.tmp" && mv "$1/pr.tmp" "$1/pr.json"
}

d=$(conflict_case conflict-unstated CHANGELOG.md docs/BACKLOG.md)
expect_refused "a PR with a conflict merge that neither the description nor a comment states is refused" "$d" "resolved conflicts"
if has "$err" "Process P-2 § 7 (3)" && has "$err" "$MERGE_SHORT" && has "$err" "CHANGELOG.md" && has "$err" "docs/BACKLOG.md"; then
  ok "the reason names Process P-2 § 7 (3), the merge commit by its short SHA and the files"
else
  bad "the reason names Process P-2 § 7 (3), the merge commit by its short SHA and the files" "$err"
fi
if [ "$(error_lines)" = 1 ]; then ok "one conflict merge not stated is one reason"; else bad "one conflict merge not stated is one reason (error lines $(error_lines))" "$err"; fi

d=$(conflict_case conflict-in-description CHANGELOG.md docs/BACKLOG.md)
set_body "$d" 'The merge of main had conflicts in CHANGELOG.md and docs/BACKLOG.md; both sides are kept.'
expect_merged "a PR whose description states the conflict merge, the word and every file, merges" "$d"

d=$(conflict_case conflict-in-author-comment CHANGELOG.md)
set_comments_by "$d" "Merged main: one conflict, in CHANGELOG.md. Session $LINK, session ID $DEFAULT_SID." '2026-12-07T10:20:00Z' author-a
expect_merged "a PR whose author's comment states the conflict merge merges" "$d"

d=$(conflict_case conflict-other-account CHANGELOG.md)
set_comments_by "$d" 'The merge had a conflict in CHANGELOG.md.' '2026-12-07T10:20:00Z' someone-else
expect_refused "a comment of another account does not state the conflict merge" "$d" "resolved conflicts"

d=$(conflict_case conflict-case-insensitive CHANGELOG.md)
set_body "$d" 'The merge of main hit CONFLICTS in CHANGELOG.md.'
expect_merged "the word is found in any letter case and inside a longer word" "$d"

d=$(conflict_case conflict-missing-file CHANGELOG.md docs/BACKLOG.md)
set_body "$d" 'The merge of main had a conflict in CHANGELOG.md.'
expect_refused "a text with the word that misses a listed file is refused" "$d" "docs/BACKLOG.md"
if has "$err" "Process P-2 § 7 (3)" && has "$err" "$MERGE_SHORT"; then ok "the reason names Process P-2 § 7 (3) and the merge commit"; else bad "the reason names Process P-2 § 7 (3) and the merge commit" "$err"; fi
if ! has "$err" "CHANGELOG.md"; then ok "the reason does not name the file that the text does name"; else bad "the reason does not name the file that the text does name" "$err"; fi

d=$(conflict_case conflict-no-word CHANGELOG.md)
set_body "$d" 'The merge of main touched CHANGELOG.md and I fixed it.'
expect_refused "a text that names the file but not the word is refused" "$d" 'holds the word "conflict"'

d=$(conflict_case conflict-two-texts CHANGELOG.md docs/BACKLOG.md)
set_body "$d" 'The merge of main had a conflict in CHANGELOG.md.'
set_comments_by "$d" "Also docs/BACKLOG.md was in conflict. Session $LINK, session ID $DEFAULT_SID." '2026-12-07T10:20:00Z' author-a
expect_refused "the word and every file must stand in the same text: two texts that share them do not state it" "$d" "no single text"

d=$(conflict_case conflict-word-and-file-apart CHANGELOG.md)
set_body "$d" 'The merge of main had a conflict.'
set_comments_by "$d" "The file was CHANGELOG.md. Session $LINK, session ID $DEFAULT_SID." '2026-12-07T10:20:00Z' author-a
expect_refused "the word in the description and the file in a comment do not state it" "$d" "no single text"

d=$(conflict_case conflict-special-paths 'docs/my notes (v2) [draft].md' 'src/a+b$c.ts' "dir/it's here.txt")
set_body "$d" 'Conflicts in `docs/my notes (v2) [draft].md`, `src/a+b$c.ts` and `dir/it'"'"'s here.txt`.'
expect_merged "paths with spaces, brackets, a dollar sign and a quote are found as written" "$d"

d=$(conflict_case conflict-special-paths-missing 'docs/my notes (v2) [draft].md' 'src/a+b$c.ts')
set_body "$d" 'Conflict in `docs/my notes (v2) [draft].md`.'
expect_refused "a path with special characters that no text names is refused and named as written" "$d" 'src/a+b$c.ts'

d=$(conflict_case conflict-regex-dot docs/a.b.md)
set_body "$d" 'The merge had a conflict in docs/aXb.md.'
expect_refused "a dot in a path is a dot and not any character" "$d" "docs/a.b.md"

d=$(conflict_case conflict-regex-star 'src/*.ts')
set_body "$d" 'The merge had a conflict in src/main.ts.'
expect_refused "a star in a path is a star and not a pattern" "$d" 'src/*.ts'

d=$(conflict_case conflict-longer-path-names-nothing CHANGELOG.md)
set_body "$d" 'The merge had a conflict in docs/CHANGELOG.md.'
expect_refused "a path inside a longer path does not name the shorter one" "$d" "CHANGELOG.md"

d=$(conflict_case conflict-longer-name docs/BACKLOG.md)
set_body "$d" 'The merge had a conflict in docs/BACKLOG-DONE.md.'
expect_refused "a path that is the start of another file's name does not name that file" "$d" "docs/BACKLOG.md"

d=$(conflict_case conflict-extension-continues docs/BACKLOG.md)
set_body "$d" 'The merge had a conflict in docs/BACKLOG.md.orig.'
expect_refused "a path followed by a dot and more name is another file" "$d" "docs/BACKLOG.md"

d=$(conflict_case conflict-punctuation CHANGELOG.md docs/BACKLOG.md)
set_body "$d" 'Conflicts in (CHANGELOG.md), docs/BACKLOG.md. Both sides kept.'
expect_merged "a path in brackets, and one before a full stop, is named" "$d"

d=$(conflict_case conflict-crlf CHANGELOG.md docs/BACKLOG.md)
printf '[%s,%s]\n' "$(commit_obj c000001111111111111111111111111111111111 "$(good_commit_msg)")" \
  "$(merge_commit_obj "$MERGE_FULL" "$(conflict_msg CHANGELOG.md docs/BACKLOG.md | while IFS= read -r line; do printf '%s\r\n' "$line"; done)")" >"$d/commits-1.json"
set_body "$d" 'Conflicts in CHANGELOG.md and docs/BACKLOG.md.'
expect_merged "a message with CR LF line ends whose files the description states merges" "$d"

d=$(conflict_case conflict-crlf-unstated CHANGELOG.md docs/BACKLOG.md)
printf '[%s,%s]\n' "$(commit_obj c000001111111111111111111111111111111111 "$(good_commit_msg)")" \
  "$(merge_commit_obj "$MERGE_FULL" "$(conflict_msg CHANGELOG.md docs/BACKLOG.md | while IFS= read -r line; do printf '%s\r\n' "$line"; done)")" >"$d/commits-1.json"
expect_refused "a CR LF conflict merge that no text states is refused, not left unjudged" "$d" "resolved conflicts"
if has "$err" "CHANGELOG.md" && has "$err" "docs/BACKLOG.md" && ! has "$err" $'\r'; then
  ok "the reason names both files and holds no carriage return (the lines are read without it)"
else
  bad "the reason names both files and holds no carriage return (the lines are read without it)" "$(printf '%s' "$err" | od -c | head -20)"
fi

d=$(conflict_case conflict-later-page CHANGELOG.md)
page_commits "$d" 1 100 1
printf '[%s]\n' "$(merge_commit_obj "$MERGE_FULL" "$(conflict_msg CHANGELOG.md)")" >"$d/commits-2.json"
set_commit_count "$d" 101
jq -n '[range(0;100) | {name:(if . == 0 then "build" else "job" + tostring end),status:"completed",conclusion:"success"}] | {total_count:101,check_runs:.}' >"$d/checks-1.json"
jq -n '{total_count:101,check_runs:[{name:"bootstrapper-test",status:"completed",conclusion:"success"},{name:"description",status:"completed",conclusion:"success"}]}' >"$d/checks-2.json"
expect_refused "a conflict merge on the second page of the commits is found" "$d" "resolved conflicts"
if has "$err" "$MERGE_SHORT" && has "$err" "Process P-2 § 7 (3)"; then ok "and the reason names it"; else bad "and the reason names it" "$err"; fi
set_body "$d" 'A conflict in CHANGELOG.md.'
rm -f "$d/put.args"
expect_merged "a conflict merge on the second page that the description states merges" "$d"

d=$(conflict_case conflict-two-one-stated CHANGELOG.md)
printf '[%s,%s,%s]\n' "$(commit_obj c000001111111111111111111111111111111111 "$(good_commit_msg)")" \
  "$(merge_commit_obj "$MERGE_FULL" "$(conflict_msg CHANGELOG.md)")" \
  "$(merge_commit_obj "$MERGE2_FULL" "$(conflict_msg docs/BACKLOG.md)")" >"$d/commits-1.json"
set_commit_count "$d" 3
set_body "$d" 'The first merge of main had a conflict in CHANGELOG.md.'
expect_refused "two conflict merges, one stated and one not: the unstated one is refused" "$d" "f0000bb"
if [ "$(error_lines)" = 1 ] && has "$err" "docs/BACKLOG.md" && ! has "$err" "$MERGE_SHORT"; then
  ok "only the merge that is not stated is named, in one reason"
else
  bad "only the merge that is not stated is named, in one reason (error lines $(error_lines))" "$err"
fi

d=$(conflict_case conflict-two-both-unstated CHANGELOG.md)
printf '[%s,%s,%s]\n' "$(commit_obj c000001111111111111111111111111111111111 "$(good_commit_msg)")" \
  "$(merge_commit_obj "$MERGE_FULL" "$(conflict_msg CHANGELOG.md)")" \
  "$(merge_commit_obj "$MERGE2_FULL" "$(conflict_msg docs/BACKLOG.md)")" >"$d/commits-1.json"
set_commit_count "$d" 3
run_helper "$d"
if [ "$rc" = 1 ] && [ "$(error_lines)" = 2 ] && has "$err" "f0000aa" && has "$err" "f0000bb"; then ok "two conflict merges that are not stated are two reasons"; else bad "two conflict merges that are not stated are two reasons (exit $rc, error lines $(error_lines))" "$err"; fi

d=$(conflict_case conflict-two-stated-by-one-text CHANGELOG.md)
printf '[%s,%s,%s]\n' "$(commit_obj c000001111111111111111111111111111111111 "$(good_commit_msg)")" \
  "$(merge_commit_obj "$MERGE_FULL" "$(conflict_msg CHANGELOG.md)")" \
  "$(merge_commit_obj "$MERGE2_FULL" "$(conflict_msg CHANGELOG.md docs/BACKLOG.md)")" >"$d/commits-1.json"
set_commit_count "$d" 3
set_body "$d" 'Both merges of main had conflicts, in CHANGELOG.md and docs/BACKLOG.md.'
expect_merged "one text that states both conflict merges is enough" "$d"

d=$(conflict_case conflict-no-list)
printf '[%s,%s]\n' "$(commit_obj c000001111111111111111111111111111111111 "$(good_commit_msg)")" \
  "$(merge_commit_obj "$MERGE_FULL" "$(printf 'Merge origin/main into ci/the-thing\n\nClaude-Session: %s\nSession-ID: %s\n' "$LINK" "$DEFAULT_SID")")" >"$d/commits-1.json"
expect_merged "a merge commit with no list of conflicts is not judged" "$d"

d=$(conflict_case conflict-list-without-hash)
printf '[%s,%s]\n' "$(commit_obj c000001111111111111111111111111111111111 "$(good_commit_msg)")" \
  "$(merge_commit_obj "$MERGE_FULL" "$(printf 'Merge origin/main into ci/the-thing\n\nClaude-Session: %s\nSession-ID: %s\n\nConflicts:\n\tCHANGELOG.md\n' "$LINK" "$DEFAULT_SID")")" >"$d/commits-1.json"
expect_merged "a block of conflicts without the comment mark is not judged (the API cannot show a hand-made list)" "$d"

d=$(conflict_case conflict-empty-list)
printf '[%s,%s]\n' "$(commit_obj c000001111111111111111111111111111111111 "$(good_commit_msg)")" \
  "$(merge_commit_obj "$MERGE_FULL" "$(conflict_msg)")" >"$d/commits-1.json"
expect_merged "a '# Conflicts:' line with no file under it is not judged" "$d"

d=$(conflict_case conflict-list-ends-at-blank-line CHANGELOG.md)
printf '[%s,%s]\n' "$(commit_obj c000001111111111111111111111111111111111 "$(good_commit_msg)")" \
  "$(merge_commit_obj "$MERGE_FULL" "$(
    conflict_msg CHANGELOG.md
    printf '\n#\tdocs/BACKLOG.md\n'
  )")" >"$d/commits-1.json"
set_body "$d" 'A conflict in CHANGELOG.md.'
expect_merged "the list ends at the first line that is not '#', a tab and a path" "$d"

d=$(conflict_case conflict-not-a-merge CHANGELOG.md)
printf '[%s,%s]\n' "$(commit_obj c000001111111111111111111111111111111111 "$(good_commit_msg)")" \
  "$(commit_obj c000002222222222222222222222222222222222 "$(conflict_msg CHANGELOG.md)")" >"$d/commits-1.json"
expect_merged "a commit with one parent is not a merge, whatever its message holds" "$d"

d=$(new_case conflict-no-merge-commit)
expect_merged "a PR with no merge commit is not affected" "$d"

d=$(conflict_case conflict-three-parents CHANGELOG.md)
jq -c '.[1].parents += [{sha:"eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"}]' "$d/commits-1.json" >"$d/commits.tmp" && mv "$d/commits.tmp" "$d/commits-1.json"
expect_refused "a merge commit with three parents is a merge too" "$d" "resolved conflicts"

d=$(conflict_case conflict-commits-unreadable CHANGELOG.md)
: >"$d/commits-fails"
expect_refused "a commit list that cannot be read refuses" "$d" "cannot read the commits"
if ! has "$err" "resolved conflicts"; then ok "an unreadable commit list gives the read reason and no conflict reason"; else bad "an unreadable commit list gives the read reason and no conflict reason" "$err"; fi

d=$(conflict_case conflict-commits-page-2-unreadable CHANGELOG.md)
page_commits "$d" 1 99 1
jq -c --argjson m "$(merge_commit_obj "$MERGE_FULL" "$(conflict_msg CHANGELOG.md)")" '. + [$m]' "$d/commits-1.json" >"$d/commits-1.new" && mv "$d/commits-1.new" "$d/commits-1.json"
set_commit_count "$d" 101
: >"$d/commits-fails-2"
expect_refused "a commit list whose page 2 cannot be read refuses with the read reason" "$d" "cannot read the commits of PR #7 (page 2)"
if [ "$(jq 'length' "$d/commits-1.json")" = 100 ] && ! has "$err" "resolved conflicts"; then
  ok "an unstated conflict merge on page 1 is not judged when a later page cannot be read (no second, misleading reason)"
else
  bad "an unstated conflict merge on page 1 is not judged when a later page cannot be read (no second, misleading reason)" "$err"
fi

d=$(conflict_case conflict-comments-unreadable CHANGELOG.md)
: >"$d/comments-fails"
expect_refused "comments that cannot be read refuse" "$d" "cannot read the comments"
if ! has "$err" "resolved conflicts"; then ok "unreadable comments give the read reason and no conflict reason"; else bad "unreadable comments give the read reason and no conflict reason" "$err"; fi

d=$(conflict_case conflict-parents-missing CHANGELOG.md)
printf '[%s,{"sha":"c000002222222222222222222222222222222222","commit":{"message":"x","committer":{"date":"2026-12-07T12:00:00Z"}}}]\n' "$(commit_obj c000001111111111111111111111111111111111 "$(good_commit_msg)")" >"$d/commits-1.json"
expect_refused "a commit with no list of parents is refused, not taken for an ordinary commit" "$d" "cannot judge the merge commits"

d=$(conflict_case conflict-parents-not-array CHANGELOG.md)
printf '[%s,{"sha":"c000002222222222222222222222222222222222","parents":"x","commit":{"message":"x","committer":{"date":"2026-12-07T12:00:00Z"}}}]\n' "$(commit_obj c000001111111111111111111111111111111111 "$(good_commit_msg)")" >"$d/commits-1.json"
expect_refused "a commit whose parents are not a list is refused" "$d" "cannot judge the merge commits"

d=$(conflict_case conflict-message-not-string CHANGELOG.md)
printf '[%s,{"sha":"c000002222222222222222222222222222222222","parents":[{"sha":"a"},{"sha":"b"}],"commit":{"message":5,"committer":{"date":"2026-12-07T12:00:00Z"}}}]\n' "$(commit_obj c000001111111111111111111111111111111111 "$(good_commit_msg)")" >"$d/commits-1.json"
expect_refused "a merge commit whose message is not a string is refused" "$d" "cannot judge the merge commits"

d=$(conflict_case conflict-sha-not-string CHANGELOG.md)
jq -c '.[1].sha = 5' "$d/commits-1.json" >"$d/commits.tmp" && mv "$d/commits.tmp" "$d/commits-1.json"
expect_refused "a rule that fails to run on a merge commit refuses, with jq's own words, and never passes" "$d" "cannot judge the merge commits"
if has "$err" "Cannot index"; then ok "the reason of a rule that failed to run holds the error of jq"; else bad "the reason of a rule that failed to run holds the error of jq" "$err"; fi

d=$(conflict_case conflict-comment-body-not-string CHANGELOG.md)
printf '[{"body":7,"created_at":"2026-12-07T10:20:00Z","user":{"login":"author-a"},"author_association":"MEMBER"}]\n' >"$d/comments-1.json"
expect_refused "a comment of the author with a body that is not a string does not state it, and the PR is refused" "$d" "resolved conflicts"

d=$(conflict_case conflict-author-comment-later-page CHANGELOG.md)
python3 -I - "$d" "$LINK" "$DEFAULT_SID" <<'PYEOF12'
import json, sys
d, link, sid = sys.argv[1:4]
other = {"body": "noise", "created_at": "2026-12-07T10:00:00Z", "user": {"login": "someone"}, "author_association": "MEMBER"}
json.dump([other] * 100, open(d + "/comments-1.json", "w"))
json.dump([{"body": "Conflict in CHANGELOG.md. Session %s, session ID %s." % (link, sid), "created_at": "2026-12-07T10:20:00Z", "user": {"login": "author-a"}, "author_association": "MEMBER"}], open(d + "/comments-2.json", "w"))
PYEOF12
expect_merged "a comment of the author on the second page of the comments states it" "$d"

d=$(conflict_case conflict-with-gated-files CHANGELOG.md)
set_files "$d" src/main.ts
set_comments "$d" "$GOOD_VERDICT" "$AFTER_CI"
expect_refused "a PR that has a verdict is refused all the same for an unstated conflict merge" "$d" "resolved conflicts"

d=$(edition_case conflict-edition)
printf '[%s,%s]\n' "$(commit_obj c000001111111111111111111111111111111111 "$(good_commit_msg)")" \
  "$(merge_commit_obj "$MERGE_FULL" "$(conflict_msg bootstrap/stubs/rules/RULES.md)")" >"$d/commits-1.json"
expect_refused "a Rules edition PR is not exempt from the rule: an unstated conflict merge is refused" "$d" "resolved conflicts"

d=$(conflict_case conflict-dry-run CHANGELOG.md)
expect_refused "--dry-run refuses an unstated conflict merge too" "$d" "resolved conflicts" --dry-run

d=$(conflict_case conflict-with-other-reasons CHANGELOG.md)
set_pr "$d" open true "$GOOD_TITLE" "$GOOD_BODY"
run_helper "$d"
if [ "$rc" = 1 ] && has "$err" "is a draft" && has "$err" "resolved conflicts"; then ok "the conflict reason is given together with the other reasons"; else bad "the conflict reason is given together with the other reasons (exit $rc)" "$err"; fi

# ---------- PBI-1.93 (a): --check, the rules of a merge with no merge ----------

# run_check <dir> [helper args...]: runs the helper as `--check 7`, with no session link, no message
# file and no session ID in the environment; sets out, err, rc
run_check() {
  local d="$1"
  shift
  out=$(cd "$d" && env -u CLAUDE_CODE_SESSION_ID FAKE_DIR="$d" FAKE_MERGE_SHA="$MERGE_SHA" PATH="$tmp/fakebin:$PATH" \
    bash "$HELPER" --check 7 "$@" 2>"$d/stderr")
  rc=$?
  err=$(cat "$d/stderr")
}

# expect_check <name> <dir> <exit code> <state> <phrase of the error output, or ""> [helper args...]:
# the exit code and the state (the first word of the one line on stdout) are the wanted ones, nothing
# was merged, and the phrase is in the output on stderr
expect_check() {
  local name="$1" d="$2" want_rc="$3" want_state="$4" phrase="$5" state lines
  shift 5
  run_check "$d" "$@"
  state="${out%% *}"
  lines=$(printf '%s\n' "$out" | wc -l | tr -d '[:space:]')
  if [ "$rc" = "$want_rc" ] && [ "$state" = "$want_state" ] && [ "$lines" = 1 ] && [ ! -e "$d/put.args" ] && { [ -z "$phrase" ] || has "$err" "$phrase"; }; then
    ok "$name"
  else
    bad "$name (exit $rc, wanted $want_rc; state '$state', wanted $want_state; stdout lines $lines; PUT recorded: $([ -e "$d/put.args" ] && echo yes || echo no); error output must contain: $phrase)" "$out"$'\n'"$err"
  fi
}

# run_raw <dir> <helper args...>: runs the helper with the arguments as given, the session ID set
run_raw() {
  local d="$1"
  shift
  out=$(cd "$d" && env FAKE_DIR="$d" FAKE_MERGE_SHA="$MERGE_SHA" PATH="$tmp/fakebin:$PATH" CLAUDE_CODE_SESSION_ID="$DEFAULT_SID" \
    bash "$HELPER" "$@" 2>"$d/stderr")
  rc=$?
  err=$(cat "$d/stderr")
}

# expect_check_usage <name> <dir> <helper args...>: exit 2, a usage error that names --check, no call to GitHub
expect_check_usage() {
  local name="$1" d="$2"
  shift 2
  run_raw "$d" "$@"
  if [ "$rc" = 2 ] && has "$err" "--check" && has "$err" "usage:" && [ ! -e "$d/calls.log" ]; then
    ok "$name"
  else
    bad "$name (exit $rc, wanted 2; no call to GitHub: $([ -e "$d/calls.log" ] && echo no || echo yes))" "$err"
  fi
}

# add_run <dir> <name> <status> <conclusion ('' for none)> <completed_at ('' for none)>: one more check run on the head
add_run() {
  jq --arg n "$2" --arg s "$3" --arg c "$4" --arg t "$5" \
    '.check_runs += [{name:$n,status:$s,conclusion:(if $c == "" then null else $c end),completed_at:(if $t == "" then null else $t end)}] | .total_count += 1' \
    "$1/checks-1.json" >"$1/checks.tmp" && mv "$1/checks.tmp" "$1/checks-1.json"
}

# gated_case <name>: a PR that changes code and has a good verdict after the last check run
gated_case() {
  local g
  g=$(new_case "$1")
  set_files "$g" src/main.ts
  set_comments "$g" "$GOOD_VERDICT" "$AFTER_CI"
  echo "$g"
}

d=$(new_case check-good)
expect_check "--check of a good PR: exit 0, state success, nothing merged, and no session link, message file or session ID needed" "$d" 0 success ""
read -r st sha desc <<<"$out"
if [ "$sha" = "$HEAD_SHA" ] && [ -n "$desc" ] && [ "${#desc}" -le 140 ]; then ok "the line on stdout is the state, the head SHA and a description of at most 140 characters"; else bad "the line on stdout is the state, the head SHA and a description of at most 140 characters" "$out"; fi
calls=$(cat "$d/calls.log")
if has "$calls" "repos/factoincognito/ai-project-template-v2/pulls/7" && ! has "$calls" "/merge"; then ok "--check reads the PR of its value and makes no merge call"; else bad "--check reads the PR of its value and makes no merge call" "$calls"; fi

d=$(new_case check-repo)
run_check "$d" --repo other/thing
if [ "$rc" = 0 ] && has "$(cat "$d/calls.log")" "repos/other/thing/pulls/7" && ! has "$(cat "$d/calls.log")" "factoincognito"; then ok "--repo is taken with --check"; else bad "--repo is taken with --check (exit $rc)" "$err"; fi

# every rule of the merge that is not left out refuses here too

d=$(new_case check-closed)
set_pr "$d" closed false "$GOOD_TITLE" "$GOOD_BODY"
expect_check "--check refuses a PR that is not open" "$d" 1 failure "is not open"

d=$(new_case check-draft)
set_pr "$d" open true "$GOOD_TITLE" "$GOOD_BODY"
expect_check "--check refuses a draft PR" "$d" 1 failure "is a draft"

d=$(new_case check-claim-title)
set_pr "$d" open false "[claim] $GOOD_TITLE" "$GOOD_BODY"
expect_check "--check refuses a title that starts with [claim]" "$d" 1 failure "starts with [claim]"

d=$(new_case check-title)
set_pr "$d" open false 'wip(calc): add the thing' "$GOOD_BODY"
expect_check "--check refuses a title of the wrong form" "$d" 1 failure "title does not read"

d=$(new_case check-desc-link)
set_pr "$d" open false "$GOOD_TITLE" "Adds the thing. Session ID $DEFAULT_SID."
expect_check "--check refuses a description with no session link" "$d" 1 failure "no session link"

d=$(new_case check-desc-id)
set_pr "$d" open false "$GOOD_TITLE" "Adds the thing. Session $LINK."
expect_check "--check refuses a description with no session ID" "$d" 1 failure "no session ID"

d=$(new_case check-branch)
jq '.head.ref = "my-branch"' "$d/pr.json" >"$d/pr.tmp" && mv "$d/pr.tmp" "$d/pr.json"
expect_check "--check refuses a branch that is not <type>/<short-description>" "$d" 1 failure "branch of PR #7"

d=$(new_case check-commit-trailers)
printf '[%s,%s]\n' "$(commit_obj c000001111111111111111111111111111111111 'feat(calc): bare')" "$(commit_obj c000002222222222222222222222222222222222 'feat(calc): bare too')" >"$d/commits-1.json"
expect_check "--check refuses commits with no Session-ID: trailer" "$d" 1 failure "Session-ID: trailer"

d=$(new_case check-first-commit-files)
jq -n '{files:[{filename:"src/main.ts"}]}' >"$d/commit-c000001111111111111111111111111111111111.json"
expect_check "--check refuses a PR whose first commit holds files" "$d" 1 failure "holds 1 file"

d=$(new_case check-never-claimed)
printf '[]\n' >"$d/timeline-1.json"
expect_check "--check refuses a PR whose title never started with [claim]" "$d" 1 failure "never started with [claim]"

d=$(new_case check-force-push)
set_timeline "$d" 1 renamed "[claim] $GOOD_TITLE" "$GOOD_TITLE" head_ref_force_pushed "" ""
expect_check "--check refuses a force-pushed head" "$d" 1 failure "force-pushed"

d=$(new_case check-draft-claim)
set_timeline "$d" 1 renamed "[claim] $GOOD_TITLE" "$GOOD_TITLE" ready_for_review "" ""
expect_check "--check refuses a PR that was opened as a draft (a ready_for_review event)" "$d" 1 failure "opened as a draft"
read -r st sha desc <<<"$out"
if [[ "$desc" == "1 reason: "*"opened as a draft"* ]]; then ok "the lock description holds the draft reason"; else bad "the lock description holds the draft reason" "$out"; fi

d=$(new_case check-draft-claim-convert-only)
set_timeline "$d" 1 renamed "[claim] $GOOD_TITLE" "$GOOD_TITLE" convert_to_draft "" ""
expect_check "--check passes a PR with a convert_to_draft event and no ready_for_review event" "$d" 0 success ""

d=$(edition_case check-draft-claim-edition)
set_timeline "$d" 1 ready_for_review "" ""
expect_check "--check does not refuse a Rules edition PR for a ready_for_review event" "$d" 0 success ""

d=$(new_case check-draft-claim-read-fails)
: >"$d/timeline-fails"
expect_check "--check refuses when the timeline cannot be read" "$d" 1 failure "cannot read the timeline"

d=$(conflict_case check-conflict-unstated CHANGELOG.md docs/BACKLOG.md)
expect_check "--check refuses a conflict merge that the PR does not state" "$d" 1 failure "resolved conflicts"
read -r st sha desc <<<"$out"
if [[ "$desc" == "1 reason: merge commit $MERGE_SHORT"*"resolved conflicts"* ]]; then ok "the lock description holds the conflict reason"; else bad "the lock description holds the conflict reason" "$out"; fi

d=$(conflict_case check-conflict-stated CHANGELOG.md docs/BACKLOG.md)
set_body "$d" 'The merge of main had conflicts in CHANGELOG.md and docs/BACKLOG.md.'
expect_check "--check passes a conflict merge that the description states" "$d" 0 success ""

d=$(conflict_case check-conflict-stated-by-comment CHANGELOG.md)
set_comments_by "$d" "Conflict in CHANGELOG.md. Session $LINK, session ID $DEFAULT_SID." '2026-12-07T10:20:00Z' author-a
expect_check "--check passes a conflict merge that a comment of the author states" "$d" 0 success ""

d=$(conflict_case check-conflict-missing-file CHANGELOG.md docs/BACKLOG.md)
set_body "$d" 'The merge of main had a conflict in CHANGELOG.md.'
expect_check "--check refuses a text that misses a listed file and names it" "$d" 1 failure "docs/BACKLOG.md"

d=$(conflict_case check-conflict-commits-unreadable CHANGELOG.md)
: >"$d/commits-fails"
expect_check "--check refuses when the commits cannot be read" "$d" 1 failure "cannot read the commits"

d=$(new_case check-changelog)
set_changelog "$d" 1 2 3 4 5
expect_check "--check refuses a changelog that lacks an earlier merged PR" "$d" 1 failure "#6"

d=$(new_case check-status-stale)
set_files "$d" STATUS.md
set_status "$d" 'Last update: 2026-12-06'
expect_check "--check refuses a STATUS.md with a stale Last update" "$d" 1 failure "Last update"

d=$(f27_case check-f27-stale "PBI-1.79 to PBI-1.84 in docs/BACKLOG.md." PBI-1.73 PBI-1.82)
expect_check "--check refuses a done entry that the Next step still names" "$d" 1 failure "still names"
read -r st sha desc <<<"$out"
if [[ "$desc" == "1 reason: the Next step of STATUS.md still names PBI-1.82"* ]]; then ok "the lock description holds the Next step reason"; else bad "the lock description holds the Next step reason" "$out"; fi

d=$(f27_case check-f27-clean "PBI-1.100 in docs/BACKLOG.md." PBI-1.73 PBI-1.82)
expect_check "--check passes a done entry that the Next step does not name" "$d" 0 success ""

d=$(f27_case check-f27-no-patch "PBI-1.100 in docs/BACKLOG.md." PBI-1.73)
printf '[{"filename":"docs/BACKLOG-DONE.md","status":"modified"}]\n' >"$d/files-1.json"
expect_check "--check refuses a docs/BACKLOG-DONE.md whose patch is left out" "$d" 1 failure "cannot be read"

d=$(f27_case check-f27-status-unreadable "PBI-1.73 is next." PBI-1.73)
: >"$d/status-error"
expect_check "--check refuses a STATUS.md that cannot be read when an entry is marked done" "$d" 1 failure "cannot read STATUS.md"

d=$(f27_case check-f27-status-missing "PBI-1.73 is next." PBI-1.73)
: >"$d/status-fails"
expect_check "--check does not refuse a head with no STATUS.md" "$d" 0 success ""

d=$(new_case check-author-comment)
set_comments_by "$d" 'Merging now.' '2026-12-07T10:20:00Z' author-a
expect_check "--check refuses a bare comment of the author's account" "$d" 1 failure "session link"

d=$(new_case check-gate-no-verdict)
set_files "$d" src/main.ts
expect_check "--check refuses a PR that needs a review and has no verdict" "$d" 1 failure "no Crog review: comment"

d=$(new_case check-gate-other-head)
set_files "$d" src/main.ts
set_comments "$d" "$(verdict_body abcdef0 'Crog review: APPROVE' yes yes yes)" "$AFTER_CI"
expect_check "--check refuses a verdict that names another head" "$d" 1 failure "does not name the head"

d=$(new_case check-gate-no-threat)
set_files "$d" src/main.ts
set_comments "$d" "$(verdict_body "${HEAD_SHA:0:7}" 'Crog review: APPROVE' yes yes no)" "$AFTER_CI"
expect_check "--check refuses a verdict with no threat model" "$d" 1 failure "threat model"

d=$(new_case check-gate-before-ci)
set_files "$d" src/main.ts
set_comments "$d" "$GOOD_VERDICT" '2026-12-07T09:59:00Z'
expect_check "--check refuses a verdict posted before the last check run finished" "$d" 1 failure "not after the last check run"

d=$(gated_case check-gate-good)
expect_check "--check passes a PR that needs a review and has a good verdict" "$d" 0 success ""

for assoc in NONE CONTRIBUTOR FIRST_TIME_CONTRIBUTOR; do
  d=$(new_case "check-gate-assoc-$assoc")
  set_files "$d" src/main.ts
  set_comments_assoc "$d" "$GOOD_VERDICT" "$AFTER_CI" "$assoc"
  expect_check "--check does not count a verdict of an account with the association $assoc" "$d" 1 failure "no Crog review: comment"
done

d=$(new_case check-gate-assoc-stranger-no-threat)
set_files "$d" src/main.ts
set_comments_assoc "$d" "Crog review: APPROVE" '2026-12-07T09:00:00Z' NONE "$GOOD_VERDICT" "$AFTER_CI" MEMBER
expect_check "--check ignores a stranger's Crog review: comment with no threat model" "$d" 0 success ""

d=$(new_case check-gate-assoc-stranger-ungated)
set_comments_assoc "$d" "Crog review: APPROVE" '2026-12-07T09:00:00Z' NONE
expect_check "--check ignores a stranger's Crog review: comment on a PR that needs no review" "$d" 0 success ""

d=$(new_case check-pr-unreadable)
: >"$d/pr-fails"
expect_check "--check refuses a PR that cannot be read, and has no head to name" "$d" 1 failure "cannot read PR #7"
if [ "$(awk '{print $2}' <<<"$out")" = "-" ]; then ok "a PR that cannot be read has '-' for its head on stdout"; else bad "a PR that cannot be read has '-' for its head on stdout" "$out"; fi

d=$(new_case check-checks-unreadable)
: >"$d/checks-fails"
expect_check "--check refuses when the check runs of the head cannot be read" "$d" 1 failure "cannot read the check runs"

# what it leaves out: the rules about the session link, the message file and the session ID. It does
# not leave out the rule on the check runs of the head (PBI-1.95): `description` and the `pack-*`
# runs are not required checks of main, so the lock judges them as the merge does.

# runs_case <id> <description> <exit code> <state> <phrase of the error output, or ""> <merge: refused|merged> <set_checks arguments after the file and the total...>:
# a PR with a good verdict whose head has exactly these check runs (the `description` run is added
# green unless it is named or NO_DESCRIPTION_RUN=1 is set). --check gives the wanted exit code and
# state, and the merge of the same PR is refused or merges as the last word says, so that the two
# cannot differ on a check run.
runs_case() {
  local id="$1" name="$2" want_rc="$3" want_state="$4" phrase="$5" merge="$6" g
  shift 6
  g=$(gated_case "runs-$id")
  set_checks "$g/checks-1.json" "$(($# / 3))" "$@"
  expect_check "--check, check runs of the head: $name" "$g" "$want_rc" "$want_state" "$phrase"
  run_helper "$g"
  if [ "$merge" = refused ] && [ "$rc" = 1 ] && [ ! -e "$g/put.args" ]; then
    ok "the merge agrees: refused ($name)"
  elif [ "$merge" = merged ] && [ "$rc" = 0 ] && [ -e "$g/put.args" ]; then
    ok "the merge agrees: merged ($name)"
  else
    bad "the merge agrees: $merge ($name) (exit $rc; PUT recorded: $([ -e "$g/put.args" ] && echo yes || echo no))" "$err"
  fi
}

BS="build completed success bootstrapper-test completed success"
# shellcheck disable=SC2086 # $BS is three words each, on purpose
runs_case description-failed "description failed" 1 failure "not completed with the conclusion success" refused $BS description completed failure
# shellcheck disable=SC2086
runs_case description-cancelled "description cancelled" 1 failure "description (completed, cancelled)" refused $BS description completed cancelled
# shellcheck disable=SC2086
runs_case description-skipped "description skipped (a required check must be success)" 1 failure "description (completed, skipped)" refused $BS description completed skipped
# shellcheck disable=SC2086
runs_case description-running "description not completed" 3 pending "description (in_progress)" refused $BS description in_progress ''
# shellcheck disable=SC2086
NO_DESCRIPTION_RUN=1 runs_case description-missing "description has no run yet" 3 pending "description (no run yet)" refused $BS
# shellcheck disable=SC2086
runs_case pack-failed "a pack job failed" 1 failure "pack-web (completed, failure)" refused $BS pack-web completed failure
# shellcheck disable=SC2086
runs_case pack-cancelled "a pack job cancelled" 1 failure "pack-web (completed, cancelled)" refused $BS pack-web completed cancelled
# shellcheck disable=SC2086
runs_case pack-neutral "a pack job neutral" 1 failure "pack-web (completed, neutral)" refused $BS pack-web completed neutral
# PBI-1.97 (ii): a run that is completed but has a null conclusion is not a success; it is refused,
# and named as "no conclusion".
# shellcheck disable=SC2086
runs_case pack-no-conclusion "a pack job completed with no conclusion" 1 failure "pack-web (completed, no conclusion)" refused $BS pack-web completed ''
# shellcheck disable=SC2086
runs_case build-no-conclusion "a required check completed with no conclusion" 1 failure "build (completed, no conclusion)" refused build completed '' bootstrapper-test completed success
# shellcheck disable=SC2086
runs_case pack-skipped "a pack job skipped by design" 0 success "" merged $BS pack-web completed skipped
# shellcheck disable=SC2086
runs_case pack-green "a pack job green" 0 success "" merged $BS pack-web completed success
# shellcheck disable=SC2086
runs_case pack-running "a pack job not completed" 3 pending "pack-web (in_progress)" refused $BS pack-web in_progress ''
# shellcheck disable=SC2086
runs_case other-failed "a run of any other name failed" 1 failure "e2e (completed, failure)" refused $BS e2e completed failure
runs_case build-failed "required checks failed" 1 failure "build (completed, failure)" refused build completed failure bootstrapper-test completed failure
runs_case build-skipped "a required check skipped" 1 failure "build (completed, skipped)" refused build completed skipped bootstrapper-test completed success
# shellcheck disable=SC2086
runs_case reason-beats-pending "a failed run beats a run that is not completed" 1 failure "description (completed, failure)" refused $BS description completed failure pack-web in_progress ''
# shellcheck disable=SC2086
runs_case lock-left-out "failed and cancelled runs of the lock are left out" 0 success "" merged $BS lock-run completed failure lock completed cancelled

d=$(new_case check-no-runs)
set_checks "$d/checks-1.json" 0
expect_check "--check, check runs of the head: no run at all is pending, each required check named" "$d" 3 pending "build (no run yet)"
if has "$err" "bootstrapper-test (no run yet)" && has "$err" "description (no run yet)"; then ok "no run at all names all three required checks"; else bad "no run at all names all three required checks" "$err"; fi
run_helper "$d"
if [ "$rc" = 1 ] && [ ! -e "$d/put.args" ]; then ok "the merge agrees: refused (no run at all)"; else bad "the merge agrees: refused (no run at all)" "$err"; fi

d=$(gated_case check-required-missing-verdict-early)
NO_DESCRIPTION_RUN=1 set_checks "$d/checks-1.json" 2 build completed success bootstrapper-test completed success
set_comments "$d" "$GOOD_VERDICT" '2026-12-07T09:59:00Z'
expect_check "the time of the verdict is not judged while a required check has no run yet" "$d" 3 pending "description (no run yet)"
if [ "$(error_lines)" = 0 ]; then ok "a required check with no run yet is not a refusal: no error line"; else bad "a required check with no run yet is not a refusal: no error line" "$err"; fi

# what it prints

d=$(new_case check-desc-one)
set_pr "$d" closed false "$GOOD_TITLE" "$GOOD_BODY"
run_check "$d"
read -r st sha desc <<<"$out"
if [ "$st" = failure ] && [[ "$desc" == "1 reason: "* ]] && [ "$(error_lines)" = 1 ]; then ok "one reason: one error line, and '1 reason: ' with the reason as the description"; else bad "one reason: one error line, and '1 reason: ' with the reason as the description (error lines $(error_lines))" "$out"; fi

d=$(new_case check-desc-two)
set_pr "$d" open true 'wip(calc): add the thing' "$GOOD_BODY"
run_check "$d"
read -r st sha desc <<<"$out"
if [ "$rc" = 1 ] && [ "$(error_lines)" = 2 ] && [[ "$desc" == "2 reasons: "* ]]; then ok "two reasons: both are error lines, and the description counts them"; else bad "two reasons: both are error lines, and the description counts them (error lines $(error_lines))" "$out"; fi

d=$(new_case check-desc-long)
long=$(printf 'x%.0s' $(seq 1 300))
set_pr "$d" open false "wip(calc): $long" "$GOOD_BODY"
run_check "$d"
read -r st sha desc <<<"$out"
if [ "$st" = failure ] && [ "${#desc}" -le 140 ] && [[ "$desc" == *... ]]; then ok "a long reason is cut to 140 characters and ends in ..."; else bad "a long reason is cut to 140 characters and ends in ... (${#desc} characters)" "$out"; fi

d=$(new_case check-desc-multiline)
set_pr "$d" open false "$GOOD_TITLE" "Adds the thing."
run_check "$d"
if [ "$(printf '%s\n' "$out" | wc -l | tr -d '[:space:]')" = 1 ]; then ok "the description is one line"; else bad "the description is one line" "$out"; fi

# pending: a check run of the head, other than the lock, is not completed

d=$(gated_case check-pending)
set_checks "$d/checks-1.json" 2 build in_progress '' bootstrapper-test completed success
expect_check "--check says pending, exit 3, while a check run of the head is not completed" "$d" 3 pending "pending"
if [ "$(error_lines)" = 0 ]; then ok "pending is not a refusal: no error line"; else bad "pending is not a refusal: no error line" "$err"; fi

d=$(gated_case check-pending-queued)
set_checks "$d/checks-1.json" 2 build queued '' bootstrapper-test completed success
expect_check "a queued check run is pending too" "$d" 3 pending "pending"

d=$(gated_case check-pending-verdict-early)
set_comments "$d" "$GOOD_VERDICT" '2026-12-07T09:59:00Z'
set_checks "$d/checks-1.json" 2 build in_progress '' bootstrapper-test completed success
expect_check "the time of the verdict is not judged while a check run is not completed" "$d" 3 pending "pending"

d=$(new_case check-pending-records)
set_checks "$d/checks-1.json" 2 build in_progress '' bootstrapper-test completed success
expect_check "a PR that needs no review is pending while a check run is not completed" "$d" 3 pending "pending"

d=$(gated_case check-pending-and-reason)
set_pr "$d" open true "$GOOD_TITLE" "$GOOD_BODY"
set_checks "$d/checks-1.json" 2 build in_progress '' bootstrapper-test completed success
expect_check "a reason beats pending: the state is failure" "$d" 1 failure "is a draft"

d=$(gated_case check-lock-run-open)
add_run "$d" lock-run in_progress '' ''
add_run "$d" lock queued '' ''
expect_check "check runs of the lock that are not completed are left out: success" "$d" 0 success ""

d=$(gated_case check-lock-run-late)
add_run "$d" lock-run completed success '2026-12-07T10:30:00Z'
add_run "$d" lock completed success '2026-12-07T10:31:00Z'
expect_check "check runs of the lock that finish after the verdict are left out of its time rule" "$d" 0 success ""

d=$(gated_case check-other-run-late)
add_run "$d" pack-web completed success '2026-12-07T10:30:00Z'
expect_check "a check run of another name that finishes after the verdict still refuses" "$d" 1 failure "not after the last check run"

# the merge itself leaves the lock's own check runs out of its rules too

d=$(new_case merge-lock-run-failed)
add_run "$d" lock-run completed failure '2026-12-07T10:30:00Z'
expect_merged "a merge ignores a failed check run of the lock job (its verdict is the commit status)" "$d"

d=$(new_case merge-lock-cancelled)
add_run "$d" lock-run completed cancelled '2026-12-07T10:30:00Z'
add_run "$d" lock completed cancelled '2026-12-07T10:30:00Z'
expect_merged "a merge ignores cancelled check runs of the lock job" "$d"

d=$(gated_case merge-lock-run-late)
add_run "$d" lock-run completed success '2026-12-07T10:30:00Z'
expect_merged "a merge does not count the lock job's check run in the time of the verdict" "$d"

# usage errors: exit 2, before any call to GitHub

d=$(new_case check-usage-nan)
expect_check_usage "--check with a value that is not a number is a usage error" "$d" --check abc
d=$(new_case check-usage-novalue)
expect_check_usage "--check with no value is a usage error" "$d" --check
d=$(new_case check-usage-positional)
expect_check_usage "--check with a PR number of its own is a usage error" "$d" --check 7 8
d=$(new_case check-usage-positional-first)
expect_check_usage "a PR number before --check is a usage error" "$d" 8 --check 7
d=$(new_case check-usage-twice)
expect_check_usage "--check given twice is a usage error" "$d" --check 7 --check 8
d=$(new_case check-usage-link)
expect_check_usage "--check with --session-link is a usage error" "$d" --check 7 --session-link "$LINK"
d=$(new_case check-usage-message)
expect_check_usage "--check with --message-file is a usage error" "$d" --check 7 --message-file "$d/message.txt"
d=$(new_case check-usage-coauthor)
expect_check_usage "--check with --co-author is a usage error" "$d" --check 7 --co-author 'Some One <some@example.com>'
d=$(new_case check-usage-expect-head)
expect_check_usage "--check with --expect-head is a usage error" "$d" --check 7 --expect-head 1234567
d=$(new_case check-usage-dry-run)
expect_check_usage "--check with --dry-run is a usage error" "$d" --check 7 --dry-run

echo
echo "passed: $pass, failed: $failed"
[ "$failed" = 0 ]
