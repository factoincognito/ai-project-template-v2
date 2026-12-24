# shellcheck shell=bash
# Sourced by the scripts of tools/pr/ (PO-242, library/designs/central-tool-set/design.md 3.1).
# A script calls `from_main ITS_NAME "$@"` before anything else. That fetches the product
# office's main, runs the script of that commit with the same arguments in the same folder,
# and exits with its status, so that a clone that is old or on another branch does not matter.
# When main cannot be fetched or lacks the script, it says so and exits 1.
#
# PR_TOOLS_COMMIT, the commit a copy runs from, marks the copy, which goes on by itself. The
# tests set it to run the working tree's files; so does a session whose PR changes them.

from_main() {
  [ -z "${PR_TOOLS_COMMIT:-}" ] || return 0
  local name=$1 clone commit
  shift
  clone=$(cd "$(dirname "${BASH_SOURCE[0]}")" && git rev-parse --show-toplevel) || exit 1
  if ! GIT_TERMINAL_PROMPT=0 timeout 120 git -C "$clone" fetch -q origin \
    '+refs/heads/main:refs/remotes/origin/main' \
    || ! commit=$(git -C "$clone" rev-parse --verify -q 'refs/remotes/origin/main^{commit}'); then
    echo "$name: cannot fetch main of the product office, so it does not run (its rules may be old)" >&2
    exit 1
  fi
  from_main_copy=$(mktemp -d) || exit 1
  trap 'rm -rf "$from_main_copy"' EXIT
  if ! git -C "$clone" archive "$commit" tools | tar -x -C "$from_main_copy" \
    || [ ! -f "$from_main_copy/tools/pr/$name" ]; then
    echo "$name: main of the product office ($commit) has no tools/pr/$name" >&2
    exit 1
  fi
  PR_TOOLS_COMMIT=$commit bash "$from_main_copy/tools/pr/$name" "$@"
  exit
}
