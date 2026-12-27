#!/usr/bin/env bash
# Judges a pull request of a project against the Rules, and squash-merges it through the GitHub
# REST API with a message that this script builds, so that the session link and the Session-ID:
# trailer cannot be forgotten (PO-242). From the template's .github/scripts/merge-pr.sh, with the
# rule on the day of a changelog line from acuteping's.
#
# Usage:
#   merge-pr.sh PR_NUMBER --repo OWNER/REPO --session-link URL --message-file FILE
#               [--co-author 'NAME <EMAIL>'] [--expect-head SHA] [--dry-run]
#   merge-pr.sh --check PR_NUMBER --repo OWNER/REPO [--settings FILE]
#   merge-pr.sh --merged PR_NUMBER --repo OWNER/REPO [--settings FILE]
#
#   --check         reads the PR as for a merge and merges nothing: it needs no --session-link,
#                   --message-file or CLAUDE_CODE_SESSION_ID and refuses them, --co-author,
#                   --expect-head and --dry-run. It prints each reason as an `error:` line on
#                   stderr and one line on stdout, `<state> <head SHA or -> <description of at most
#                   140 characters>`, state success (exit 0), failure (exit 1) or pending (exit 3:
#                   no rule is broken, but a check run of the head is not completed or a required
#                   check has no run yet)
#   --merged        judges a merged PR as it was at the merge, with the output and exit codes of --check
#                   (never pending): commits, check runs, events and comments up to the merge, and
#                   CHANGELOG.md as the merge left it. The merge commit must hold both trailers too. A
#                   note on stderr names what GitHub shows only as it is now and what is so not judged.
#                   Where something could not be read the state is error (exit 4): that is no broken rule
#   --settings      with --check or --merged: the settings are read from FILE, which has the form of
#                   projects.json, to try an entry before it is merged
#   --session-link  the link of the session that merges (https://claude.ai/code/session_<id>)
#   --message-file  the body of the squash message, without trailers; it must not be empty and
#                   must not hold a Session-ID:, Claude-Session: or Co-Authored-By: line
#   --co-author     default 'Claude <noreply@anthropic.com>'
#   --expect-head   the head that was reviewed, as 7 to 40 hexadecimal characters (the start of
#                   the SHA, either letter case); the script refuses when the head of the PR does
#                   not start with it, so a push after the review is not merged unseen
#   --dry-run       does everything except the merge call, and prints the title and the message
# The session ID is read from the environment variable CLAUDE_CODE_SESSION_ID (a UUID).
#
# The settings of the project (settings.sh) say which checks, paths, changelog and records it has;
# a repository without an entry is refused. The rules have no switch. The script refuses, with one
# `error:` line for each reason and all reasons together, when:
#   - the PR is not open, is a draft or was one (P-2 § 4 (2)), or its title starts with [claim];
#   - --expect-head is given and the head of the PR does not start with it;
#   - pr-description-check.sh finds a fault in the title, the branch or the description (P-2 §§ 1
#     (3), 2 (3), 3 and 4 (5));
#   - a commit of the PR lacks a Session-ID: trailer line with a UUID, or a Claude-Session: trailer
#     line with a session link, or not all commits could be read (the API lists at most 250);
#   - the PR was not claimed: its first commit holds files (P-2 § 4 (1)), or its title never started
#     with [claim] (P-2 § 4 (3));
#   - its branch was force-pushed (P-2 § 7 (2)), or a merge commit lists resolved conflicts that
#     neither the description nor a comment of the author states, with every file (P-2 § 7 (3));
#   - a check run of the head is not completed with success, or with skipped where the settings let
#     it, or a required check has no run;
#   - CHANGELOG.md, as the merge will leave it, is empty, lacks a PR that merged before this one was claimed,
#     or lists one under a wrong day (P-4 § 5 (1)), where the project keeps one;
#   - a STATUS.md it changes has not the form of P-9 § 6 (2) or an old "Last update", a Next step
#     still names an entry the PR marks done (P-9 § 6 (3), (4)), or a backlog it changes has an open
#     entry with a measure that is not made and no due date (P-8 § 7 (4)), or a line of "Waiting for
#     Adam" without Clead's recommendation or without an entry (P-9 § 3 (1));
#   - a comment of the account that opened the PR names no session (P-2 § 4 (5)), or a "Crog
#     review:" comment holds no threat model (P-3 § 3 (1));
#   - it holds a comment of another session that no comment of its own session links (P-2 § 5 (6));
#   - it changes a file that needs a review (all but `ungated_paths`), its description has no line
#     "Review-exempt: wording" or it has a verdict all the same, and its latest "Crog review:" comment is not an APPROVE that names
#     the head, the session link and ID and a threat model, has a section "Seen and not raised" and
#     was posted after the last check run of the head finished, but for the run named `description`,
#     which an edit of the description starts again (P-3 §§ 1 (2), 2 (5), 3 (1) and (10)). Only a
#     comment of an owner, member or collaborator counts.
# Whatever cannot be read or judged refuses: the rules fail closed. Why each rule is as it is stands
# at the rule. The script does not judge a review; it reads what the comment names.
#
# A Rules edition PR of a project whose settings exempt it (branch chore/rules-edition-<id>, title
# chore(rules): take Rules edition <id>, every file under bootstrap/stubs/rules/) is exempt from the
# claim, the changelog lines of earlier PRs, the review, and all of the description but its session.
#
# The squash commit has the title "<PR title> (#N)" and the message: the message file, a blank
# line, then the trailers Session-ID, Claude-Session, Co-Authored-By. The merge is
# PUT repos/OWNER/REPO/pulls/N/merge with merge_method=squash and sha=<the head it read>, so a
# push after the read makes GitHub refuse. Afterwards the merge commit is read back and must hold
# the Session-ID and Claude-Session trailer lines; if it does not, the script exits 1 and says that
# the merge is already done.
#
# Only `gh api` is used (REST; no `gh pr`, no GraphQL), and the message goes to GitHub as
# `-F commit_message=@FILE`, never through a shell string. jq, gh and python3 are needed.
#
# Exit codes: 0 merged (or a dry run that would merge), 1 refused or failed, 2 a usage error or no
# settings; with --check, 0 no rule is broken, 1 a rule is broken, 2 as before, 3 pending; with
# --merged, 0 to 2 as with --check (1 also for a PR that is not merged, with no line on stdout), 4 the
# PR cannot be judged.
# Output: the merge commit SHA alone on stdout; everything else on stderr. A dry run prints the
# title and the message on stdout. With --check, the one line above is the whole of stdout.
#
# Each refusal rule is one line that ends in `# rule: <name>`, so that a test can remove it.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=tools/pr/from-main.sh
. "$here/from-main.sh" || exit 1
from_main merge-pr.sh "$@"
# shellcheck source=tools/pr/settings.sh
. "$here/settings.sh" || exit 1

usage_error() {
  echo "error: $*" >&2
  echo "usage: merge-pr.sh PR_NUMBER --repo OWNER/REPO --session-link URL --message-file FILE [--co-author 'NAME <EMAIL>'] [--expect-head SHA] [--dry-run]" >&2
  echo "       merge-pr.sh --check|--merged PR_NUMBER --repo OWNER/REPO [--settings FILE]" >&2
  exit 2
}

uuid_re='[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
link_re='https://claude\.ai/code/session_[A-Za-z0-9_-]+'
edition_branch_re='^chore/rules-edition-[A-Za-z0-9._-]+$'
edition_title_re='^chore\(rules\): take Rules edition [A-Za-z0-9._-]+$'
edition_files_re='^bootstrap/stubs/rules/.+$'

# ---------- arguments ----------

pr=""
repo=""
settings_file=""
co_author="Claude <noreply@anthropic.com>"
expect_head=""
expect_head_given=0
session_link=""
message_file=""
dry_run=0
check=0
check_pr=""
merged=0 # with --merged, which is a --check of a PR that is merged
mode="--check"
merge_only=() # the flags given that only a merge takes

while [ "$#" -gt 0 ]; do
  case "$1" in
    --check | --merged)
      [ "$#" -ge 2 ] || usage_error "$1 needs a PR number"
      [ "$check" = 0 ] || usage_error "--check or --merged was given twice"
      check=1
      mode="$1"
      [ "$1" = --check ] || merged=1
      check_pr="$2"
      shift 2
      ;;
    --session-link | --message-file | --repo | --settings | --co-author | --expect-head)
      [ "$#" -ge 2 ] || usage_error "$1 needs a value"
      case "$1" in
        --session-link) session_link="$2" ;;
        --message-file) message_file="$2" ;;
        --repo) repo="$2" ;;
        --settings) settings_file="$2" ;;
        --co-author) co_author="$2" ;;
        --expect-head)
          expect_head="$2"
          expect_head_given=1
          ;;
      esac
      [ "$1" = --repo ] || [ "$1" = --settings ] || merge_only+=("$1")
      shift 2
      ;;
    --dry-run)
      dry_run=1
      merge_only+=("$1")
      shift
      ;;
    -*) usage_error "unknown flag: $1" ;;
    *)
      [ -z "$pr" ] || usage_error "a second PR number: $1"
      pr="$1"
      shift
      ;;
  esac
done

if [ "$check" = 1 ]; then
  [ -z "$pr" ] || usage_error "$mode takes its PR number as its value; a second PR number was given: $pr"
  [ "${#merge_only[@]}" = 0 ] || usage_error "$mode does not take ${merge_only[*]}: it merges nothing"
  pr="$check_pr"
fi
[ -n "$pr" ] || usage_error "the PR number is missing"
[[ "$pr" =~ ^[0-9]+$ ]] || usage_error "the PR number is not a number: $pr"
if [ "$check" = 0 ]; then
  [ -n "$session_link" ] || usage_error "--session-link is required"
  [ -n "$message_file" ] || usage_error "--message-file is required"
  [[ "$session_link" =~ ^${link_re}$ ]] || usage_error "--session-link is not a session link (https://claude.ai/code/session_<id>): $session_link"
fi
[ -n "$repo" ] || usage_error "--repo is required"
[ -z "$settings_file" ] || [ "$check" = 1 ] || usage_error "--settings is for --check and --merged: with settings of its own the script merges nothing"
[[ "$repo" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || usage_error "--repo is not OWNER/REPO: $repo"
[[ "$co_author" =~ ^[^\<\>]+\ \<[^\<\>\ ]+@[^\<\>\ ]+\>$ ]] || usage_error "--co-author is not 'NAME <EMAIL>': $co_author"
[ "$expect_head_given" = 0 ] || [[ "$expect_head" =~ ^[0-9a-fA-F]{7,40}$ ]] || usage_error "--expect-head is not 7 to 40 hexadecimal characters: $expect_head"
command -v gh >/dev/null 2>&1 || usage_error "gh is not installed"
command -v jq >/dev/null 2>&1 || usage_error "jq is not installed"

load_settings merge-pr.sh "$repo" ${settings_file:+"$settings_file"}
ungated_re="$(settings_regex ungated_paths)"
mapfile -t required_checks < <(setting required_checks)
changelog_mode="$(setting changelog)"
edition_exempt=0
grep -qxF rules-edition <<<"$(setting exempt)" && edition_exempt=1

work="$(mktemp -d)" || usage_error "cannot make a temporary directory"
trap 'rm -rf "$work"' EXIT

reasons=()

# ---------- what comes from this side: the session ID and the message file ----------

sid="${CLAUDE_CODE_SESSION_ID:-}"
if [ "$check" = 0 ]; then
  [ -n "$sid" ] || reasons+=("CLAUDE_CODE_SESSION_ID is not set")                                          # rule: env-unset
  [ -z "$sid" ] || [[ "$sid" =~ ^${uuid_re}$ ]] || reasons+=("CLAUDE_CODE_SESSION_ID is not a UUID: $sid") # rule: env-uuid
fi

body_text=""
readable=0
{ [ "$check" = 0 ] && [ -f "$message_file" ] && [ -r "$message_file" ]; } && readable=1
[ "$check" = 1 ] || [ "$readable" = 1 ] || reasons+=("cannot read the message file: $message_file") # rule: message-read
if [ "$readable" = 1 ]; then
  body_text="$(cat "$message_file")"
  [[ "$body_text" =~ [^[:space:]] ]] || reasons+=("the message file is empty: $message_file")                                                                      # rule: message-empty
  ! grep -qiE '^[[:space:]]*Session-ID[[:space:]]*:' "$message_file" || reasons+=("the message file has a Session-ID: line; the script adds the trailers")         # rule: message-sid
  ! grep -qiE '^[[:space:]]*Claude-Session[[:space:]]*:' "$message_file" || reasons+=("the message file has a Claude-Session: line; the script adds the trailers") # rule: message-link
  ! grep -qiE '^[[:space:]]*Co-Authored-By[[:space:]]*:' "$message_file" || reasons+=("the message file has a Co-Authored-By: line; the script adds the trailers") # rule: message-co
fi

# ---------- read the PR ----------

state=""
draft=""
title=""
body=""
head=""
head_ref=""
pr_commits=""
pr_ok=0
if pr_json="$(gh api "repos/$repo/pulls/$pr" 2>&1)" && jq -e 'type == "object"' >/dev/null 2>&1 <<<"$pr_json"; then
  pr_ok=1
  state="$(jq -r '.state // ""' <<<"$pr_json")"
  draft="$(jq -r '.draft // false' <<<"$pr_json")"
  title="$(jq -r '.title // ""' <<<"$pr_json")"
  body="$(jq -r '.body // ""' <<<"$pr_json")"
  head="$(jq -r '.head.sha // ""' <<<"$pr_json")"
  head_ref="$(jq -r '.head.ref // ""' <<<"$pr_json")"
  pr_commits="$(jq -r '.commits // ""' <<<"$pr_json")"
  author="$(jq -r '.user.login? // ""' <<<"$pr_json" 2>/dev/null)"
else
  reasons+=("cannot read PR #$pr of $repo: $pr_json") # rule: pr-read
fi

if [ "$pr_ok" = 1 ]; then
  # Up to when events, comments and check runs count: the merge, or no limit for an open PR.
  until=""
  if [ "$merged" = 1 ]; then
    until="$(jq -r '.merged_at // ""' <<<"$pr_json")"
    if [ -z "$until" ]; then
      echo "error: PR #$pr of $repo is not merged: --merged judges a merged PR" >&2
      exit 1
    fi
    echo "note: PR #$pr is judged as it was at its merge, $until. Judged as they are now, since GitHub keeps no earlier state: the title, the description, the text of an edited comment, and the settings of the project." >&2
  fi
  [ "$merged" = 1 ] || [ "$state" = open ] || reasons+=("PR #$pr is not open (state: $state)")                                                          # rule: not-open
  [ "$draft" != true ] || reasons+=("PR #$pr is a draft")                                                                          # rule: draft
  case "$title" in "[claim]"*) reasons+=("the title of PR #$pr starts with [claim]: $title") ;; esac                               # rule: claim
  [ -n "$head_ref" ] || reasons+=("cannot read the branch of PR #$pr") # rule: branch-read
  [[ "$head" =~ ^[0-9a-f]{40}$ ]] || reasons+=("cannot read the head commit of PR #$pr (got: $head)")                              # rule: head
  if [ "$expect_head_given" = 1 ]; then
    want_head="$(tr 'A-F' 'a-f' <<<"$expect_head")"
    [[ "$head" == "$want_head"* ]] || reasons+=("the head of PR #$pr is $head, not the expected $expect_head: it was pushed to after the review, or the PR is not the one reviewed") # rule: expect-head
  fi
fi

# ---------- the commits of the PR, all pages ----------

if [ "$pr_ok" = 1 ]; then
  commits="$work/commits.jsonl"
  : >"$commits"
  commits_ok=1 # the conflict merges are judged only on a commit list that was read whole
  page=1
  while :; do
    if ! resp="$(gh api "repos/$repo/pulls/$pr/commits?per_page=100&page=$page" 2>&1)" || ! jq -e 'type == "array"' >/dev/null 2>&1 <<<"$resp"; then
      reasons+=("cannot read the commits of PR #$pr (page $page): $resp") # rule: commits-read
      commits_ok=0
      break
    fi
    jq -c '.[]' <<<"$resp" >>"$commits"
    [ "$(jq 'length' <<<"$resp")" -ge 100 ] || break
    page=$((page + 1))
    if [ "$page" -gt 50 ]; then
      reasons+=("the commits endpoint went on for 50 pages of commits; stopped reading") # rule: commits-cap
      commits_ok=0
      break
    fi
  done

  sid_re="^Session-ID: ${uuid_re}[[:space:]]*\$"
  cs_re="^Claude-Session: ${link_re}[[:space:]]*\$"
  # shellcheck disable=SC2016 # the jq program is single-quoted on purpose
  lacking='select(((.commit.message // "") | split("\n") | map(select(test($re))) | length) == 0) | .sha[0:7]'
  # A jq failure (a message that is not a string) refuses: an empty list means "every commit has the
  # trailer", so it must never come from an error.
  if no_sid_all="$(jq -r --arg re "$sid_re" "$lacking" "$commits" 2>&1)" && no_cs_all="$(jq -r --arg re "$cs_re" "$lacking" "$commits" 2>&1)"; then
    no_sid="$(paste -sd, - <<<"$no_sid_all" | sed 's/,/, /g')"
    no_cs="$(paste -sd, - <<<"$no_cs_all" | sed 's/,/, /g')"
  else
    no_sid=""
    no_cs=""
    reasons+=("cannot judge the trailers of the commits of PR #$pr: ${no_sid_all:-}${no_cs_all:-}") # rule: trailers-judge
  fi
  read_count="$(wc -l <"$commits" | tr -d '[:space:]')"
  # The endpoint lists at most 250 commits of a PR; the commit count of the PR object is the only
  # way to see that commits were left out. Fail closed: refuse unless every commit was read.
  [ "$pr_commits" = "$read_count" ] || reasons+=("the PR object says it has ${pr_commits:-an unknown number of} commits, but $read_count were read (the API lists at most 250), so the commits cannot all be checked") # rule: commits-count
  [ -s "$commits" ] || reasons+=("PR #$pr has no commits")                                                                                                                                                             # rule: no-commits
  [ -z "$no_sid" ] || reasons+=("commits without a Session-ID: trailer line with a UUID: $no_sid")                                                                                                                     # rule: commit-sid
  [ -z "$no_cs" ] || reasons+=("commits without a Claude-Session: trailer line with a session link: $no_cs")                                                                                                           # rule: commit-link

  # The files of the PR, all pages: which of them need a review.
  files="$work/files.jsonl"
  : >"$files"
  files_ok=1
  page=1
  while :; do
    if ! resp="$(gh api "repos/$repo/pulls/$pr/files?per_page=100&page=$page" 2>&1)" || ! jq -e 'type == "array"' >/dev/null 2>&1 <<<"$resp"; then
      reasons+=("cannot read the files of PR #$pr (page $page): $resp") # rule: files-read
      files_ok=0
      break
    fi
    jq -c '.[]' <<<"$resp" >>"$files"
    [ "$(jq 'length' <<<"$resp")" -ge 100 ] || break
    page=$((page + 1))
    if [ "$page" -gt 30 ]; then
      reasons+=("the files endpoint went on for 30 pages (3000 files); stopped reading") # rule: files-cap
      files_ok=0
      break
    fi
  done
  gated=""
  records_only=0 # 1 when the PR changes files and none of them needs a review
  if [ "$files_ok" = 1 ]; then
    # A file counts by the name it has and the name it had (a rename out of src/ into memory/ is
    # a change of src/). A name that is not a string, or a jq failure, refuses: an empty list
    # means "no review needed", so it must never come from an error.
    # shellcheck disable=SC2016 # the jq program is single-quoted on purpose
    if gated_all="$(jq -r --arg re "$ungated_re" '(.filename, (.previous_filename // empty)) | select((type != "string") or (test($re) | not)) | tostring' "$files" 2>&1)"; then
      gated="$(head -n 3 <<<"$gated_all" | paste -sd, - | sed 's/,/, /g')"
      if [ -z "$gated_all" ] && [ -s "$files" ]; then records_only=1; fi
    else
      reasons+=("cannot tell which files of PR #$pr need a review: $gated_all") # rule: files-judge
    fi
  fi

  # A Rules edition PR of a project whose settings exempt it (rules-edition) is exempt from the
  # claim, the changelog lines of earlier PRs and the review. It is one when its branch and title have the edition form and every file
  # it changes, a renamed one by both names, is under bootstrap/stubs/rules/; a PR whose files
  # cannot be read, or that changes no file, is not one.
  edition=0
  if [ "$edition_exempt" = 1 ] && [ "$files_ok" = 1 ] && [ -s "$files" ] && [[ "$head_ref" =~ $edition_branch_re ]] && [[ "$title" =~ $edition_title_re ]]; then
    # shellcheck disable=SC2016 # the jq program is single-quoted on purpose
    if jq -s -e --arg re "$edition_files_re" 'all(.[] | (.filename, (.previous_filename // empty)); type == "string" and test($re))' "$files" >/dev/null 2>&1; then
      edition=1
      gated=""
    fi
  fi

  # The title, the branch and the description (Process P-2 §§ 1 (3), 2 (3), 3 and 4 (5)).
  wording=0
  if [ "$files_ok" = 1 ]; then
    description_out="$(jq -j '(.filename, (.previous_filename // empty)) + "\u0000"' "$files" |
      PR_TITLE="$title" PR_BODY="$body" PR_BRANCH="$head_ref" PR_EDITION_ALLOWED="$edition_exempt" \
        PR_RECORDS_ONLY="$records_only" PR_CODE_PATHS="$(setting code_paths)" PR_NOT_CODE_PATHS="$(setting not_code_paths)" \
        bash "$here/pr-description-check.sh" 2>&1)"
    description_rc=$?
    description_errors="$(sed -n 's/^::error::pr-description-check: //p' <<<"$description_out")"
    if [ "$description_rc" != 0 ] && [ -z "$description_errors" ]; then
      reasons+=("cannot judge the description of PR #$pr: $description_out") # rule: description-judge
    fi
    while IFS= read -r line; do
      [ -z "$line" ] || reasons+=("$line") # rule: description
    done <<<"$description_errors"
    # A PR whose gated changes are wording, or another of the kinds that need no review, says so in a
    # line of its description (RULES.md § 28 (3)); the check above finds it outside comments and fenced blocks. No tool can tell wording
    # from another change, so the exemption is always shown, and it does not set a verdict aside.
    if [ -n "$gated" ] && grep -qxF '::notice::pr-description-check: Review-exempt: wording' <<<"$description_out"; then
      wording=1
      echo "note: PR #$pr says Review-exempt: wording, so no review is asked for: $gated" >&2
    fi
  fi

  if [ "$edition" = 0 ]; then
    # The claim: the first commit holds no file (Process P-2 § 4 (1)).
    first_sha="$(head -n 1 "$commits" | jq -r '.sha // ""' 2>/dev/null)"
    [[ "$first_sha" =~ ^[0-9a-f]{40}$ ]] || reasons+=("cannot read the first commit of PR #$pr (sha: ${first_sha:-none})") # rule: claim-sha
    if [[ "$first_sha" =~ ^[0-9a-f]{40}$ ]]; then
      first_json="$(gh api "repos/$repo/commits/$first_sha" 2>&1)"
      first_files="$(jq -r 'if (.files | type) == "array" then (.files | length) else "unreadable" end' <<<"$first_json" 2>/dev/null)"
      [[ "$first_files" =~ ^[0-9]+$ ]] || reasons+=("cannot read the first commit ${first_sha:0:7} of PR #$pr: $first_json")                                                                                                        # rule: claim-read
      [ "$first_files" = 0 ] || ! [[ "$first_files" =~ ^[0-9]+$ ]] || reasons+=("the first commit ${first_sha:0:7} of PR #$pr holds $first_files file(s): the PR was not claimed first with an empty commit (Process P-2 § 4 (1))") # rule: claim-first
    fi
  fi

  # The timeline, every page (a page that cannot be read, or a timeline too long to read, refuses:
  # the rules fail closed). It is read for every PR, a Rules edition PR included, for three things:
  #  - the claim marker: the title carried [claim] at some time (Process P-2 § 4 (3)). A PR opened
  #    with that marker and renamed to drop it has a "renamed" event whose old title starts with it;
  #    a PR whose title never had it has none. An edition PR is not asked for it.
  #  - a force-push: a "head_ref_force_pushed" event means the head of the branch was rewritten
  #    (Process P-2 § 7 (2): a pushed branch is never rebased or force-pushed).
  #  - a draft: a "ready_for_review" event means the PR was a draft at some time (Process P-2
  #    § 4 (2): a claim PR shall not be opened as a draft). A PR converted to draft and back has
  #    the event too. An edition PR is not asked for it, as it is no claim.
  claimed_title=0
  force_pushed=0
  was_draft=0
  timeline_ok=1
  page=1
  while :; do
    if ! resp="$(gh api "repos/$repo/issues/$pr/timeline?per_page=100&page=$page" 2>&1)" || ! jq -e 'type == "array"' >/dev/null 2>&1 <<<"$resp"; then
      reasons+=("cannot read the timeline of PR #$pr (page $page), so its history cannot be checked: $resp") # rule: timeline-read
      timeline_ok=0
      break
    fi
    # shellcheck disable=SC2016 # the jq program is single-quoted on purpose
    events="$(jq -c --arg until "$until" '[.[] | select($until == "" or ((.created_at // "") <= $until))]' <<<"$resp" 2>&1)"
    # The counts must be numbers: a page whose entries have another shape makes jq fail, and an
    # empty answer is not "no rename" (it would pass for a rename from [claim] on the next line).
    renames="$(jq '[.[] | select(.event == "renamed" and ((.rename.from // "") | startswith("[claim]")))] | length' <<<"$events" 2>&1)"
    if ! [[ "$renames" =~ ^[0-9]+$ ]]; then
      reasons+=("cannot read the rename events of the timeline of PR #$pr (page $page), so its history cannot be checked: $renames") # rule: timeline-read
      timeline_ok=0
      break
    fi
    [ "$renames" = 0 ] || claimed_title=1
    forces="$(jq '[.[] | select(.event == "head_ref_force_pushed")] | length' <<<"$events" 2>&1)"
    if ! [[ "$forces" =~ ^[0-9]+$ ]]; then
      reasons+=("cannot read the force-push events of the timeline of PR #$pr (page $page): $forces") # rule: timeline-read
      timeline_ok=0
      break
    fi
    [ "$forces" = 0 ] || force_pushed=1
    readies="$(jq '[.[] | select(.event == "ready_for_review")] | length' <<<"$events" 2>&1)"
    if ! [[ "$readies" =~ ^[0-9]+$ ]]; then
      reasons+=("cannot read the ready_for_review events of the timeline of PR #$pr (page $page): $readies") # rule: timeline-read
      timeline_ok=0
      break
    fi
    [ "$readies" = 0 ] || was_draft=1
    [ "$(jq 'length' <<<"$resp")" -ge 100 ] || break
    page=$((page + 1))
    if [ "$page" -gt 30 ]; then
      reasons+=("the timeline of PR #$pr went on for 30 pages; stopped reading, so its history cannot be checked") # rule: timeline-cap
      timeline_ok=0
      break
    fi
  done
  [ "$force_pushed" = 0 ] || reasons+=("the head of PR #$pr was force-pushed (the timeline has a head_ref_force_pushed event): a pushed branch is never rebased or force-pushed (Process P-2 § 7 (2))") # rule: force-push
  [ "${edition:-0}" = 1 ] || [ "$timeline_ok" = 0 ] || [ "$claimed_title" = 1 ] || reasons+=("the title of PR #$pr never started with [claim]: the PR was not opened as a claim (Process P-2 § 4 (3))") # rule: claim-title

  [ "${edition:-0}" = 1 ] || [ "$was_draft" = 0 ] || reasons+=("PR #$pr was opened as a draft (the timeline has a ready_for_review event; a PR converted to draft and back has it too): a claim PR shall not be opened as a draft (Process P-2 § 4 (2))") # rule: draft-claim
fi

# ---------- the check runs of the head, all pages ----------

if [ "$pr_ok" = 1 ] && [[ "$head" =~ ^[0-9a-f]{40}$ ]]; then
  runs="$work/runs.jsonl"
  # Of a merged PR all runs are read: the default list keeps only the latest run of a name in each check
  # suite, and a run started again after the merge would hide the one the merge went on.
  all_runs=""
  [ "$merged" = 0 ] || all_runs="&filter=all"
  : >"$runs"
  page=1
  while :; do
    # Every element is an object: jq stops at one that is not (`.name` of a string is an error), and
    # the runs after it would be dropped without a word.
    if ! resp="$(gh api "repos/$repo/commits/$head/check-runs?per_page=100$all_runs&page=$page" 2>&1)" || ! jq -e '.check_runs | type == "array" and all(.[]; type == "object")' >/dev/null 2>&1 <<<"$resp"; then
      reasons+=("cannot read the check runs of ${head:0:7} (page $page): $resp") # rule: checks-read
      break
    fi
    jq -c --argjson ignore "$(jq -c .ignore_checks <<<"$settings")" '.check_runs[] | select(.name as $n | $ignore | index($n) == null)' <<<"$resp" >>"$runs"
    [ "$(jq '.check_runs | length' <<<"$resp")" -ge 100 ] || break
    page=$((page + 1))
    if [ "$page" -gt 50 ]; then
      reasons+=("the head has more than 5000 check runs; stopped reading") # rule: checks-cap
      break
    fi
  done

  if [ "$merged" = 1 ]; then
    # The runs as they stood at the merge, as the default list would have shown them then: in each check
    # suite the last of each name that had started, not completed when it completed later.
    # shellcheck disable=SC2016 # the jq program is single-quoted on purpose
    if jq -s -c --arg until "$until" '[.[] | select((.started_at // "") <= $until)] | group_by([.check_suite.id, .name])[] | max_by(.started_at // "")
      | if (.completed_at // "") == "" or .completed_at > $until then .status = "in_progress" | .conclusion = null | .completed_at = null else . end' \
      "$runs" >"$runs.then" 2>"$work/runs.error"; then
      mv "$runs.then" "$runs"
    else
      reasons+=("cannot tell the check runs of ${head:0:7} at the merge: $(cat "$work/runs.error")") # rule: checks-then
    fi
  fi

  # A run is fine when it is completed with success, or with skipped when the settings say that it
  # may skip; any other run is listed. Without required checks a head needs no run at all.
  # With --check the same rules judge the runs, with one difference: a run that is not completed,
  # and a required check that has no run yet, make the result pending and not a refusal, because
  # the lock is set again when the run completes. A completed run that is not fine refuses.
  pending=""
  may_skip_json="$(jq -c .may_skip <<<"$settings")"
  # shellcheck disable=SC2016 # the jq program is single-quoted on purpose
  not_success="$(jq -r --argjson skip "$may_skip_json" --argjson chk "$check" 'select((.status != "completed" and $chk == 0) or (.status == "completed" and .conclusion != "success" and ((.conclusion == "skipped" and ((.name as $n | $skip | index($n)) != null)) | not))) | "\(.name) (\(.status), \(.conclusion // "no conclusion"))"' "$runs" | paste -sd';' - | sed 's/;/; /g')"
  [ "$check" = 1 ] || [ -s "$runs" ] || [ "${#required_checks[@]}" = 0 ] || reasons+=("no check run on the head ${head:0:7}")                                                                                                          # rule: checks-none
  [ -z "$not_success" ] || reasons+=("check runs on the head ${head:0:7} that are not completed with the conclusion success (skipped is accepted for a check that the settings let skip): $not_success") # rule: checks-state
  if [ "$check" = 1 ]; then
    pending="$(jq -r 'select(.status != "completed") | "\(.name) (\(.status))"' "$runs" | paste -sd';' - | sed 's/;/; /g')"
    for req in ${required_checks[@]+"${required_checks[@]}"}; do
      jq -e --arg n "$req" 'select(.name == $n)' "$runs" >/dev/null 2>&1 || pending="${pending:+$pending; }$req (no run yet)"
    done
    if [ "$merged" = 1 ] && [ -n "$pending" ]; then
      reasons+=("check runs on the head ${head:0:7} that were not completed at the merge: $pending") # rule: checks-pending-then
      pending=""
    fi
  else
    if [ -s "$runs" ]; then
      for req in ${required_checks[@]+"${required_checks[@]}"}; do
        jq -e --arg n "$req" 'select(.name == $n)' "$runs" >/dev/null 2>&1 || reasons+=("no run of the required check $req on the head ${head:0:7}") # rule: checks-required
      done
    fi
  fi
fi

# ---------- the changelog: every merged PR but this one is listed (Process P-4 § 5 (1)) ----------

# A Rules edition PR is not asked for it ($edition is set with the files of the PR).
if [ "$pr_ok" = 1 ] && [ "${edition:-0}" = 0 ] && [ "$changelog_mode" != none ]; then
  # The file is read as the merge will leave it: at the test merge commit that GitHub keeps for an
  # open PR (merge_commit_sha of the PR object). Its parents must be the head this script read,
  # else the commit belongs to an earlier head and says nothing about this one.
  merge_commit="$(jq -r '.merge_commit_sha // ""' <<<"$pr_json")"
  merge_ok=0
  if ! [[ "$merge_commit" =~ ^[0-9a-f]{40}$ ]]; then
    reasons+=("cannot read the merge result of PR #$pr (merge_commit_sha: ${merge_commit:-none}): GitHub has not tested the merge yet, or the PR conflicts with the default branch") # rule: merge-result-sha
  elif ! mc_json="$(gh api "repos/$repo/commits/$merge_commit" 2>&1)" || ! jq -e '.parents | type == "array"' >/dev/null 2>&1 <<<"$mc_json"; then
    reasons+=("cannot read the merge result ${merge_commit:0:7} of PR #$pr: $mc_json") # rule: merge-result-read
  elif [ "$merged" = 1 ]; then
    merge_ok=1 # the merge commit itself
  elif ! jq -e --arg h "$head" '[.parents[].sha] | index($h) != null' >/dev/null 2>&1 <<<"$mc_json"; then
    reasons+=("the merge result ${merge_commit:0:7} of PR #$pr does not have the head ${head:0:7} as a parent: GitHub has not tested the current head yet; try again in a minute") # rule: merge-result-head
  else
    merge_ok=1
  fi

  changelog_text=""
  changelog_ok=0
  if [ "$merge_ok" = 1 ]; then
    # The contents API answers up to 1 MB with the file in base64 (with line breaks); above that it
    # answers no content, and no encoding "base64", which is refused here like any other read that
    # fails. A file that was read and is empty is a broken rule of its own.
    if cl_json="$(gh api "repos/$repo/contents/CHANGELOG.md?ref=$merge_commit" 2>&1)" &&
      cl_b64="$(jq -er 'select(.encoding == "base64") | .content' <<<"$cl_json" 2>/dev/null)" &&
      changelog_text="$(tr -d '\n' <<<"$cl_b64" | base64 -d 2>/dev/null)"; then
      if [ -n "$changelog_text" ]; then
        changelog_ok=1
      else
        reasons+=("CHANGELOG.md at the merge result ${merge_commit:0:7} is empty: it names each merged PR (Process P-4 § 5 (1))") # rule: changelog-empty
      fi
    else
      reasons+=("cannot read CHANGELOG.md at the merge result ${merge_commit:0:7}: $cl_json") # rule: changelog-read
    fi
  fi

  # A PR that merged after this PR was started is not asked for here: a new head for
  # every PR merged meanwhile (a new CI run and a new review) would never end while many sessions
  # merge, and a records PR that adds such a line would itself be a PR whose line the next one lacks.
  # Its line is left to the next PR, which sees it merged before its own first commit.
  # The date of the PR is the earliest committer date among its commits (its first commit, the
  # empty claim commit, which a session never rewrites).
  first_date="$(jq -rs 'map(.commit.committer.date // empty) | min // empty' "${commits:-/dev/null}" 2>/dev/null | head -n 1)"
  iso_re='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]+Z$'
  [[ "$first_date" =~ $iso_re ]] || reasons+=("cannot read the date of the first commit of PR #$pr (got: ${first_date:-none})") # rule: head-date

  # The merged PRs: the 100 closed PRs updated last, which holds every PR merged in a long while
  # (the changelog lists every merged PR, so an older one is not missed in practice). The updates since
  # the merge of a merged PR have moved the PRs of its time down the list: for it the list is read until
  # it reaches back to its first commit and holds 100 PRs that had merged by its own merge, and the 100
  # of them that merged last are judged.
  merged_numbers=""
  closed_ok=0
  closed="$work/closed.jsonl"
  : >"$closed"
  page=1
  # The list must be an array of objects with a positive whole number and a merged_at key that
  # holds a string or null (the real API always has both); any other shape is refused, so a
  # half-read list is never taken for a shorter one.
  shape='type == "array" and all(.[]; type == "object" and has("merged_at") and (.number | type == "number" and . >= 1 and . == floor) and (.merged_at == null or (.merged_at | type == "string")))'
  while :; do
    if ! closed_json="$(gh api "repos/$repo/pulls?state=closed&sort=updated&direction=desc&per_page=100&page=$page" 2>&1)" ||
      ! jq -e "$shape" >/dev/null 2>&1 <<<"$closed_json"; then
      reasons+=("cannot read the closed PRs of $repo (page $page): $closed_json") # rule: closed-read
      break
    fi
    jq -c '.[]' <<<"$closed_json" >>"$closed"
    closed_ok=1 # a list with no merged PR in it is an answer too: nothing to check
    { [ "$merged" = 1 ] && [ "$(jq 'length' <<<"$closed_json")" -ge 100 ]; } || break
    reached="$(jq -r 'last | .updated_at | strings' <<<"$closed_json")"
    if ! [[ "$reached" =~ $iso_re ]]; then
      reasons+=("cannot read the closed PRs of $repo far enough back: page $page has no time of its last update") # rule: closed-reach
      closed_ok=0
      break
    fi
    # shellcheck disable=SC2016 # the jq program is single-quoted on purpose
    by_then="$(jq -s --arg until "$until" 'map(select(.merged_at != null and .merged_at <= $until) | .number) | unique | length' "$closed")"
    ! { [[ "$reached" < "$first_date" ]] && [ "$by_then" -ge 100 ]; } || break
    page=$((page + 1))
  done
  if [ "$closed_ok" = 1 ]; then
    # Pages are read whole, so the list of a merged PR can hold more PRs than its merge judged.
    # shellcheck disable=SC2016 # the jq program is single-quoted on purpose
    merged_numbers="$(jq -rs --argjson self "$pr" --arg until "$until" 'map(select(.merged_at != null and .number != $self and ($until == "" or .merged_at <= $until)))
      | unique_by(.number) | sort_by(.merged_at) | .[-100:] | sort_by(.number)[] | "\(.number) \(.merged_at)"' "$closed")"
  fi

  if [ "$changelog_ok" = 1 ] && [ "$closed_ok" = 1 ] && [[ "$first_date" =~ $iso_re ]]; then
    missing=""
    while read -r n merged_at; do
      [[ "$n" =~ ^[0-9]+$ ]] || continue
      [[ "$merged_at" < "$first_date" ]] || continue # merged after the first commit was made
      # A line names a PR as #N, followed by anything but a digit (so #15 is not #5, nor #50 #5):
      # lines end in (#N), (PR #N), (PRs #N and #M) or (#N, #M).
      # With by_day the line links the PR.
      if [ "$changelog_mode" = by_day ]; then line_re="/pull/$n\\)"; else line_re="#$n([^0-9]|\$)"; fi
      grep -qE -- "$line_re" <<<"$changelog_text" || missing+="#$n, "
    done <<<"$merged_numbers"
    missing="${missing%, }"
    [ -z "$missing" ] || reasons+=("CHANGELOG.md at the merge result has no line that names the merged PRs $missing (merged before the first commit of this PR was made); add their lines in this PR (Process P-4 § 5 (1))") # rule: changelog
  fi

  # The day of a line (by_day): the changelog lists a merged PR under "### Merged pull requests,
  # <day>", the UTC day of its merge. A line under another day is refused; a PR with no line under
  # such a section is not judged here (the rule above asks for its line), and a PR listed under
  # several days is right if one of them is its day. The PR being merged is judged by the UTC day
  # of the clock now, which is the day its merge will have.
  if [ "$changelog_mode" = by_day ] && [ "$changelog_ok" = 1 ] && [ "$closed_ok" = 1 ]; then
    listed="$(awk '
      /^#/ { day = ""; if (match($0, /^### Merged pull requests, [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9][[:space:]]*$/)) { day = $NF } next }
      day != "" { line = $0; while (match(line, /\/pull\/[0-9]+\)/)) { print substr(line, RSTART + 6, RLENGTH - 7), day; line = substr(line, RSTART + RLENGTH) } }
    ' <<<"$changelog_text")"
    today="$(date -u +%F)"
    [ "$merged" = 0 ] || today="${until%%T*}"
    wrong_day=""
    while read -r n merged_at; do
      [[ "$n" =~ ^[0-9]+$ ]] || continue
      days="$(awk -v n="$n" '$1 == n { print $2 }' <<<"$listed" | sort -u)"
      [ -n "$days" ] || continue
      merged_day="${merged_at%%T*}"
      grep -qxF -- "$merged_day" <<<"$days" || wrong_day+="#$n is under $(paste -sd' ' - <<<"$days" | sed 's/ / and /g'), merged $merged_day; "
    done <<<"$merged_numbers"
    own_days="$(awk -v n="$pr" '$1 == n { print $2 }' <<<"$listed" | sort -u)"
    if [ -n "$own_days" ] && ! grep -qxF -- "$today" <<<"$own_days"; then
      wrong_day+="#$pr (this PR) is under $(paste -sd' ' - <<<"$own_days" | sed 's/ / and /g'), merges $today; "
    fi
    wrong_day="${wrong_day%; }"
    [ -z "$wrong_day" ] || reasons+=("CHANGELOG.md at the merge result lists merged PRs under another day than the UTC day of their merge: $wrong_day (Process P-4 § 5 (1))") # rule: changelog-day
  fi
fi

# ---------- the records: STATUS.md, its Next step, and slip entries, for each set of the settings ----------

# at_head PATH: the file at the head in $text and in $work/file; $got is ok, missing (the API says
# 404) or unreadable, and $answer is what the API said
at_head() {
  local path b64
  path="$(jq -rn --arg p "$1" '$p | split("/") | map(@uri) | join("/")')"
  text=""
  got=unreadable
  if answer="$(gh api "repos/$repo/contents/$path?ref=$head" 2>&1)"; then
    if b64="$(jq -er 'select(.encoding == "base64") | .content' <<<"$answer" 2>/dev/null)" &&
      tr -d '\n' <<<"$b64" | base64 -d >"$work/file" 2>/dev/null; then
      text="$(cat "$work/file")"
      got=ok
    fi
  elif grep -qF '(HTTP 404)' <<<"$answer"; then
    got=missing
  fi
}
# changed PATH: the PR changes the file, by either name of a rename
changed() {
  [ -n "$1" ] && jq -s -e --arg p "$1" 'any(.[]; .filename == $p or .previous_filename == $p)' "$files" >/dev/null 2>&1
}

# judge_records STATUS BACKLOG DONE PREFIX...: one set of records (an empty path is a file the
# project does not keep).
#
# STATUS.md: a PR that changes it leaves it, at its head, in the form of Process P-9 § 6 (2)
# (check-status.sh), with a "Last update: YYYY-MM-DD" that is not before the day of the PR's first
# commit, the claim (P-9 § 6 (4)). The date is compared as written, with no time zone: a date in the
# zone of the session is never earlier than the UTC date of the commit in the zones east of UTC
# where our sessions run. A file that is gone or unreadable refuses.
#
# The Next step: a PR that marks an entry done leaves no ID of it in the "## Next step" of STATUS.md
# at its head, which holds only what lies ahead (P-9 § 6 (3) and (4)). The entries it marks done are
# the lines of the patches of the done file and the backlog that start "+- **[DONE] <ID>**" and whose
# ID has no removed line of the same form (a changed or moved old entry is not a new one). A patch
# that GitHub leaves out, as it does for a large change, refuses; a file that is only renamed has none. The IDs of the Next step (the
# section from its heading to the next "## " heading or the end of the file) are read one by one and
# as ranges of one prefix and phase ("PBI-1.79 to PBI-1.84", compared by number and never expanded);
# a range with a reversed end or ends in two phases names its two IDs only. An ID may end in one small
# letter: PBI-3.3a is another entry than PBI-3.3, and comes after it in a range. A head with no
# STATUS.md, or one with no Next step, is not judged; a STATUS.md that cannot be read refuses.
#
# The backlog: a PR that changes it leaves no open entry with a measure that is not made and no due
# date in its notes (P-8 § 7 (4), check_backlog_slips.py), and no line of "Waiting for Adam" without
# Clead's recommendation or without an entry, of any project's prefix (P-9 § 3 (1),
# check_waiting.py). A backlog that is gone is not judged.
#
# An open PR is held to the rule on the lines for Adam whatever the day. The moment below bounds
# --merged alone: a PR that merged before it is not held to that rule, or the weekly report would
# name the PRs from before the rule (PO-344).
waiting_merged_from='2026-12-28T00:00:00Z'
judge_records() {
  local status="$1" backlog="$2" done_file="$3" prefixes line status_changed=0 status_text="" status_got="" status_answer=""
  local claim_day last_update form nopatch marked="[]" marked_ok=0 named named_list slips slips_rc waiting waiting_rc
  shift 3
  prefixes="$(IFS='|' && echo "$*")"
  changed "$status" && status_changed=1

  # shellcheck disable=SC2016 # the jq program is single-quoted on purpose
  local marked_prog='
    def entries($sign):
      map(select(startswith($sign)) | .[1:] | capture("^- \\*\\*\\[DONE\\] (?<id>(" + $prefixes + ")-([A-Za-z0-9]+\\.)?[0-9]+[a-z]?)\\*\\*") | .id);
    [.[] | select(.filename == $done_file or .filename == $backlog) | .patch // "" | split("\n")] | add // []
    | . as $l
    | ($l | entries("-")) as $gone
    | reduce ($l | entries("+"))[] as $i ([]; if index($i) != null or ($gone | index($i)) != null then . else . + [$i] end)'
  if [ -n "$status" ]; then
    nopatch="$(jq -s -r --arg done_file "$done_file" --arg backlog "$backlog" '[.[] | select((.filename == $done_file or .filename == $backlog) and ((.patch | type) != "string") and .changes != 0) | .filename] | join(", ")' "$files" 2>&1)" ||
      nopatch="unreadable: $nopatch"
    if [ -n "$nopatch" ]; then
      reasons+=("the patch of $nopatch is not in the files of PR #$pr (GitHub leaves it out of a large change), so the entries the PR marks done cannot be read and the Next step of $status cannot be checked against them (Process P-9 § 6 (4))") # rule: done-patch
    elif ! marked="$(jq -s -c --arg prefixes "$prefixes" --arg done_file "$done_file" --arg backlog "$backlog" "$marked_prog" "$files" 2>&1)" || ! jq -e 'type == "array"' >/dev/null 2>&1 <<<"$marked"; then
      reasons+=("cannot read the entries that PR #$pr marks done: $marked") # rule: done-judge
      marked="[]"
    else
      marked_ok=1
    fi
    if [ "$status_changed" = 1 ] || [ "$marked" != "[]" ]; then
      at_head "$status"
      status_text="$text" status_got="$got" status_answer="$answer"
    fi
  fi

  if [ "$status_changed" = 1 ]; then
    claim_day="$(jq -rs 'map(.commit.committer.date // empty) | min // empty' "${commits:-/dev/null}" 2>/dev/null | head -n 1)"
    claim_day="${claim_day:0:10}"
    if ! [[ "$claim_day" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
      reasons+=("cannot read the date of the first commit of PR #$pr, so the Last update of $status cannot be checked (got: ${claim_day:-none})") # rule: status-date
    elif [ "$status_got" = ok ]; then
      last_update="$(sed -n 's/^Last update: \([0-9]\{4\}-[0-9]\{2\}-[0-9]\{2\}\)[[:space:]]*$/\1/p' <<<"$status_text" | head -n 1)"
      if [ -n "$last_update" ] && [[ "$last_update" < "$claim_day" ]]; then
        reasons+=("$status at the head says Last update: $last_update, before $claim_day, the day PR #$pr was claimed: a PR that changes it sets the date (Process P-9 § 6 (4))") # rule: status-update
      fi
      if ! form="$(bash "$here/check-status.sh" "$work/file" "$status" 2>&1)"; then
        [[ "$form" == *"check-status: $status: "* ]] || reasons+=("cannot judge the form of $status: $form") # rule: status-form-judge
        while IFS= read -r line; do
          case "$line" in "check-status: $status: "*) reasons+=("the form of ${line#check-status: } (Process P-9 § 6 (2))") ;; esac # rule: status-form
        done <<<"$form"
      fi
    else
      reasons+=("cannot read $status at the head ${head:0:7}: ${status_answer:-no answer}") # rule: status-read
    fi
  fi

  # A STATUS.md that the rule above has already refused as unreadable is not refused a second time.
  if [ "$marked_ok" = 1 ] && [ "$marked" != "[]" ]; then
    if [ "$status_got" = unreadable ]; then
      [ "$status_changed" = 1 ] || reasons+=("cannot read $status at the head ${head:0:7}, so its Next step cannot be checked against the entries PR #$pr marks done (Process P-9 § 6 (4)): ${status_answer:-no answer}") # rule: done-status-read
    elif [ "$status_got" = ok ]; then
      # shellcheck disable=SC2016 # the jq program is single-quoted on purpose
      local named_prog='
        def id($x; $p; $n): "(?<" + $x + ">" + $prefixes + ")-((?<" + $p + ">[A-Za-z0-9]+)\\.)?(?<" + $n + ">[0-9]+([a-z]\\b)?)";
        def order: capture("^(?<digits>[0-9]+)(?<letter>[a-z]?)$") | [(.digits | tonumber), .letter];
        def ids: [capture("(?<![A-Za-z0-9])" + id("x"; "p"; "n"); "g") | {x, p, n: (.n | order)}];
        def ranges: [capture("(?<![A-Za-z0-9])" + id("x"; "p"; "a") + "\\s+to\\s+" + id("y"; "q"; "b"); "g")
          | select(.x == .y and .p == .q) | {x, p, a: (.a | order), b: (.b | order)}];
        ($text | split("\n") | map(rtrimstr("\r"))) as $lines
        | (first(range(0; $lines | length) | select($lines[.] | test("^## Next step[ \t]*$"))) // null) as $i
        | if $i == null then empty
          else
            $lines[$i + 1:] as $rest
            | (first(range(0; $rest | length) | select($rest[.] | startswith("## "))) // ($rest | length)) as $n
            | ($rest[:$n] | join("\n")) as $section
            | ($section | ids) as $singles
            | ($section | ranges) as $spans
            | $marked[]
            | . as $id
            | ($id | capture("^" + id("x"; "p"; "n") + "$") | {x, p, n: (.n | order)}) as $e
            | select(($singles | any(. == $e)) or ($spans | any(.x == $e.x and .p == $e.p and .a <= $e.n and $e.n <= .b)))
          end'
      if ! named="$(jq -n -r --arg prefixes "$prefixes" --arg text "$status_text" --argjson marked "$marked" "$named_prog" 2>&1)"; then
        reasons+=("cannot read the Next step of $status at the head ${head:0:7}: $named") # rule: done-status-judge
      elif [ -n "$named" ]; then
        named_list="$(paste -sd, - <<<"$named" | sed 's/,/, /g')"
        reasons+=("the Next step of $status still names $named_list, which PR #$pr marks done in ${done_file:-$backlog}: the Next step holds only what lies ahead, so a PR that marks an entry done takes it out of it (Process P-9 § 6 (4))") # rule: done-status-named
      fi
    fi
  fi

  if changed "$backlog"; then
    at_head "$backlog"
    if [ "$got" = unreadable ]; then
      reasons+=("cannot read $backlog at the head ${head:0:7}, so its slip entries and its lines for Adam cannot be checked (Process P-8 § 7 (4), P-9 § 3 (1)): ${answer:-no answer}") # rule: slips-read
    elif [ "$got" = ok ]; then
      slips="$(python3 -I -B "$here/check_backlog_slips.py" "$work/file" "$backlog" "$@" 2>&1)"
      slips_rc=$?
      if [ "$slips_rc" = 1 ]; then
        while IFS= read -r line; do
          case "$line" in
            "check-backlog-slips: problems:"*) ;;
            *) reasons+=("$backlog: ${line#check-backlog-slips: } (Process P-8 § 7 (4))") ;; # rule: slips
          esac
        done <<<"$slips"
      elif [ "$slips_rc" != 0 ]; then
        reasons+=("cannot judge the slip entries of $backlog: $slips") # rule: slips-judge
      fi
      if [ -z "$until" ] || [[ ! "$until" < "$waiting_merged_from" ]]; then
        waiting="$(python3 -I -B "$here/check_waiting.py" "$work/file" ${every_prefix[@]+"${every_prefix[@]}"} 2>&1)"
        waiting_rc=$?
        if [ "$waiting_rc" = 1 ]; then
          while IFS= read -r line; do
            reasons+=("$backlog: \"Waiting for Adam\", $line (Process P-9 § 3 (1))") # rule: waiting
          done <<<"$waiting"
        elif [ "$waiting_rc" != 0 ]; then
          reasons+=("cannot judge the lines of $backlog that wait for Adam: $waiting") # rule: waiting-judge
        fi
      fi
    fi
  fi
}

mapfile -t every_prefix < <(jq -r '[.[].records[].prefixes[]] | unique[]' "${settings_file:-$here/projects.json}")
if [ "$pr_ok" = 1 ] && [ "${files_ok:-0}" = 1 ]; then
  while IFS= read -r record_set; do
    mapfile -t record < <(jq -r '(.status // ""), (.backlog // ""), (.done // ""), .prefixes[]' <<<"$record_set")
    judge_records "${record[@]}"
  done < <(jq -c '.records[]' <<<"$settings")
fi

# ---------- the comments of the PR, and the approval when it changes more than the records files ----------

if [ "$pr_ok" = 1 ]; then
  [ -n "$author" ] || reasons+=("cannot read the account that opened PR #$pr, so its comments cannot be judged") # rule: author
  cmts="$work/comments.jsonl"
  : >"$cmts"
  cmts_ok=1
  page=1
  while :; do
    if ! resp="$(gh api "repos/$repo/issues/$pr/comments?per_page=100&page=$page" 2>&1)" || ! jq -e 'type == "array"' >/dev/null 2>&1 <<<"$resp"; then
      reasons+=("cannot read the comments of PR #$pr (page $page): $resp") # rule: comments-read
      cmts_ok=0
      break
    fi
    # shellcheck disable=SC2016 # the jq program is single-quoted on purpose
    if ! jq -c --arg until "$until" '.[] | select($until == "" or ((.created_at // "") <= $until))' <<<"$resp" >>"$cmts" 2>/dev/null; then
      reasons+=("cannot read the times of the comments of PR #$pr (page $page)") # rule: comments-read
      cmts_ok=0
      break
    fi
    [ "$(jq 'length' <<<"$resp")" -ge 100 ] || break
    page=$((page + 1))
    if [ "$page" -gt 50 ]; then
      reasons+=("the comments endpoint went on for 50 pages; stopped reading") # rule: comments-cap
      cmts_ok=0
      break
    fi
  done
  # Every comment of the account that opened the PR names the session by link and ID (Process P-2
  # § 4 (5)); comments of other accounts, and comments with no account, are not asked for it.
  if [ "$cmts_ok" = 1 ] && [ -n "$author" ]; then
    bare="$(jq -s -r --arg a "$author" --arg link "$link_re" --arg uuid "$uuid_re" '[.[] | select((.user.login? // "") == $a) | select(((.body // "") | test($link)) and ((.body // "") | test($uuid)) | not)] | length' "$cmts" 2>&1)"
    if ! [[ "$bare" =~ ^[0-9]+$ ]]; then
      reasons+=("cannot judge the comments of PR #$pr: $bare") # rule: comments-judge
    else
      [ "$bare" = 0 ] || reasons+=("$bare comment(s) of the account $author on PR #$pr hold no session link or no session ID in UUID form (Process P-2 § 4 (5))") # rule: comment-session
    fi
  fi
  # A merge of main that resolved conflicts is stated on the PR (Process P-2 § 7 (3)): a
  # merge commit of the PR (two or more parents) whose message holds the "# Conflicts:" block that
  # git leaves when a merge stopped on conflicts (the lines "#", a tab and the path, after it, up to
  # the first line that is not one) needs a text of the PR that holds the word "conflict" (any
  # letter case) and every path of the list: the description, or a comment of the account that
  # opened the PR, one text for the word and all the paths. A path is named when it stands between
  # characters that cannot belong to a path (the rule of tools/claim-check/check.py in the product
  # office), so docs/BACKLOG.md names neither BACKLOG.md nor docs/BACKLOG-DONE.md. A merge commit
  # with no such list is not judged: the API cannot show whether a hand-made merge had conflicts.
  # It is judged only on a commit list and a comment list that were read whole; a commit with no list
  # of parents or no message that is a string refuses, and so does a jq failure, so that an empty
  # result never comes from an error. A Rules edition PR is judged too: this is no claim rule.
  if [ "$cmts_ok" = 1 ] && [ -n "$author" ] && [ "${commits_ok:-0}" = 1 ]; then
    conflict_shape='all(.[]; ((.parents | type) == "array") and ((.commit.message | type) == "string"))'
    # shellcheck disable=SC2016 # the jq program is single-quoted on purpose
    conflict_prog='
      def named($t; $p):
        $t | test("(?<![\\w./-])" + ($p | gsub("(?<c>[!-/:-@\\[-`{-~])"; "\\" + .c)) + "(?![\\w/-]|\\.[\\w-])");
      def listed:
        (.commit.message | split("\n") | map(rtrimstr("\r"))) as $l
        | ($l | index("# Conflicts:")) as $i
        | if $i == null then []
          else $l[$i + 1:] as $rest
            | (($rest | map(startswith("#\t")) | index(false)) // ($rest | length)) as $n
            | $rest[:$n] | map(.[2:]) | map(select(length > 0))
          end;
      ([$body] + [$cm[] | select((.user.login? // "") == $a) | .body | strings]) as $texts
      | .[]
      | select((.parents | length) >= 2)
      | {sha: .sha[0:7], paths: listed}
      | select((.paths | length) > 0)
      | . as $m
      | ($texts | map(select((ascii_downcase | contains("conflict")) and (. as $t | $m.paths | all(. as $p | named($t; $p)))))) as $stated
      | select(($stated | length) == 0)
      | ($m.paths | map(select(. as $p | ($texts | any(named(.; $p))) | not))) as $unnamed
      | "merge commit \($m.sha) of PR #\($pr) resolved conflicts and the PR does not state it: "
        + (if ($unnamed | length) > 0
           then "no text of its description or of the comments of \($a) names \($unnamed | join(", ")); it must say so, with the word \"conflict\" and every file, in one text (Process P-2 § 7 (3))"
           else "no single text of its description or of the comments of \($a) holds the word \"conflict\" and all of: \($m.paths | join(", ")) (Process P-2 § 7 (3))"
           end)'
    if ! jq -s -e "$conflict_shape" "$commits" >/dev/null 2>&1; then
      reasons+=("cannot judge the merge commits of PR #$pr: a commit has no list of parents or no message that is a string") # rule: conflict-merge-judge
    elif ! conflict_out="$(jq -s -r --arg body "$body" --arg a "$author" --arg pr "$pr" --slurpfile cm "$cmts" "$conflict_prog" "$commits" 2>&1)"; then
      reasons+=("cannot judge the merge commits of PR #$pr: $conflict_out") # rule: conflict-merge-judge
    else
      while IFS= read -r conflict_line; do
        [ -z "$conflict_line" ] || reasons+=("$conflict_line") # rule: conflict-merge-stated
      done <<<"$conflict_out"
    fi
  fi

  # A Crog review: comment counts only when GitHub says its author is the owner, a member or a
  # collaborator of the repository; a stranger's comment, or one with no association,
  # is neither a verdict nor a reason to refuse. Everything below that reads a verdict uses this.
  reviewer='select((.author_association? // "") | IN("OWNER", "MEMBER", "COLLABORATOR"))'
  # Every Crog review: comment has a threat model (Process P-3 § 3 (1)), on every PR that has one.
  # On a PR that needs a review the latest is judged below as its own reason, so only the earlier
  # ones are counted here.
  if [ "$cmts_ok" = 1 ]; then
    if [ -n "${gated:-}" ]; then slice='.[:-1]'; else slice='.'; fi
    no_threat="$(jq -s -r "[.[] | $reviewer | select((.body // \"\") | startswith(\"Crog review:\"))] | sort_by(.created_at) | $slice | map(select((.body // \"\") | test(\"threat model\"; \"i\") | not)) | length" "$cmts" 2>&1)"
    if ! [[ "$no_threat" =~ ^[0-9]+$ ]]; then
      reasons+=("cannot judge the Crog review: comments of PR #$pr: $no_threat") # rule: verdict-threat-judge
    else
      [ "$no_threat" = 0 ] || reasons+=("$no_threat Crog review: comment(s) of PR #$pr hold no statement of the threat model (Process P-3 § 3 (1))") # rule: verdict-threat-earlier
    fi
  fi
  unraised_from='2026-12-27T00:00:00Z' # the first moment of the rule verdict-unraised
  if [ "$cmts_ok" = 1 ] && [ -n "${gated:-}" ]; then
    verdict="$(jq -s -c "[.[] | $reviewer | select((.body // \"\") | startswith(\"Crog review:\"))] | sort_by(.created_at) | last // empty" "$cmts")"
    [ -n "$verdict" ] || [ "$wording" = 1 ] || reasons+=("PR #$pr changes files that need a review ($gated) and has no Crog review: comment") # rule: verdict-none
    if [ -n "$verdict" ]; then
      vbody="$(jq -r '.body' <<<"$verdict")"
      vtime="$(jq -r '.created_at // ""' <<<"$verdict")"
      case "$vbody" in "Crog review: APPROVE"*) ;; *) reasons+=("the latest Crog review: comment of PR #$pr is not an APPROVE") ;; esac # rule: verdict-approve
      grep -qF -- "${head:0:7}" <<<"$vbody" || reasons+=("the latest Crog review: comment does not name the head ${head:0:7}")          # rule: verdict-head
      [[ "$vbody" =~ $link_re ]] || reasons+=("the latest Crog review: comment has no session link")                                    # rule: verdict-link
      [[ "$vbody" =~ $uuid_re ]] || reasons+=("the latest Crog review: comment has no session ID in UUID form")                         # rule: verdict-uuid
      grep -qiF -- "threat model" <<<"$vbody" || reasons+=("the latest Crog review: comment holds no statement of the threat model")    # rule: verdict-threat
      # What the reviewer saw and left out stands in the verdict, or that there is nothing (PO-264). Of the
      # line that opens the section only its marks, quotes and number may stand before the words. The
      # verdicts from before the rule are not held to it, or the weekly report would name each of their PRs.
      { [[ "$vtime" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]+Z$ ]] && [[ "$vtime" < "$unraised_from" ]]; } || grep -qiE -- '^[^[:alpha:]]*seen and not raised' <<<"$vbody" || reasons+=("the latest Crog review: comment has no section \"Seen and not raised\" (Process P-3 § 3 (10))") # rule: verdict-unraised
      last_ci="$(jq -r 'select(.name != "description") | .completed_at // empty' "$runs" 2>&1 | sort | tail -n 1)"
      { [ ! -s "$runs" ] || [ -n "${pending:-}" ] || { [[ "$last_ci" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]+Z$ ]] && [[ "$vtime" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]+Z$ ]] && ! [[ "$vtime" < "$last_ci" ]]; }; } || reasons+=("the latest Crog review: comment was posted at $vtime, not after the last check run of the head finished ($last_ci)") # rule: verdict-after-ci
    fi
  fi
fi

# ---------- --merged: the trailers of the merge commit ----------

if [ "$merged" = 1 ]; then
  merge_commit="$(jq -r '.merge_commit_sha // ""' <<<"$pr_json" 2>/dev/null)"
  if ! merge_json="$(gh api "repos/$repo/git/commits/$merge_commit" 2>&1)" || ! merge_text="$(jq -er '.message | strings' <<<"$merge_json" 2>/dev/null)"; then
    reasons+=("cannot read the merge commit ${merge_commit:-(none)} of PR #$pr: $merge_json") # rule: merged-read
  else
    # Only the trailers at the end count: the message GitHub proposes for a squash by hand quotes the
    # commits of the branch, their trailers included, above a line of dashes. The last lines are read
    # upwards as long as they are trailers or blank, since GitHub puts a blank line before the
    # Co-authored-by: that it adds.
    merge_text="$(tac <<<"$merge_text" | awk '/^[[:space:]]*$/ { next } /^[A-Za-z][A-Za-z0-9-]*:[[:space:]]/ { print; next } { exit }')"
    grep -qE "$sid_re" <<<"$merge_text" || reasons+=("the merge commit ${merge_commit:0:7} has no Session-ID: trailer line with a UUID at its end (Process P-2 § 4 (5))")                # rule: merged-sid
    grep -qE "$cs_re" <<<"$merge_text" || reasons+=("the merge commit ${merge_commit:0:7} has no Claude-Session: trailer line with a session link at its end (Process P-2 § 4 (5))") # rule: merged-link
  fi
fi

# ---------- the comments of other sessions ----------

# No tool tells a session of a comment on its PR, so the merge waits until it has read what another
# session wrote there: a comment of an own session links it (Process P-2 § 5 (6), PO-333). A comment is of
# the session that it names last, where it is signed. Own is a session that a commit of the PR names, that
# takes the claim over in a comment, or that merges, which --check does not know; all of them post from the
# account that opened the PR. A comment takes the claim over when it begins with the words of P-2 § 6 (4):
# elsewhere they can stand in a condition, a question or a quote. A verdict signs for the session that
# started the reviewer. Comments from before the rule are not held to it, or the weekly report would name
# each of their PRs; one whose time cannot be read is.
heard_from='2026-12-28T00:00:00Z' # the first moment of the rule comment-heard
if [ "${cmts_ok:-0}" = 1 ] && [ "${commits_ok:-0}" = 1 ] && [ -n "$author" ]; then
  # shellcheck disable=SC2016 # the jq program is single-quoted on purpose
  heard_prog='
    def signer: [(.body // "") | scan($link)] | last;
    def takes_over: (.body // "") | test("\\A\\s*This session takes (the|this) (claim|PR) over\\b");
    def early: ((.created_at | strings | select(test("\\A[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]+Z\\z"))) // $from) < $from;
    [$cm[] | select((.user.login? // "") == $a)] as $said
    | ([.[].commit.message | split("\n")[] | select(startswith("Claude-Session: ")) | scan($link)]
       + [$said[] | select(takes_over) | signer // empty]
       + [$merging | scan($link)]) as $own
    | def ours: signer | IN($own[]);
      $said[]
    | select(signer != null and (ours | not) and (early | not) and ((.body | startswith("Crog review:")) | not))
    | . as $c
    | select(any($said[]; ours and (.body | test("#issuecomment-\($c.id)\\b"))) | not)
    | "\(.html_url) (\(signer))"'
  if ! heard_out="$(jq -s -r --arg link "$link_re" --arg a "$author" --arg from "$heard_from" --arg merging "$session_link${merge_text:-}" --slurpfile cm "$cmts" "$heard_prog" "$commits" 2>&1)"; then
    reasons+=("cannot judge the comments of other sessions on PR #$pr: $heard_out") # rule: comment-heard-judge
  else
    while IFS= read -r unheard; do
      [ -z "$unheard" ] || reasons+=("PR #$pr holds a comment of another session that no comment of its own session links: $unheard. Read it, and post a comment that links it and says what becomes of it (Process P-2 § 5 (6))") # rule: comment-heard
    done <<<"$heard_out"
  fi
fi

# ---------- --check and --merged: one line, nothing merged ----------

if [ "$check" = 1 ]; then
  head_out="$head"
  [[ "$head_out" =~ ^[0-9a-f]{40}$ ]] || head_out="-"
  if [ "${#reasons[@]}" -gt 0 ]; then
    for r in "${reasons[@]}"; do
      echo "error: $r" >&2
    done
    [ "$merged" = 1 ] || echo "refused: nothing was merged (${#reasons[@]} reason(s))" >&2
    if [ "${#reasons[@]}" = 1 ]; then desc="1 reason: ${reasons[0]}"; else desc="${#reasons[@]} reasons: ${reasons[0]}"; fi
    state_out=failure
    rc_out=1
    if [ "$merged" = 1 ]; then
      # The reason of every read that failed, and of an answer that cannot be judged, starts with
      # "cannot". A file that is not there (HTTP 404) was looked for and is a broken rule.
      gone_re='^cannot read [^ ]+ at the (head|merge result) .*\(HTTP 404\)'
      for r in "${reasons[@]}"; do
        [[ "$r" == "cannot "* ]] && ! [[ "$r" =~ $gone_re ]] || continue
        echo "not judged: $r" >&2
        desc="cannot be judged: $r"
        state_out=error
        rc_out=4
        break
      done
    fi
  elif [ -n "$pending" ]; then
    echo "pending: check runs of the head are not completed: $pending" >&2
    desc="check runs not completed: $pending"
    state_out=pending
    rc_out=3
  else
    echo "ok: no rule of the merge is broken for PR #$pr at ${head:0:7}; nothing was merged now" >&2
    desc="no rule of the merge is broken"
    state_out=success
    rc_out=0
  fi
  # one line of at most 140 bytes, the limit of a commit status description
  desc="$(printf '%s' "$desc" | LC_ALL=C tr '\n\r\t' '   ' | LC_ALL=C tr -d '\000-\037\177')"
  [ "${#desc}" -le 140 ] || desc="$(printf '%s' "$desc" | LC_ALL=C cut -c1-137)..."
  printf '%s %s %s\n' "$state_out" "$head_out" "$desc"
  exit "$rc_out"
fi

# ---------- refuse, all reasons together ----------

if [ "${#reasons[@]}" -gt 0 ]; then
  for r in "${reasons[@]}"; do
    echo "error: $r" >&2
  done
  echo "refused: nothing was merged (${#reasons[@]} reason(s))" >&2
  exit 1
fi

# ---------- the squash commit ----------

squash_title="$title (#$pr)"
msgfile="$work/commit-message"
printf '%s\n\nSession-ID: %s\nClaude-Session: %s\nCo-Authored-By: %s\n' "$body_text" "$sid" "$session_link" "$co_author" >"$msgfile"

if [ "$dry_run" = 1 ]; then
  echo "dry run: nothing was merged; PR #$pr of $repo at ${head:0:7} would be squash-merged with:" >&2
  printf '%s\n\n' "$squash_title"
  cat "$msgfile"
  exit 0
fi

if ! resp="$(gh api -X PUT "repos/$repo/pulls/$pr/merge" -f merge_method=squash -f "sha=$head" -f "commit_title=$squash_title" -F "commit_message=@$msgfile" 2>&1)"; then
  echo "error: GitHub refused the merge, nothing was merged: $resp" >&2
  exit 1
fi
merge_sha="$(jq -r '.sha // ""' <<<"$resp" 2>/dev/null)"
merged="$(jq -r '.merged // false' <<<"$resp" 2>/dev/null)"
if [ "$merged" != true ] || ! [[ "$merge_sha" =~ ^[0-9a-f]{40}$ ]]; then
  echo "error: the answer to the merge call does not say that the PR is merged (check PR #$pr of $repo before anything else): $resp" >&2
  exit 1
fi

# ---------- verify the merge commit ----------

if ! commit_json="$(gh api "repos/$repo/git/commits/$merge_sha" 2>&1)" || ! jq -e '.message | type == "string"' >/dev/null 2>&1 <<<"$commit_json"; then
  echo "error: the PR is already merged as commit $merge_sha, but the merge commit cannot be read to verify its trailers: $commit_json" >&2
  exit 1
fi
merge_msg="$(jq -r '.message' <<<"$commit_json")"
verify=()
grep -Fxq -- "Session-ID: $sid" <<<"$merge_msg" || verify+=("the Session-ID: trailer")                  # rule: verify-sid
grep -Fxq -- "Claude-Session: $session_link" <<<"$merge_msg" || verify+=("the Claude-Session: trailer") # rule: verify-link
if [ "${#verify[@]}" -gt 0 ]; then
  for v in "${verify[@]}"; do
    echo "error: the PR is already merged as commit $merge_sha, but its message lacks $v" >&2
  done
  exit 1
fi

echo "merged PR #$pr of $repo" >&2
echo "$merge_sha"
