#!/usr/bin/env bash
# Squash-merges a pull request through the GitHub REST API, with a squash message that this
# script builds, so that the session link and the Session-ID: trailer cannot be forgotten.
#
# Usage:
#   merge-pr.sh PR_NUMBER --session-link URL --message-file FILE
#               [--repo OWNER/REPO] [--co-author 'NAME <EMAIL>'] [--expect-head SHA] [--dry-run]
#   merge-pr.sh --check PR_NUMBER [--repo OWNER/REPO]
#
#   --check         reads the PR as for a merge and merges nothing (PBI-1.93, the lock): it needs
#                   no --session-link, --message-file or CLAUDE_CODE_SESSION_ID and refuses them,
#                   --co-author, --expect-head and --dry-run, and it leaves out the rules on those
#                   three. It judges the check runs of the head as a merge does (PBI-1.95), the
#                   `description` and `pack-*` runs, which main does not require, included. It prints
#                   each reason as an `error:` line on stderr and one line on stdout, `<state> <head
#                   SHA or -> <description of at most 140 characters>`, state success (exit 0),
#                   failure (exit 1) or pending (exit 3: no rule is broken, but a check run of the
#                   head is not completed or a required check has no run yet)
#   --session-link  the link of the session that merges (https://claude.ai/code/session_<id>)
#   --message-file  the body of the squash message, without trailers; it must not be empty and
#                   must not hold a Session-ID:, Claude-Session: or Co-Authored-By: line
#   --repo          default factoincognito/ai-project-template-v2
#   --co-author     default 'Claude Sonnet 5.5 <noreply@anthropic.com>'
#   --expect-head   the head that was reviewed, as 7 to 40 hexadecimal characters (the start of
#                   the SHA, either letter case); the script refuses when the head of the PR does
#                   not start with it, so a push after the review is not merged unseen
#   --dry-run       does everything except the merge call, and prints the title and the message
# The session ID is read from the environment variable CLAUDE_CODE_SESSION_ID (a UUID).
#
# Before it merges, it reads the PR and refuses, with one `error:` line for each reason and all
# reasons together, when:
#   - the PR is not open, is a draft, or its title starts with [claim];
#   - --expect-head is given and the head of the PR does not start with it;
#   - the title does not read <type>(<scope>): <summary>, the summary starting in lower case
#     (Process P-2 § 2 (3));
#   - the description lacks a session link or a session ID in UUID form (Process P-2 § 4 (5));
#   - a commit of the PR lacks a Session-ID: trailer line with a UUID, or a Claude-Session:
#     trailer line with a session link (a trailer line is any line of the message that is one);
#   - the number of commits it read is not the `commits` count of the PR object (the API lists
#     at most 250 commits of a PR, so on a larger PR the rest would go unchecked);
#   - the head commit has no check run, a run is not completed, a run is completed with a
#     conclusion other than success or skipped, a required check (build, bootstrapper-test: the
#     checks main requires, RULES.md L § 7 (2); and description, which RULES.md L § 14 (2) adds)
#     has no run on the head, or a required check's run
#     is not completed with the conclusion success. The Bootstrapper and pack jobs skip by
#     design, so a skipped run of another name is accepted; neutral, cancelled and failed are not;
#   - CHANGELOG.md, as the merge will leave it, has no line that names (`#N`) a merged PR other
#     than this one (Process P-4 § 5 (1)). The file is read at the test merge commit GitHub keeps
#     for the PR (`merge_commit_sha`), which must have the head as a parent; the merged PRs are
#     those among the 100 closed PRs updated last, those with a higher number than this PR's
#     included, but only those merged before the first commit of this PR was made, the earliest
#     committer date of its commits (a PR merged while this one was in work does not force a new
#     head; the next PR lists it). A merge result that is missing, stale or unreadable, a
#     changelog over 1 MB, a commit with no date and a list of closed PRs that cannot be read
#     refuse as well: the rule fails closed.
# It also refuses a PR whose branch is not <type>/<short-description> with a type of Process P-2
# § 1 (3) (or a name a tool assigns, claude/...), whose first commit holds files (it was not
# claimed first, Process P-2 § 4 (1)), whose title never started with [claim] (the timeline has no
# rename from a title that starts with it, Process P-2 § 4 (3)), which was a draft at some time (the
# timeline has a ready_for_review event, also when a PR was converted to draft and back, Process P-2
# § 4 (2); a timeline that cannot be read refuses, as for the claim marker), and, when it changes a file other
# than the records files (docs/BACKLOG.md, docs/BACKLOG-DONE.md, STATUS.md, CHANGELOG.md,
# docs/NEXT_SESSION.md and memory/, RULES.md § 28 (1) (c); a renamed file counts by both its
# names), unless its latest "Crog review:" comment is an APPROVE that names the head, the session
# link and ID and a threat model, and was posted after the last check run (other than the
# description check) of the head finished (Process P-3 §§ 1 (2), 2 (5), 3 (1)). Only a comment
# whose author_association is OWNER, MEMBER or COLLABORATOR counts as a "Crog review:" comment at
# all, here and in the rule on the threat model of every one of them (PBI-1.96).
# It also refuses a PR whose timeline has a head_ref_force_pushed event (Process P-2 § 7 (2); a
# Rules edition PR too), one with a Crog review: comment, the latest or an earlier one, that holds
# no statement of the threat model (Process P-3 § 3 (1)), one with a comment of the account that
# opened it that names no session link or no session ID (Process P-2 § 4 (5)), and one that
# changes STATUS.md (by either name of a rename) and leaves at its head no "Last update:
# YYYY-MM-DD" line or one dated before the day of the PR's first commit (Process P-9 § 6 (4)).
# It also refuses a PR with a merge commit (two or more parents) whose message lists resolved
# conflicts, the "# Conflicts:" block that git leaves when a merge stopped on them (lines of "#", a
# tab and the path), unless one text states it: the description, or a comment of the account that
# opened the PR, holds the word "conflict" (any letter case) and every path of the list (Process
# P-2 § 7 (3)). The reason names the merge commit and the files. A merge commit with no such list
# is not judged, since the API cannot show whether a hand-made merge had conflicts; a PR with no
# merge commit is not affected; a commit list or comment list that cannot be read, a commit with
# no list of parents, and a rule that fails to run refuse. A Rules edition PR is judged too.
# It also refuses a PR that adds a "- **[DONE] PBI-<phase>.<n>**" entry to docs/BACKLOG-DONE.md
# while the "## Next step" of STATUS.md at the head still names its ID, written alone or inside a
# range ("PBI-1.79 to PBI-1.84", read by number): the Next step holds only what lies ahead
# (Process P-9 § 6 (3) and (4), PBI-1.103). The added entries are read from the patch of the file in
# the files of the PR; a patch that GitHub leaves out refuses. The rule is separate from the Last
# update rule. It does not apply to a head with no STATUS.md or one with no Next step section (a
# project may keep none); a STATUS.md that cannot be read refuses. A PR that adds no such entry is
# not affected, and STATUS.md is not read for it unless it changes it.
# It does not judge a review (Process P-3 has that); it reads what the comment names.
#
# A Rules edition PR (RULES.md L § 8: branch chore/rules-edition-<id>, title chore(rules): take
# Rules edition <id>, every file it changes, a renamed one by both names, under
# bootstrap/stubs/rules/) is exempt from the claim (the rules on the first commit, the [claim]
# title and the draft included), from the changelog lines of earlier PRs and
# from the review, which L § 8 (2) and (3) let it skip. Everything else above applies to it. The
# next PR that merges lists it in CHANGELOG.md.
#
# The squash commit has the title "<PR title> (#N)" and the message: the message file, a blank
# line, then the trailers Session-ID, Claude-Session, Co-Authored-By. The merge is
# PUT repos/OWNER/REPO/pulls/N/merge with merge_method=squash and sha=<the head it read>, so a
# push after the read makes GitHub refuse. Afterwards the merge commit is read back and must hold
# the Session-ID and Claude-Session trailer lines; if it does not, the script exits 1 and says that
# the merge is already done.
#
# Only `gh api` is used (REST; no `gh pr`, no GraphQL), and the message goes to GitHub as
# `-F commit_message=@FILE`, never through a shell string. jq and gh are needed.
#
# Exit codes: 0 merged (or a dry run that would merge), 1 refused or failed, 2 a usage error;
# with --check, 0 no rule is broken, 1 a rule is broken, 2 a usage error, 3 pending.
# Output: the merge commit SHA alone on stdout; everything else on stderr. A dry run prints the
# title and the message on stdout. With --check, the one line above is the whole of stdout.
# The check runs named `lock` and `lock-run` (the lock workflow's own job) are left out of every
# rule here, in both modes: that workflow runs on the events that change the verdict, and its own
# result is the commit status `lock`.
#
# Each refusal rule is one line that ends in `# rule: <name>`, so that a test can remove it.
set -uo pipefail

usage_error() {
  echo "error: $*" >&2
  echo "usage: merge-pr.sh PR_NUMBER --session-link URL --message-file FILE [--repo OWNER/REPO] [--co-author 'NAME <EMAIL>'] [--expect-head SHA] [--dry-run]" >&2
  echo "       merge-pr.sh --check PR_NUMBER [--repo OWNER/REPO]" >&2
  exit 2
}

uuid_re='[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
link_re='https://claude\.ai/code/session_[A-Za-z0-9_-]+'
title_re='^(feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert)\([A-Za-z0-9._/-]+\): [a-z]'
branch_re='^((feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert)|claude)/[A-Za-z0-9._/-]+$'
records_re='^(docs/BACKLOG\.md|docs/BACKLOG-DONE\.md|STATUS\.md|CHANGELOG\.md|docs/NEXT_SESSION\.md|memory/.+)$'
edition_branch_re='^chore/rules-edition-[A-Za-z0-9._-]+$'
edition_title_re='^chore\(rules\): take Rules edition [A-Za-z0-9._-]+$'
edition_files_re='^bootstrap/stubs/rules/.+$'
# The checks that main requires (RULES.md L § 7 (2)); a skipped run of another name is accepted.
required_checks=(build bootstrapper-test description)

# ---------- arguments ----------

pr=""
repo="factoincognito/ai-project-template-v2"
co_author="Claude Sonnet 5.5 <noreply@anthropic.com>"
expect_head=""
expect_head_given=0
session_link=""
message_file=""
dry_run=0
check=0
check_pr=""
merge_only=() # the flags given that only a merge takes

while [ "$#" -gt 0 ]; do
  case "$1" in
    --check)
      [ "$#" -ge 2 ] || usage_error "--check needs a PR number"
      [ "$check" = 0 ] || usage_error "--check was given twice"
      check=1
      check_pr="$2"
      shift 2
      ;;
    --session-link | --message-file | --repo | --co-author | --expect-head)
      [ "$#" -ge 2 ] || usage_error "$1 needs a value"
      case "$1" in
        --session-link) session_link="$2" ;;
        --message-file) message_file="$2" ;;
        --repo) repo="$2" ;;
        --co-author) co_author="$2" ;;
        --expect-head)
          expect_head="$2"
          expect_head_given=1
          ;;
      esac
      [ "$1" = --repo ] || merge_only+=("$1")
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
  [ -z "$pr" ] || usage_error "--check takes its PR number as its value; a second PR number was given: $pr"
  [ "${#merge_only[@]}" = 0 ] || usage_error "--check does not take ${merge_only[*]}: it merges nothing"
  pr="$check_pr"
fi
[ -n "$pr" ] || usage_error "the PR number is missing"
[[ "$pr" =~ ^[0-9]+$ ]] || usage_error "the PR number is not a number: $pr"
if [ "$check" = 0 ]; then
  [ -n "$session_link" ] || usage_error "--session-link is required"
  [ -n "$message_file" ] || usage_error "--message-file is required"
  [[ "$session_link" =~ ^${link_re}$ ]] || usage_error "--session-link is not a session link (https://claude.ai/code/session_<id>): $session_link"
fi
[[ "$repo" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || usage_error "--repo is not OWNER/REPO: $repo"
[[ "$co_author" =~ ^[^\<\>]+\ \<[^\<\>\ ]+@[^\<\>\ ]+\>$ ]] || usage_error "--co-author is not 'NAME <EMAIL>': $co_author"
[ "$expect_head_given" = 0 ] || [[ "$expect_head" =~ ^[0-9a-fA-F]{7,40}$ ]] || usage_error "--expect-head is not 7 to 40 hexadecimal characters: $expect_head"
command -v gh >/dev/null 2>&1 || usage_error "gh is not installed"
command -v jq >/dev/null 2>&1 || usage_error "jq is not installed"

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
  [ "$state" = open ] || reasons+=("PR #$pr is not open (state: $state)")                                                          # rule: not-open
  [ "$draft" != true ] || reasons+=("PR #$pr is a draft")                                                                          # rule: draft
  case "$title" in "[claim]"*) reasons+=("the title of PR #$pr starts with [claim]: $title") ;; esac                               # rule: claim
  [[ "$title" =~ $title_re ]] || reasons+=("the title does not read <type>(<scope>): <summary> with a lower-case summary: $title") # rule: title
  [[ "$body" =~ $link_re ]] || reasons+=("the description has no session link (https://claude.ai/code/session_<id>)")              # rule: desc-link
  [[ "$body" =~ $uuid_re ]] || reasons+=("the description has no session ID in UUID form")                                         # rule: desc-uuid
  [[ "$head" =~ ^[0-9a-f]{40}$ ]] || reasons+=("cannot read the head commit of PR #$pr (got: $head)")                              # rule: head
  if [ "$expect_head_given" = 1 ]; then
    want_head="$(tr 'A-F' 'a-f' <<<"$expect_head")"
    [[ "$head" == "$want_head"* ]] || reasons+=("the head of PR #$pr is $head, not the expected $expect_head: it was pushed to after the review, or the PR is not the one reviewed") # rule: expect-head
  fi
  [[ "$head_ref" =~ $branch_re ]] || reasons+=("the branch of PR #$pr is not <type>/<short-description> with a type of Process P-2 § 1 (3): $head_ref") # rule: branch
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
  if [ "$files_ok" = 1 ]; then
    # A file counts by the name it has and the name it had (a rename out of src/ into memory/ is
    # a change of src/). A name that is not a string, or a jq failure, refuses: an empty list
    # means "no review needed", so it must never come from an error.
    # shellcheck disable=SC2016 # the jq program is single-quoted on purpose
    if gated_all="$(jq -r --arg re "$records_re" '(.filename, (.previous_filename // empty)) | select((type != "string") or (test($re) | not)) | tostring' "$files" 2>&1)"; then
      gated="$(head -n 3 <<<"$gated_all" | paste -sd, - | sed 's/,/, /g')"
    else
      reasons+=("cannot tell which files of PR #$pr need a review: $gated_all") # rule: files-judge
    fi
  fi

  # A Rules edition PR (RULES.md L § 8) is exempt from the claim, the changelog lines of earlier
  # PRs and the review. It is one when its branch and title have the edition form and every file
  # it changes, a renamed one by both names, is under bootstrap/stubs/rules/; a PR whose files
  # cannot be read, or that changes no file, is not one.
  edition=0
  if [ "$files_ok" = 1 ] && [ -s "$files" ] && [[ "$head_ref" =~ $edition_branch_re ]] && [[ "$title" =~ $edition_title_re ]]; then
    # shellcheck disable=SC2016 # the jq program is single-quoted on purpose
    if jq -s -e --arg re "$edition_files_re" 'all(.[] | (.filename, (.previous_filename // empty)); type == "string" and test($re))' "$files" >/dev/null 2>&1; then
      edition=1
      gated=""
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
    # The counts must be numbers: a page whose entries have another shape makes jq fail, and an
    # empty answer is not "no rename" (it would pass for a rename from [claim] on the next line).
    renames="$(jq '[.[] | select(.event == "renamed" and ((.rename.from // "") | startswith("[claim]")))] | length' <<<"$resp" 2>&1)"
    if ! [[ "$renames" =~ ^[0-9]+$ ]]; then
      reasons+=("cannot read the rename events of the timeline of PR #$pr (page $page), so its history cannot be checked: $renames") # rule: timeline-read
      timeline_ok=0
      break
    fi
    [ "$renames" = 0 ] || claimed_title=1
    forces="$(jq '[.[] | select(.event == "head_ref_force_pushed")] | length' <<<"$resp" 2>&1)"
    if ! [[ "$forces" =~ ^[0-9]+$ ]]; then
      reasons+=("cannot read the force-push events of the timeline of PR #$pr (page $page): $forces") # rule: timeline-read
      timeline_ok=0
      break
    fi
    [ "$forces" = 0 ] || force_pushed=1
    readies="$(jq '[.[] | select(.event == "ready_for_review")] | length' <<<"$resp" 2>&1)"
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
  : >"$runs"
  page=1
  while :; do
    # Every element is an object: jq stops at one that is not (`.name` of a string is an error), and
    # the runs after it would be dropped without a word (PBI-1.97).
    if ! resp="$(gh api "repos/$repo/commits/$head/check-runs?per_page=100&page=$page" 2>&1)" || ! jq -e '.check_runs | type == "array" and all(.[]; type == "object")' >/dev/null 2>&1 <<<"$resp"; then
      reasons+=("cannot read the check runs of ${head:0:7} (page $page): $resp") # rule: checks-read
      break
    fi
    jq -c '.check_runs[] | select(.name != "lock" and .name != "lock-run")' <<<"$resp" >>"$runs"
    [ "$(jq '.check_runs | length' <<<"$resp")" -ge 100 ] || break
    page=$((page + 1))
    if [ "$page" -gt 50 ]; then
      reasons+=("the head has more than 5000 check runs; stopped reading") # rule: checks-cap
      break
    fi
  done

  # A run is fine when it is completed with success, or with skipped when it is not a required
  # check (the Bootstrapper and pack jobs skip by design); any other run is listed.
  # With --check (PBI-1.95) the same rules judge the runs, so that `description` and the `pack-*`
  # jobs, which main does not require, are judged here too. One difference: a run that is not
  # completed, and a required check that has no run yet, make the result pending and not a refusal,
  # because the lock is set again when the run completes. A completed run that is not fine refuses.
  pending=""
  required_json="$(printf '%s\n' "${required_checks[@]}" | jq -R . | jq -sc .)"
  # shellcheck disable=SC2016 # the jq program is single-quoted on purpose
  not_success="$(jq -r --argjson req "$required_json" --argjson chk "$check" 'select((.status != "completed" and $chk == 0) or (.status == "completed" and .conclusion != "success" and ((.conclusion == "skipped" and ((.name as $n | $req | index($n)) == null)) | not))) | "\(.name) (\(.status), \(.conclusion // "no conclusion"))"' "$runs" | paste -sd';' - | sed 's/;/; /g')"
  [ "$check" = 1 ] || [ -s "$runs" ] || reasons+=("no check run on the head ${head:0:7}")                                                                                                          # rule: checks-none
  [ -z "$not_success" ] || reasons+=("check runs on the head ${head:0:7} that are not completed with the conclusion success (skipped is accepted for a check that is not required): $not_success") # rule: checks-state
  if [ "$check" = 1 ]; then
    pending="$(jq -r 'select(.status != "completed") | "\(.name) (\(.status))"' "$runs" | paste -sd';' - | sed 's/;/; /g')"
    for req in "${required_checks[@]}"; do
      jq -e --arg n "$req" 'select(.name == $n)' "$runs" >/dev/null 2>&1 || pending="${pending:+$pending; }$req (no run yet)"
    done
  else
    if [ -s "$runs" ]; then
      for req in "${required_checks[@]}"; do
        jq -e --arg n "$req" 'select(.name == $n)' "$runs" >/dev/null 2>&1 || reasons+=("no run of the required check $req on the head ${head:0:7}") # rule: checks-required
      done
    fi
  fi
fi

# ---------- the changelog: every merged PR but this one is listed (Process P-4 § 5 (1)) ----------

# A Rules edition PR is not asked for it ($edition is set with the files of the PR).
if [ "$pr_ok" = 1 ] && [ "${edition:-0}" = 0 ]; then
  # The file is read as the merge will leave it: at the test merge commit that GitHub keeps for an
  # open PR (merge_commit_sha of the PR object). Its parents must be the head this script read,
  # else the commit belongs to an earlier head and says nothing about this one.
  merge_commit="$(jq -r '.merge_commit_sha // ""' <<<"$pr_json")"
  merge_ok=0
  if ! [[ "$merge_commit" =~ ^[0-9a-f]{40}$ ]]; then
    reasons+=("cannot read the merge result of PR #$pr (merge_commit_sha: ${merge_commit:-none}): GitHub has not tested the merge yet, or the PR conflicts with the default branch") # rule: merge-result-sha
  elif ! mc_json="$(gh api "repos/$repo/commits/$merge_commit" 2>&1)" || ! jq -e '.parents | type == "array"' >/dev/null 2>&1 <<<"$mc_json"; then
    reasons+=("cannot read the merge result ${merge_commit:0:7} of PR #$pr: $mc_json") # rule: merge-result-read
  elif ! jq -e --arg h "$head" '[.parents[].sha] | index($h) != null' >/dev/null 2>&1 <<<"$mc_json"; then
    reasons+=("the merge result ${merge_commit:0:7} of PR #$pr does not have the head ${head:0:7} as a parent: GitHub has not tested the current head yet; try again in a minute") # rule: merge-result-head
  else
    merge_ok=1
  fi

  changelog_text=""
  changelog_ok=0
  if [ "$merge_ok" = 1 ]; then
    # The contents API answers up to 1 MB with the file in base64 (with line breaks); above that it
    # answers no content, which is refused here like any other read that fails.
    if cl_json="$(gh api "repos/$repo/contents/CHANGELOG.md?ref=$merge_commit" 2>&1)" &&
      cl_b64="$(jq -er 'select(.encoding == "base64") | .content' <<<"$cl_json" 2>/dev/null)" &&
      changelog_text="$(tr -d '\n' <<<"$cl_b64" | base64 -d 2>/dev/null)" && [ -n "$changelog_text" ]; then
      changelog_ok=1
    else
      reasons+=("cannot read CHANGELOG.md at the merge result ${merge_commit:0:7}: $cl_json") # rule: changelog-read
    fi
  fi

  # The merged PRs: the 100 closed PRs updated last, which holds every PR merged in a long while
  # (the changelog lists every merged PR, so an older one is not missed in practice).
  merged_numbers=""
  closed_ok=0
  # The list must be an array of objects with a positive whole number and a merged_at key that
  # holds a string or null (the real API always has both); any other shape is refused, so a
  # half-read list is never taken for a shorter one.
  shape='type == "array" and all(.[]; type == "object" and has("merged_at") and (.number | type == "number" and . >= 1 and . == floor) and (.merged_at == null or (.merged_at | type == "string")))'
  if closed_json="$(gh api "repos/$repo/pulls?state=closed&sort=updated&direction=desc&per_page=100" 2>&1)" &&
    jq -e "$shape" >/dev/null 2>&1 <<<"$closed_json" &&
    merged_numbers="$(jq -r --argjson self "$pr" '.[] | select(.merged_at != null and .number != $self) | "\(.number) \(.merged_at)"' <<<"$closed_json" 2>/dev/null | sort -n)"; then
    closed_ok=1 # an empty result is a list with no merged PR in it: nothing to check
  else
    reasons+=("cannot read the closed PRs of $repo: $closed_json") # rule: closed-read
  fi

  # A PR that merged after this PR was started is not asked for here (PBI-1.357): a new head for
  # every PR merged meanwhile (a new CI run and a new review) would never end while many sessions
  # merge, and a records PR that adds such a line would itself be a PR whose line the next one lacks.
  # Its line is left to the next PR, which sees it merged before its own first commit.
  # The date of the PR is the earliest committer date among its commits (its first commit, the
  # empty claim commit, which a session never rewrites).
  first_date="$(jq -rs 'map(.commit.committer.date // empty) | min // empty' "${commits:-/dev/null}" 2>/dev/null | head -n 1)"
  iso_re='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]+Z$'
  [[ "$first_date" =~ $iso_re ]] || reasons+=("cannot read the date of the first commit of PR #$pr (got: ${first_date:-none})") # rule: head-date

  if [ "$changelog_ok" = 1 ] && [ "$closed_ok" = 1 ] && [[ "$first_date" =~ $iso_re ]]; then
    missing=""
    while read -r n merged_at; do
      [[ "$n" =~ ^[0-9]+$ ]] || continue
      [[ "$merged_at" < "$first_date" ]] || continue # merged after the first commit was made
      # A line names a PR as #N, followed by anything but a digit (so #15 is not #5, nor #50 #5):
      # the template's lines end in (#N), (PR #N), (PRs #N and #M) and (#N, #M).
      grep -qE -- "#$n([^0-9]|\$)" <<<"$changelog_text" || missing+="#$n, "
    done <<<"$merged_numbers"
    missing="${missing%, }"
    [ -z "$missing" ] || reasons+=("CHANGELOG.md at the merge result has no line that names the merged PRs $missing (merged before the first commit of this PR was made); add their lines in this PR (Process P-4 § 5 (1))") # rule: changelog
  fi
fi

# ---------- STATUS.md: "Last update" is not older than the claim, and the Next step names no entry the PR marks done (Process P-9 § 6 (4)) ----------

# A PR that changes STATUS.md (by either name of a rename) leaves it, at its head, with a line
# "Last update: YYYY-MM-DD" whose date is not before the day of its first commit, the claim. A line
# that is missing, malformed or unreadable refuses. The date is compared as written, with no
# time zone: a date written in the zone of the session is never earlier than the UTC date of the
# commit in the zones east of UTC where this template's sessions run.
#
# A PR that adds a DONE entry to docs/BACKLOG-DONE.md leaves no ID of it in the "## Next step" of
# STATUS.md at its head (Process P-9 § 6 (3) and (4), PBI-1.103): the Next step holds only what
# lies ahead, so an entry that the PR marks done is taken out of it. The entries the PR adds are
# the lines of the patch of docs/BACKLOG-DONE.md (read from the files of the PR above) that start
# "+- **[DONE] PBI-<phase>.<n>**" and whose ID has no removed line of the same form in the patch
# (a changed or moved old entry is not a new one). The patch of the file is left out by GitHub for
# a large file; a patch that is not a string refuses, since the entries cannot be read. The IDs of
# the Next step (the section from its heading to the next "## " heading or the end of the file)
# are read one by one ("PBI-1.73") and as ranges of one phase ("PBI-1.79 to PBI-1.84", compared
# by number and never expanded); a range with a reversed end or ends in two phases names its two
# IDs only. A head with no STATUS.md, or a STATUS.md with no Next step, is not judged (a project
# may keep none); a STATUS.md that cannot be read refuses. STATUS.md is read once for this and for
# the Last update.
status_changed=0
done_json="[]"
done_ok=0
if [ "$pr_ok" = 1 ] && [ "${files_ok:-0}" = 1 ]; then
  jq -s -e 'any(.[]; .filename == "STATUS.md" or .previous_filename == "STATUS.md")' "$files" >/dev/null 2>&1 && status_changed=1
  # shellcheck disable=SC2016 # the jq program is single-quoted on purpose
  done_prog='
    def entries($p):
      map(select(startswith($p)) | .[1:] | capture("^- \\*\\*\\[DONE\\] (?<id>PBI-[A-Za-z0-9]+\\.[0-9]+)\\*\\*") | .id);
    [.[] | select(.filename == "docs/BACKLOG-DONE.md") | .patch | split("\n")] | add // []
    | . as $l
    | ($l | entries("-")) as $gone
    | reduce ($l | entries("+"))[] as $i ([]; if index($i) != null or ($gone | index($i)) != null then . else . + [$i] end)'
  nopatch="$(jq -s -r '[.[] | select(.filename == "docs/BACKLOG-DONE.md" and ((.patch | type) != "string"))] | length' "$files" 2>&1)"
  if ! [[ "$nopatch" =~ ^[0-9]+$ ]]; then
    reasons+=("cannot judge the files of PR #$pr, so the entries it marks done cannot be read: $nopatch") # rule: done-judge
  elif [ "$nopatch" != 0 ]; then
    reasons+=("the patch of docs/BACKLOG-DONE.md is not in the files of PR #$pr (GitHub leaves it out of a large file), so the entries the PR marks done cannot be read and the Next step of STATUS.md cannot be checked against them (Process P-9 § 6 (4))") # rule: done-patch
  elif ! done_json="$(jq -s -c "$done_prog" "$files" 2>&1)" || ! jq -e 'type == "array"' >/dev/null 2>&1 <<<"$done_json"; then
    reasons+=("cannot read the entries that PR #$pr marks done in docs/BACKLOG-DONE.md: $done_json") # rule: done-judge
    done_json="[]"
  else
    done_ok=1
  fi
fi

# STATUS.md at the head: read when the PR changes it or marks an entry done. st_state is ok (the
# text is in st_text, which may be empty), missing (the API says 404) or unreadable.
st_state="not read"
st_json=""
st_text=""
if [ "$pr_ok" = 1 ] && { [ "$status_changed" = 1 ] || [ "$(jq 'length' <<<"$done_json")" != 0 ]; }; then
  if st_json="$(gh api "repos/$repo/contents/STATUS.md?ref=$head" 2>&1)"; then
    if st_b64="$(jq -er 'select(.encoding == "base64") | .content' <<<"$st_json" 2>/dev/null)" &&
      st_text="$(tr -d '\n' <<<"$st_b64" | base64 -d 2>/dev/null)"; then
      st_state=ok
    else
      st_state=unreadable
    fi
  elif grep -qF '(HTTP 404)' <<<"$st_json"; then
    st_state=missing
  else
    st_state=unreadable
  fi
fi

if [ "$status_changed" = 1 ]; then
  claim_day="$(jq -rs 'map(.commit.committer.date // empty) | min // empty' "${commits:-/dev/null}" 2>/dev/null | head -n 1)"
  claim_day="${claim_day:0:10}"
  if ! [[ "$claim_day" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
    reasons+=("cannot read the date of the first commit of PR #$pr, so the Last update of STATUS.md cannot be checked (got: ${claim_day:-none})") # rule: status-date
  elif [ "$st_state" = ok ] && [ -n "$st_text" ]; then
    last_update="$(sed -n 's/^Last update: \([0-9]\{4\}-[0-9]\{2\}-[0-9]\{2\}\)[[:space:]]*$/\1/p' <<<"$st_text" | head -n 1)"
    if [ -z "$last_update" ]; then
      reasons+=("STATUS.md at the head has no line 'Last update: YYYY-MM-DD'") # rule: status-line
    elif [[ "$last_update" < "$claim_day" ]]; then
      reasons+=("STATUS.md at the head says Last update: $last_update, before $claim_day, the day PR #$pr was claimed: a PR that changes it sets the date (Process P-9 § 6 (4))") # rule: status-update
    fi
  else
    reasons+=("cannot read STATUS.md at the head ${head:0:7}: ${st_json:-no answer}") # rule: status-read
  fi
fi

# The entries the PR marks done against the Next step. A STATUS.md that the Last update rule has
# already refused as unreadable is not refused a second time.
if [ "$done_ok" = 1 ] && [ "$(jq 'length' <<<"$done_json")" != 0 ]; then
  if [ "$st_state" = unreadable ]; then
    [ "$status_changed" = 1 ] || reasons+=("cannot read STATUS.md at the head ${head:0:7}, so its Next step cannot be checked against the entries PR #$pr marks done in docs/BACKLOG-DONE.md (Process P-9 § 6 (4)): ${st_json:-no answer}") # rule: done-status-read
  elif [ "$st_state" = ok ]; then
    # shellcheck disable=SC2016 # the jq program is single-quoted on purpose
    named_prog='
      def ids: [capture("(?<![A-Za-z0-9])PBI-(?<p>[A-Za-z0-9]+)\\.(?<n>[0-9]+)"; "g") | {p, n: (.n | tonumber)}];
      def ranges: [capture("(?<![A-Za-z0-9])PBI-(?<p>[A-Za-z0-9]+)\\.(?<a>[0-9]+)\\s+to\\s+PBI-(?<q>[A-Za-z0-9]+)\\.(?<b>[0-9]+)"; "g")
        | select(.p == .q) | {p, a: (.a | tonumber), b: (.b | tonumber)}];
      ($text | split("\n") | map(rtrimstr("\r"))) as $lines
      | (first(range(0; $lines | length) | select($lines[.] | test("^## Next step[ \t]*$"))) // null) as $i
      | if $i == null then empty
        else
          $lines[$i + 1:] as $rest
          | (first(range(0; $rest | length) | select($rest[.] | startswith("## "))) // ($rest | length)) as $n
          | ($rest[:$n] | join("\n")) as $section
          | ($section | ids) as $singles
          | ($section | ranges) as $spans
          | $added[]
          | . as $id
          | ($id | capture("^PBI-(?<p>[A-Za-z0-9]+)\\.(?<n>[0-9]+)$") | {p, n: (.n | tonumber)}) as $x
          | select(($singles | any(.p == $x.p and .n == $x.n)) or ($spans | any(.p == $x.p and .a <= $x.n and $x.n <= .b)))
        end'
    if ! named="$(jq -n -r --arg text "$st_text" --argjson added "$done_json" "$named_prog" 2>&1)"; then
      reasons+=("cannot read the Next step of STATUS.md at the head ${head:0:7}: $named") # rule: done-status-judge
    elif [ -n "$named" ]; then
      named_list="$(paste -sd, - <<<"$named" | sed 's/,/, /g')"
      reasons+=("the Next step of STATUS.md still names $named_list, which PR #$pr marks done in docs/BACKLOG-DONE.md: the Next step holds only what lies ahead, so a PR that marks an entry done takes it out of it (Process P-9 § 6 (4))") # rule: done-status-named
    fi
  fi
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
    jq -c '.[]' <<<"$resp" >>"$cmts"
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
  # A merge of main that resolved conflicts is stated on the PR (Process P-2 § 7 (3), PBI-1.102): a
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
  # collaborator of the repository (PBI-1.96); a stranger's comment, or one with no association,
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
  if [ "$cmts_ok" = 1 ] && [ -n "${gated:-}" ]; then
    verdict="$(jq -s -c "[.[] | $reviewer | select((.body // \"\") | startswith(\"Crog review:\"))] | sort_by(.created_at) | last // empty" "$cmts")"
    [ -n "$verdict" ] || reasons+=("PR #$pr changes files that need a review ($gated) and has no Crog review: comment") # rule: verdict-none
    if [ -n "$verdict" ]; then
      vbody="$(jq -r '.body' <<<"$verdict")"
      vtime="$(jq -r '.created_at // ""' <<<"$verdict")"
      case "$vbody" in "Crog review: APPROVE"*) ;; *) reasons+=("the latest Crog review: comment of PR #$pr is not an APPROVE") ;; esac # rule: verdict-approve
      grep -qF -- "${head:0:7}" <<<"$vbody" || reasons+=("the latest Crog review: comment does not name the head ${head:0:7}")          # rule: verdict-head
      [[ "$vbody" =~ $link_re ]] || reasons+=("the latest Crog review: comment has no session link")                                    # rule: verdict-link
      [[ "$vbody" =~ $uuid_re ]] || reasons+=("the latest Crog review: comment has no session ID in UUID form")                         # rule: verdict-uuid
      grep -qiF -- "threat model" <<<"$vbody" || reasons+=("the latest Crog review: comment holds no statement of the threat model")    # rule: verdict-threat
      last_ci="$(jq -r 'select(.name != "description") | .completed_at // empty' "$runs" 2>&1 | sort | tail -n 1)"
      { [ -n "${pending:-}" ] || { [[ "$last_ci" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]+Z$ ]] && [[ "$vtime" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]+Z$ ]] && ! [[ "$vtime" < "$last_ci" ]]; }; } || reasons+=("the latest Crog review: comment was posted at $vtime, not after the last check run of the head finished ($last_ci)") # rule: verdict-after-ci
    fi
  fi
fi

# ---------- --check: one line for the lock, nothing merged ----------

if [ "$check" = 1 ]; then
  head_out="$head"
  [[ "$head_out" =~ ^[0-9a-f]{40}$ ]] || head_out="-"
  if [ "${#reasons[@]}" -gt 0 ]; then
    for r in "${reasons[@]}"; do
      echo "error: $r" >&2
    done
    echo "refused: nothing was merged (${#reasons[@]} reason(s))" >&2
    if [ "${#reasons[@]}" = 1 ]; then desc="1 reason: ${reasons[0]}"; else desc="${#reasons[@]} reasons: ${reasons[0]}"; fi
    state_out=failure
    rc_out=1
  elif [ -n "$pending" ]; then
    echo "pending: check runs of the head are not completed: $pending" >&2
    desc="check runs not completed: $pending"
    state_out=pending
    rc_out=3
  else
    echo "ok: no rule of the merge is broken for PR #$pr at ${head:0:7}; nothing was merged" >&2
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
