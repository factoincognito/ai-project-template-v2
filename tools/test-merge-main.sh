#!/usr/bin/env bash
# Tests of tools/merge-main.sh, in throw-away git repositories (a bare "origin" and a clone), with
# no network.
# Usage: test-merge-main.sh [path-to-script]
set -uo pipefail

SCRIPT_ARG="${1:-$(dirname "$0")/merge-main.sh}"
SCRIPT="$(cd "$(dirname "$SCRIPT_ARG")" 2>/dev/null && pwd)/$(basename "$SCRIPT_ARG")"

pass=0
failed=0
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

command -v git >/dev/null 2>&1 || {
  echo "git is needed to run these tests"
  exit 2
}
if [ ! -f "$SCRIPT" ]; then
  echo "note: script not found: $SCRIPT (every case will fail)"
fi

SID='11111111-2222-4333-8444-555555555555'
LINK='https://claude.ai/code/session_01TESTTESTTESTTEST'

# The throw-away repositories use their own identity and no global configuration.
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

ok() {
  echo "ok   $1"
  pass=$((pass + 1))
}
bad() {
  echo "FAIL $1"
  [ -z "${2:-}" ] || printf '%s\n' "$2" | sed 's/^/     | /' | head -12
  failed=$((failed + 1))
}
has() {
  case "$1" in
    *"$2"*) return 0 ;;
  esac
  return 1
}

# new_repo <name>: a bare origin with main (one commit) and a clone of it on the branch work/x, one
# commit ahead of main; sets $w to the clone. Main then gets a commit of its own in the origin.
new_repo() {
  local o="$tmp/$1-origin.git"
  w="$tmp/$1"
  git init -q --bare "$o"
  git clone -q "$o" "$w" 2>/dev/null
  (
    cd "$w" || exit 1
    git checkout -q -b main
    printf 'one\n' >a.txt
    git add a.txt
    git commit -q -m 'first'
    git push -q origin main
    git checkout -q -b work/x
    printf 'work\n' >b.txt
    git add b.txt
    git commit -q -m 'work'
    git push -q origin work/x
  )
}

# advance_main <dir> <file> <text>: a commit on main in the origin (made through a second clone)
advance_main() {
  local c
  c=$(mktemp -d "$tmp/adv-XXXXXX")
  git clone -q "$(git -C "$1" remote get-url origin)" "$c" 2>/dev/null
  (
    cd "$c" || exit 1
    git checkout -q main
    printf '%s\n' "$3" >"$2"
    git add "$2"
    git commit -q -m "main moves: $2"
    git push -q origin main
  )
}

# run_script <dir> <args...>: sets out, err, rc; CLAUDE_CODE_SESSION_ID is $SID unless SID is unset
run_script() {
  local d="$1"
  shift
  (cd "$d" && env -u CLAUDE_CODE_SESSION_ID ${SID:+CLAUDE_CODE_SESSION_ID="$SID"} bash "$SCRIPT" "$@" >/dev/null 2>"$tmp/stderr")
  rc=$?
  err=$(cat "$tmp/stderr")
}

# ---------- a merge that goes through ----------

new_repo basic
advance_main "$w" c.txt 'from main'
before=$(git -C "$w" rev-parse HEAD)
run_script "$w" --session-link "$LINK"
msg=$(git -C "$w" log -1 --format=%B)
if [ "$rc" = 0 ] && [ "$(git -C "$w" rev-list --parents -n 1 HEAD | wc -w)" = 3 ]; then ok "main is merged into the branch with a merge commit"; else bad "main is merged into the branch with a merge commit (exit $rc)" "$err"; fi
if has "$msg" "Claude-Session: $LINK" && has "$msg" "Session-ID: $SID"; then ok "the merge commit carries both trailers"; else bad "the merge commit carries both trailers" "$msg"; fi
if [ -f "$w/c.txt" ] && git -C "$w" merge-base --is-ancestor "$before" HEAD; then ok "the old head is an ancestor of the new one (a merge, not a rebase)"; else bad "the old head is an ancestor of the new one (a merge, not a rebase)"; fi
if [ "$(git -C "$w" rev-parse HEAD)" != "$(git -C "$w" rev-parse origin/work/x)" ]; then ok "nothing is pushed"; else bad "nothing is pushed"; fi
if ! git -C "$w" status --porcelain | grep -q .; then ok "the working tree is clean afterwards"; else bad "the working tree is clean afterwards" "$(git -C "$w" status --porcelain)"; fi
if has "$err" "git push"; then ok "it tells the session to push with a plain git push"; else bad "it tells the session to push with a plain git push" "$err"; fi

# ---------- nothing to merge ----------

new_repo uptodate
git -C "$w" merge -q main >/dev/null 2>&1
before=$(git -C "$w" rev-parse HEAD)
run_script "$w" --session-link "$LINK"
if [ "$rc" = 0 ] && [ "$(git -C "$w" rev-parse HEAD)" = "$before" ] && has "$err" "nothing to merge"; then ok "a branch that has everything of main gets no commit"; else bad "a branch that has everything of main gets no commit (exit $rc)" "$err"; fi

# ---------- conflicts ----------

new_repo conflict
printf 'branch side\n' >"$w/c.txt"
git -C "$w" add c.txt
git -C "$w" commit -q -m 'branch c'
advance_main "$w" c.txt 'main side'
run_script "$w" --session-link "$LINK"
if [ "$rc" = 3 ] && [ -e "$w/.git/MERGE_HEAD" ] && has "$err" "git commit --no-edit"; then ok "a conflict stops the merge open and exits 3"; else bad "a conflict stops the merge open and exits 3 (exit $rc)" "$err"; fi
if has "$err" "error: the PR must state the conflict and name the files (Process P-2 § 7 (3)): c.txt"; then ok "a conflict gives a line that says the PR must state it and names the file"; else bad "a conflict gives a line that says the PR must state it and names the file" "$err"; fi
if [ "$(printf '%s\n' "$err" | grep -c '^error:')" = 2 ]; then ok "the line comes with the line that says to resolve, two error lines in all"; else bad "the line comes with the line that says to resolve, two error lines in all" "$err"; fi
printf 'both\n' >"$w/c.txt"
git -C "$w" add c.txt
git -C "$w" commit -q --no-edit
msg=$(git -C "$w" log -1 --format=%B)
if has "$msg" "Claude-Session: $LINK" && has "$msg" "Session-ID: $SID"; then ok "the merge commit made after the conflicts were resolved carries both trailers"; else bad "the merge commit made after the conflicts were resolved carries both trailers" "$msg"; fi
if has "$msg" "# Conflicts:" && has "$msg" "$(printf '#\tc.txt')"; then ok "the merge commit holds the list of the files that were resolved, which the merge script reads"; else bad "the merge commit holds the list of the files that were resolved, which the merge script reads" "$msg"; fi

# several files, one with a space, and a file that merges cleanly: only the files in conflict are named
new_repo conflict-several
printf 'branch side\n' >"$w/c.txt"
printf 'branch side\n' >"$w/d.txt"
printf 'branch side\n' >"$w/my file.txt"
git -C "$w" add c.txt d.txt "my file.txt"
git -C "$w" commit -q -m 'branch files'
advance_main "$w" c.txt 'main side'
advance_main "$w" d.txt 'main side'
advance_main "$w" 'my file.txt' 'main side'
advance_main "$w" clean.txt 'main only'
run_script "$w" --session-link "$LINK"
if [ "$rc" = 3 ] && has "$err" "name the files (Process P-2 § 7 (3)): c.txt, d.txt, my file.txt"; then ok "every file in conflict is named in the line, one with a space as written"; else bad "every file in conflict is named in the line, one with a space as written (exit $rc)" "$err"; fi
if ! has "$err" "clean.txt"; then ok "a file that merged cleanly is not named"; else bad "a file that merged cleanly is not named" "$err"; fi

# a path with characters that git quotes in its listing is named as written
new_repo conflict-quoted
printf 'branch side\n' >"$w/é \"q\".txt"
git -C "$w" add .
git -C "$w" commit -q -m 'branch file'
advance_main "$w" 'é "q".txt' 'main side'
run_script "$w" --session-link "$LINK"
if [ "$rc" = 3 ] && has "$err" 'name the files (Process P-2 § 7 (3)): é "q".txt'; then ok "a path that git would quote (non-ASCII, a double quote) is named as written"; else bad "a path that git would quote (non-ASCII, a double quote) is named as written (exit $rc)" "$err"; fi

new_repo merge-open
printf 'branch side\n' >"$w/c.txt"
git -C "$w" add c.txt
git -C "$w" commit -q -m 'branch c'
advance_main "$w" c.txt 'main side'
run_script "$w" --session-link "$LINK"
run_script "$w" --session-link "$LINK"
if [ "$rc" = 1 ] && has "$err" "already in progress"; then ok "a merge that is already open is refused"; else bad "a merge that is already open is refused (exit $rc)" "$err"; fi

# a merge that git itself refuses, with no conflict (an untracked file in the way)
new_repo git-refuses
advance_main "$w" c.txt 'from main'
printf 'mine\n' >"$w/c.txt"
run_script "$w" --session-link "$LINK"
if [ "$rc" = 1 ] && [ ! -e "$w/.git/MERGE_HEAD" ] && has "$err" "git merge failed"; then ok "a merge that git refuses without a conflict exits 1"; else bad "a merge that git refuses without a conflict exits 1 (exit $rc)" "$err"; fi

# ---------- refusals ----------

new_repo dirty
advance_main "$w" c.txt 'from main'
printf 'changed\n' >>"$w/b.txt"
run_script "$w" --session-link "$LINK"
if [ "$rc" = 1 ] && has "$err" "uncommitted" && [ ! -e "$w/c.txt" ]; then ok "a changed tracked file refuses the merge"; else bad "a changed tracked file refuses the merge (exit $rc)" "$err"; fi

new_repo untracked
advance_main "$w" c.txt 'from main'
printf 'x\n' >"$w/scratch.txt"
run_script "$w" --session-link "$LINK"
if [ "$rc" = 0 ] && [ -f "$w/scratch.txt" ]; then ok "an untracked file does not refuse the merge"; else bad "an untracked file does not refuse the merge (exit $rc)" "$err"; fi

new_repo detached
git -C "$w" checkout -q --detach
run_script "$w" --session-link "$LINK"
if [ "$rc" = 1 ] && has "$err" "detached"; then ok "a detached HEAD is refused"; else bad "a detached HEAD is refused (exit $rc)" "$err"; fi

new_repo on-main
git -C "$w" checkout -q main
run_script "$w" --session-link "$LINK"
if [ "$rc" = 1 ] && has "$err" "main itself"; then ok "the base branch itself is refused"; else bad "the base branch itself is refused (exit $rc)" "$err"; fi

new_repo no-base
run_script "$w" --session-link "$LINK" --base nonexistent
if [ "$rc" = 1 ] && has "$err" "cannot fetch"; then ok "a base that the remote does not have is refused"; else bad "a base that the remote does not have is refused (exit $rc)" "$err"; fi

new_repo no-remote
run_script "$w" --session-link "$LINK" --remote nowhere
if [ "$rc" = 1 ] && has "$err" "cannot fetch"; then ok "a remote that does not exist is refused"; else bad "a remote that does not exist is refused (exit $rc)" "$err"; fi

mkdir -p "$tmp/not-a-repo"
run_script "$tmp/not-a-repo" --session-link "$LINK"
if [ "$rc" = 1 ] && has "$err" "not a git repository"; then ok "a directory that is not a repository is refused"; else bad "a directory that is not a repository is refused (exit $rc)" "$err"; fi

new_repo no-sid
saved="$SID"
SID=""
run_script "$w" --session-link "$LINK"
if [ "$rc" = 1 ] && has "$err" "CLAUDE_CODE_SESSION_ID is not set"; then ok "no session ID in the environment is refused"; else bad "no session ID in the environment is refused (exit $rc)" "$err"; fi
SID="not-a-uuid"
run_script "$w" --session-link "$LINK"
if [ "$rc" = 1 ] && has "$err" "not a UUID"; then ok "a session ID that is not a UUID is refused"; else bad "a session ID that is not a UUID is refused (exit $rc)" "$err"; fi
SID="$saved"

# ---------- another base and remote ----------

new_repo other-base
git -C "$w" checkout -q -b release/1 main
printf 'rel\n' >"$w/r.txt"
git -C "$w" add r.txt
git -C "$w" commit -q -m 'release'
git -C "$w" push -q origin release/1
git -C "$w" checkout -q work/x
run_script "$w" --session-link "$LINK" --base release/1
if [ "$rc" = 0 ] && [ -f "$w/r.txt" ] && has "$(git -C "$w" log -1 --format=%B)" "Merge origin/release/1 into work/x"; then ok "--base merges another branch, and the message names it"; else bad "--base merges another branch, and the message names it (exit $rc)" "$err"; fi

# ---------- usage errors ----------

new_repo usage
run_script "$w"
if [ "$rc" = 2 ] && has "$err" "--session-link is required"; then ok "no --session-link is a usage error"; else bad "no --session-link is a usage error (exit $rc)" "$err"; fi
run_script "$w" --session-link 'https://example.com/x'
if [ "$rc" = 2 ] && has "$err" "not a session link"; then ok "a --session-link that is not a session link is a usage error"; else bad "a --session-link that is not a session link is a usage error (exit $rc)" "$err"; fi
run_script "$w" --session-link "$LINK" --force
if [ "$rc" = 2 ] && has "$err" "unknown argument"; then ok "an unknown argument is a usage error"; else bad "an unknown argument is a usage error (exit $rc)" "$err"; fi
run_script "$w" --session-link
if [ "$rc" = 2 ] && has "$err" "needs a value"; then ok "a flag with no value is a usage error"; else bad "a flag with no value is a usage error (exit $rc)" "$err"; fi
run_script "$w" --session-link "$LINK" --base 'a b'
if [ "$rc" = 2 ] && has "$err" "--base"; then ok "a --base that is not a branch name is a usage error"; else bad "a --base that is not a branch name is a usage error (exit $rc)" "$err"; fi
run_script "$w" --session-link "$LINK" --remote 'a b'
if [ "$rc" = 2 ] && has "$err" "--remote"; then ok "a --remote that is not a remote name is a usage error"; else bad "a --remote that is not a remote name is a usage error (exit $rc)" "$err"; fi

echo
echo "passed: $pass, failed: $failed"
[ "$failed" = 0 ]
