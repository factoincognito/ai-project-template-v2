#!/usr/bin/env bash
# Brings the current branch up to date with main by a merge, with a merge commit that names the
# session (RULES.md L § 14 (4); Process P-2 § 7 (1) and § 4 (5)): the message holds the trailers
# Claude-Session: and Session-ID:, which a plain `git merge` leaves out (audit finding F18).
#
# Usage: merge-main.sh --session-link URL [--base BRANCH] [--remote NAME]
#
#   --session-link  the link of the session (https://claude.ai/code/session_<id>)
#   --base          the branch to merge, default main
#   --remote        the remote it is fetched from, default origin
# The session ID is read from the environment variable CLAUDE_CODE_SESSION_ID (a UUID).
#
# It fetches the base, then merges <remote>/<base> into the current branch with
# `git merge --no-ff -m`, so that the merge commit has the message. It never rebases, never
# resets and never pushes: a pushed branch is never rebased or force-pushed (P-2 § 7 (2)), and
# the push is the session's own plain `git push`. When the branch has nothing to take from the
# base it makes no commit. When the merge conflicts it stops with the merge open; the message is
# kept in the merge, so that the session resolves the conflicts (P-2 § 7 (3)), runs
# `git commit --no-edit` and the trailers are there. Git adds a "# Conflicts:" block to that
# message, and the merge script refuses a PR with such a merge commit unless its description or a
# comment of its author states it (the word "conflict" and every file listed, in one text); so on
# a stop it prints a second `error:` line that names the files in conflict, for the session to
# state on the PR.
#
# It refuses, with an `error:` line, when: the session link or ID is missing or malformed; the
# current branch is the base or HEAD is detached; the working tree has a change to a tracked
# file; a merge is already in progress; or the fetch fails.
#
# Exit codes: 0 merged or nothing to merge, 1 refused or failed, 2 a usage error,
# 3 the merge stopped on conflicts.
set -uo pipefail

usage_error() {
  echo "error: $*" >&2
  echo "usage: merge-main.sh --session-link URL [--base BRANCH] [--remote NAME]" >&2
  exit 2
}

uuid_re='^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
link_re='^https://claude\.ai/code/session_[A-Za-z0-9_-]+$'

session_link=""
base="main"
remote="origin"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --session-link | --base | --remote)
      [ "$#" -ge 2 ] || usage_error "$1 needs a value"
      case "$1" in
        --session-link) session_link="$2" ;;
        --base) base="$2" ;;
        --remote) remote="$2" ;;
      esac
      shift 2
      ;;
    *) usage_error "unknown argument: $1" ;;
  esac
done

[ -n "$session_link" ] || usage_error "--session-link is required"
[[ "$session_link" =~ $link_re ]] || usage_error "--session-link is not a session link (https://claude.ai/code/session_<id>): $session_link"
[[ "$base" =~ ^[A-Za-z0-9._/-]+$ ]] || usage_error "--base is not a branch name: $base"
[[ "$remote" =~ ^[A-Za-z0-9._-]+$ ]] || usage_error "--remote is not a remote name: $remote"

sid="${CLAUDE_CODE_SESSION_ID:-}"
[ -n "$sid" ] || {
  echo "error: CLAUDE_CODE_SESSION_ID is not set" >&2
  exit 1
}
[[ "$sid" =~ $uuid_re ]] || {
  echo "error: CLAUDE_CODE_SESSION_ID is not a UUID: $sid" >&2
  exit 1
}

git_dir="$(git rev-parse --git-dir 2>/dev/null)" || {
  echo "error: this is not a git repository" >&2
  exit 1
}
branch="$(git symbolic-ref --short -q HEAD)" || {
  echo "error: HEAD is detached: there is no branch to bring up to date" >&2
  exit 1
}
[ "$branch" != "$base" ] || {
  echo "error: the current branch is $base itself" >&2
  exit 1
}
[ ! -e "$git_dir/MERGE_HEAD" ] || {
  echo "error: a merge is already in progress; resolve it and run: git commit --no-edit" >&2
  exit 1
}
[ -z "$(git status --porcelain --untracked-files=no)" ] || {
  echo "error: the working tree has uncommitted changes to tracked files; commit or stash them first" >&2
  exit 1
}

git fetch -q "$remote" "$base" || {
  echo "error: cannot fetch $base from $remote" >&2
  exit 1
}

message="Merge $remote/$base into $branch

Claude-Session: $session_link
Session-ID: $sid"

before="$(git rev-parse HEAD)"
if git merge --no-ff -q -m "$message" "$remote/$base" >/dev/null; then
  if [ "$(git rev-parse HEAD)" = "$before" ]; then
    echo "nothing to merge: $branch has everything of $remote/$base" >&2
  else
    echo "merged $remote/$base into $branch; push with: git push" >&2
  fi
  exit 0
fi

if [ -e "$git_dir/MERGE_HEAD" ]; then
  echo "error: the merge stopped on conflicts: resolve them (Process P-2 § 7 (3)), git add the files and run: git commit --no-edit" >&2
  # The files in conflict, as written (-z: git does not quote a path), joined by ", ". The merge
  # script refuses the PR until its description or a comment of its author says "conflict" and names
  # each of them (the list is in the message of the merge commit, which git keeps).
  conflicted=""
  while IFS= read -r -d '' path; do
    conflicted="${conflicted:+$conflicted, }$path"
  done < <(git diff --name-only -z --diff-filter=U)
  echo "error: the PR must state the conflict and name the files (Process P-2 § 7 (3)): ${conflicted:-none listed by git diff --diff-filter=U}" >&2
  exit 3
fi
echo "error: git merge failed" >&2
exit 1
