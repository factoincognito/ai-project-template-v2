# Changelog

All notable changes to ai-project-template-v2 are documented here.
Releases from v2.1.0 on are tagged in git; v2.0.0 predates tagging.
A bootstrapped project records the tag it was built from.

## [Unreleased]

### Added
- `tools/check-backlog-slips.sh`, a step of the `build` job, refuses an open backlog entry whose measure is not made (`**Measure.** Not made` or `Persisted`) unless the entry holds `due YYYY-MM-DD` with a real date (Process P-8 § 7 (4)), with its test `tools/test-check-backlog-slips.sh` wired into the Bootstrapper workflow and its coverage gate (PBI-1.104, #616)
- `.github/scripts/merge-pr.sh` refuses a PR that adds a `[DONE]` line for an ID to `docs/BACKLOG-DONE.md` while the "Next step" section of `STATUS.md` at the head still names that ID, singly or in a same-phase range "PBI-a to PBI-b"; a missing `STATUS.md` does not apply the rule, an unreadable one or a missing patch of the done file refuses (PBI-1.103, #614)
- `.github/scripts/merge-pr.sh` refuses a PR that has a merge commit with a "# Conflicts:" list unless its description or a comment of its author says "conflict" and names every listed file (Process P-2 § 7 (3)); `tools/merge-main.sh` prints the conflicted files and that the PR must state them when its merge stops on conflicts (PBI-1.102, #611)
- `.github/scripts/merge-pr.sh` refuses a PR whose timeline holds a `ready_for_review` event, because a claim PR shall not be opened as a draft (Process P-2 § 4 (2)); a Rules edition PR is exempt as for the other claim rules (PBI-1.100, #610)
- `.github/scripts/merge-pr.sh --check PR`, which reads a PR as for a merge and merges nothing, and `.github/workflows/lock.yml`, which runs it on the events that change the verdict and sets the commit status `lock` on the head (not a required check of `main` yet), with the wiring test `tools/test-lock-workflow.sh` in the `build` job and the `--check` cases of `tools/test-merge-pr.sh`; the merge script leaves the lock's own check runs out of its rules (PBI-1.93, #579)
- `tools/merge-main.sh`, which merges main into a branch with the session's trailers on the merge commit, with its tests (`tools/test-merge-main.sh`) wired into the Bootstrapper workflow; `.github/scripts/merge-pr.sh` refuses a PR with a force-pushed head, an earlier verdict without a threat model, a comment of the author's account without session link and ID, or a `STATUS.md` whose "Last update" is before the day of the claim (PBI-1.92, #571)
- `.github/scripts/merge-pr.sh` and `.github/scripts/pr-description-check.sh`, ported from acuteping, with their tests (`tools/test-merge-pr.sh`, `tools/test-pr-description-check.sh`) wired into the Bootstrapper workflow and its coverage gate, and `.github/workflows/pr-description.yml`; `RULES.md` L § 14 makes the merge script mandatory (PBI-1.90, #567)

### Changed
- `.github/lock/` is the copy `2026-12-27-43df672` of the product office: in the merge script the date beside the rule on the lines that wait for Adam is named for what it bounds, pull requests that have merged; what the script does stays as it is (product office PO-344, #663)
- Rules edition `2026-12-27-314a2d0` taken (PR #662)
- The READMEs no longer offer to run Crog from VS Code: Clead starts Crog, as an agent of its own session. The template's own README sends work on the template to the product office. The good pull request title in `docs/DEV_INFRASTRUCTURE.md` has the form that Process P-2 § 2 (3) sets (product office PO-288, #658)
- `.github/lock/` is the copy `2026-12-27-ef99447` of the product office: the merge script refuses a pull request that changes a backlog while a line of its section "Waiting for Adam", if it has one, lacks a recommendation or the ID of an entry (product office PO-202, #661)
- Rules edition `2026-12-27-ef99447` taken (PR #660)
- Rules edition `2026-12-27-e1250ea` taken (PR #659)
- `.github/lock/` is the copy `2026-12-27-769294b` of the product office: the merge script refuses a pull request while it holds a comment of another session, from 2026-12-28 on, that no comment of its own session links (product office PO-333, #656)
- Rules edition `2026-12-27-769294b` taken (PR #657)
- Rules edition `2026-12-26-494a353` taken (PR #655)
- `.github/lock/` is the copy `2026-12-26-0e27f9d` of the product office: the merge script refuses a pull request whose latest verdict, from 2026-12-27 on, has no section "Seen and not raised" (product office PO-264, #654)
- Rules edition `2026-12-26-0e27f9d` taken (PR #653)
- Rules edition `2026-12-26-d931afc` taken (PR #652)
- Rules edition `2026-12-26-0a057ff` taken (PR #651)
- Rules edition `2026-12-26-2c9a8f7` taken (PR #650)
- Rules edition `2026-12-26-6d99d6d` taken (PR #649)
- Rules edition `2026-12-25-66de2ad` taken (PR #648)
- Rules edition `2026-12-25-0a21713` taken (PR #647)
- Rules edition `2026-12-25-1b22bbb` taken (PR #646)
- Rules edition `2026-12-25-e1e659a` taken (PR #645)
- Rules edition `2026-12-25-7e24cee` taken (PR #644)
- `.github/lock/` is the copy `2026-12-24-ba921c2` of the product office: the rule on a done entry that the Next step of `STATUS.md` still names takes an ID that ends in a letter, such as PBI-1.2a, for an entry of its own (product office PO-242, #642)
- Rules edition `2026-12-25-bc32342` taken (PR #643)
- Rules edition `2026-12-24-00e8c49` taken (PR #641)
- Rules edition `2026-12-24-a63323a` taken (PR #640)
- Rules edition `2026-12-24-eead55b` taken (PR #639)
- Backlog: PBI-1.99 marked done and moved to `docs/BACKLOG-DONE.md`; its measure is the product office's, for every project: a pull request description shows the proof of its claims (Process P-2 § 3 (5), product-office #1615) (#636)
- Rules edition `2026-12-24-cae103a` taken (PR #638)
- `.github/lock/` is the copy `2026-12-24-ea57001` of the product office: a comment in `settings.sh` is another, and no rule of the lock changes (product office PO-242, #637)
- The template's own merge script, PR description check, `STATUS.md` and slip entry checks and branch update script are removed, with their tests and the workflow `pr-description.yml`: the product office's tool set judges and merges the pull requests here. Of `RULES.md` L § 14 the lock stays, and what the merge script asks of a Rules edition pull request is L § 8 (4) (product office PO-242, #635)
- `.github/workflows/lock.yml` runs the merge script that sessions merge with, from a copy in `.github/lock/` that the product office generates, in place of the template's own; the `build` job checks the copy against its `EDITION` (`RULES.md` L § 14 (5) and (8), product office PO-242, #634)
- Backlog: the conditions of the conditional accept, PBI-1.100 to PBI-1.104, extended from 2026-12-28 to 2027-02-01, in `STATUS.md` too, and the lines of the Rules edition PRs #620 to #631 added (#632)
- Rules edition `2026-12-24-8ea1e13` taken (PR #631)
- Rules edition `2026-12-24-2b63b24` taken (PR #630)
- Rules edition `2026-12-24-eb1cc42` taken (PR #629)
- Rules edition `2026-12-24-99742e7` taken (PR #628)
- Rules edition `2026-12-23-4ee56c7` taken (PR #627)
- Rules edition `2026-12-23-eba3de7` taken (PR #626)
- Rules edition `2026-12-23-c834697` taken (PR #625)
- Rules edition `2026-12-23-2519284` taken (PR #624)
- Rules edition `2026-12-23-e7a9e23` taken (PR #623)
- Rules edition `2026-12-23-20d1220` taken (PR #622)
- Rules edition `2026-12-23-ab6948f` taken (PR #621)
- Rules edition `2026-12-23-f4c4d50` taken (PR #620)
- Changelog: the line of #618 added (#619)
- `RULES.md` L § 14 (4) names the three refusals of the merge script added after the audit of 2026-12-20 (a claim PR opened as a draft, a conflict merge the PR does not state, a done entry that the `STATUS.md` next step still names), and the new (7) names `tools/check-backlog-slips.sh`; Adam adopted it, 2026-12-21 05:25 (PBI-1.100, PBI-1.102, PBI-1.103, PBI-1.104, #618)
- Backlog: the measures of PBI-1.100, PBI-1.102, PBI-1.103 and PBI-1.104 recorded as made, and `STATUS.md` names the checks on `main` (#617)
- Changelog: the line of #614 added (#615)
- Changelog: the line of #611 added (#613)
- Changelog: the line of #610 added (#612)
- Backlog: PBI-1.100 to PBI-1.104 added for the findings F24 to F28 of the incremental audit of 2026-12-20 (a new conditional accept, due 2026-12-28), PBI-1.99 gets its due date, and `STATUS.md` names what lies ahead (#609)
- Backlog: PBI-1.73 and PBI-1.79 to PBI-1.89, the entries of the audit findings, marked done and moved to `docs/BACKLOG-DONE.md`; the 35 PRs merged after #571 show the corrected practice (#608)
- Changelog: the lines of #605 and the Rules edition PR #606 added (#607)
- Rules edition `2026-12-20-e92bf1b` taken (PR #606)
- Backlog: PBI-1.78, PBI-1.97 and PBI-1.35 recorded as done (#605)
- `bootstrap/stubs/bootstrap-project.sh`: `dotnet_sdk_accepted` drops the leading zeros of the patch before the length test, so `10.0.0000000099` is refused (PBI-1.78 point 1, #600)
- `bootstrap/test.sh`: a test runs the `shasum` branch of `hasher` and `sha256_of` of `bootstrap/bash32.sh` on a `PATH` without `sha256sum` (PBI-1.78 point 3, #601)
- `bootstrap/test.sh`: the agreement of a leg's shard counts and the numbering of its shards are checked for every leg of the matrix, not for three named legs (PBI-1.78 point 3, #602)
- `.github/scripts/merge-pr.sh` refuses a check-runs response that holds an element that is not an object, as unreadable, and does not read the runs after it as if the list ended (PBI-1.97 (i), #603)
- `tools/test-merge-pr.sh`: two cases pin the refusal of a completed check run with no conclusion under `--check` and in the merge (PBI-1.97 (ii), #604)
- `tools/test-lock-workflow.sh`: two self-tests keep the good header sentence and add the bad one, so each negative pin on the header of `lock.yml` (not a required check, to be settled before) is caught only by its own pin (#599)
- `.github/workflows/lock.yml`: the header comment says the residual of the `issue_comment` events is accepted, not to be settled before `lock` is required (comment line only), and `tools/test-lock-workflow.sh` pins the sentence (#598)
- `.github/workflows/lock.yml`: the header comment says `lock` is a required check of `main` (comment lines only), and `tools/test-lock-workflow.sh` pins the sentence (#596)
- Changelog: the second copies of the lines of the Rules edition PRs #587 and #589 removed (#595)
- `RULES.md` L § 7 (2) names `lock` as the third required check of `main`, L § 14 (5) and (6) describe the job and its two accepted residuals, the README says three required checks, and PBI-1.93 is marked done and moved to `docs/BACKLOG-DONE.md` (PBI-1.93, #593)
- Backlog: PBI-1.98 done and moved to `docs/BACKLOG-DONE.md`: the two residuals of the lock job's `issue_comment` events accepted and recorded, and the gate line of PBI-1.93 no longer waits for it (#591)
- `.github/scripts/merge-pr.sh` takes a `Crog review:` comment as a verdict, and counts it in the threat-model rule, only when its `author_association` is `OWNER`, `MEMBER` or `COLLABORATOR`; a stranger's comment changes nothing in a merge or in `--check` (PBI-1.96, #588)
- `.github/workflows/lock.yml` posts the status `lock` as `pending` before it runs the check, ends in error when a read, the check or a status POST fails, queues its runs per head and sets the worst state of the open PRs that share a head; the guard for a default branch with no `--check` is removed. `tools/test-lock-run.sh` runs its run block against a fake `gh` in the `build` job, and `tools/test-lock-workflow.sh` pins the changes; its two residuals, for an `issue_comment` event, are PBI-1.98 (PBI-1.94, #584)
- Backlog: the changelog lines of the edition PRs #587 and #589 and the shadow count of PBI-1.93 (c) recorded (#590)
- Backlog: PBI-1.95 marked done and moved to `docs/BACKLOG-DONE.md`; PBI-1.97 added and the `lock.yml` header comment added to PBI-1.94 (#586)
- `.github/scripts/merge-pr.sh --check` judges the check runs of the head as a merge does, `description` and the `pack-*` runs included, with `lock` and `lock-run` left out; a run not completed, or a required check with no run yet, gives "pending" (PBI-1.95, #585)
- Backlog: the decision on PBI-1.95 recorded: `--check` judges `description` and the `pack-*` runs too (#583)
- Rules edition `2026-12-19-8bd29a3` taken (PR #594)
- Rules edition `2026-12-19-6548c10` taken (PR #592)
- Backlog: the count lines of PBI-1.82 to PBI-1.84 say that a Rules edition PR needs no review and is not counted (#582)
- Backlog: the shadow count line of PBI-1.93 corrected (#581)
- Backlog: the records of the lock (#579): the progress line of PBI-1.93 and the follow-ups PBI-1.94 to PBI-1.96 (#580)
- Backlog: PBI-1.93, the lock (a check that runs the merge script's rules on each PR and becomes a required check of `main`), specified (#578)
- Backlog: PBI-1.89 notes that the reviewer now checks that a PR holds one fix (#577)
- Backlog: PBI-1.91 marked done and moved to `docs/BACKLOG-DONE.md`; the line of #574 is under Changed (#576)
- The PR template that ships with a bootstrapped project has a "How tested" heading, a "What the reviewer should look at closely" heading and the session line, as the PR description check demands (PBI-1.91); `tools/test-pr-description-check.sh` tests the template against the check and the bootstrap test pins its headings (#574)
- Backlog: the counts of the conditions PBI-1.73 and PBI-1.79 to PBI-1.84 added: 10 PRs in a row, 5 gated PRs in a row for the verdict findings, counted after #571 (Adam, 2026-12-18) (#573)
- Backlog: PBI-1.92 marked done and moved to `docs/BACKLOG-DONE.md`; the line of #571 is under Added (#572)
- Backlog: PBI-1.92, the mechanisms for the audit findings that the merge script does not yet prevent, specified (#570)
- Backlog: PBI-1.90 marked done and moved to `docs/BACKLOG-DONE.md` (#569)
- Backlog: PBI-1.10 marked done and moved to `docs/BACKLOG-DONE.md` (#568)
- Backlog: PBI-1.90 added, the port of acuteping's merge script and PR description check (#566)
- Backlog: PBI-1.77, the private-repo choice, added (#528)
- Rules edition `2026-12-07-9d5ab0f` taken (PR #559)
- Rules edition `2026-12-07-80e2fba` taken (PR #560)
- Rules edition `2026-12-07-e78983e` taken (PR #561)
- Rules edition `2026-12-14-40a6fc8` taken (PR #562)
- Rules edition `2026-12-17-d41fc97` taken (PR #563)
- Rules edition `2026-12-18-c686691` taken (PR #587)
- Rules edition `2026-12-19-29318d8` taken (PR #589)
- Rules edition `2026-12-18-53e9440` taken (PR #575)
- React Native pack: the README says how the project layout changes for expo-router (#553)
- Rules editions `2026-11-18-5e0933f` and `2026-11-18-28f88ba` taken (PRs #467 and #468)
- Release prep for v2.9.3, v2.9.4 and v2.10.0: the version and changelog lines (PRs #470, #472, #497 and #510)
- `docs/NEXT_SESSION.md`: the newcomer pre-check on v2.11.0 recorded (#525)
- Backlog: PBI-1.54 and the follow-up entries done in #539 to #550 recorded (#551)
- Changelog: the Rules edition PRs #531 to #536 and #538 listed (#552), and lines for #557 and #556 (#558)
- Backlog: PBI-1.79 to PBI-1.89 added for the findings of the incremental audit of 2026-12-18, and PBI-1.73's due date moved to 2026-12-28 (#565)
- Backlog: PBI-1.73's due date moved from 2026-11-30 to 2026-12-21, Adam's decision of 2026-12-18 under Process P-6 § 11 (4) (#564)
- The template repository no longer has `.github/workflows/review.yml` and `.github/workflows/changelog.yml`; a test pins that neither file exists and no workflow posts their markers, and the five tests of the changelog workflow's script are gone with it (#557)
- Rules edition `2026-12-06-048ec80`: the edition text changes in `RULES.md` and in Processes P-1, P-2, P-3, P-5 and P-8 (PR #556)
- A bootstrapped project no longer gets `.github/workflows/review.yml` (a review-ready marker comment) and `.github/workflows/changelog.yml` (a changelog reminder comment): they are out of `bootstrap/manifest.txt` and out of the two READMEs' lists of what the project has, because no rule of the product office provides for automation of that kind in the review flow. The two files stayed in this repository until #557 removed them (#555)
- Backlog: PBI-1.37, 1.39, 1.54, 1.60, 1.61, 1.64, 1.74 and 1.76 marked done and moved to `docs/BACKLOG-DONE.md`; PBI-1.78 added for three loose ends of their reviews; PBI-1.40 notes its points 1 and 4 done
- The header of the shipped setup script links `docs/BACKLOG-DONE.md`, the `STATUS.md` stub says that references in its fields are Markdown links, and the comment on the patch-length guard says what `[` takes (#545)
- `bootstrap/e2e-check.sh --help` says that the rules-edition check runs the copy's own script (#546)
- `bootstrap/test-durations.txt` holds times read from the logs of a real CI run, and `durations-from-logs.sh` times a log's first test from the test step (#550)
- `.shellcheckrc` keeps SC2030 and SC2031 on; the three test suites turn them off in their own files (#539)
- `docs/BACKLOG-DONE.md` is in `bootstrap/not-read-by-tests.txt`, so a PR that only marks an entry done does not run the Bootstrapper matrix (#543)
- Backlog: PBI-1.75 (the setup's note about the .NET SDK) marked done and moved to `docs/BACKLOG-DONE.md`; PBI-1.76 added for its two non-blocking follow-ups (PR #527)
- README: one sentence says the project was developed with the assistance of AI (#529).
- The README stub says in one sentence that the project was developed with the assistance of AI, and a test pins it, carrying out `RULES.md` § 32 (2) of the product office (#530).

### Added
- Rules edition `2026-11-24-3c85b5b`: the edition text gains one paragraph, `RULES.md` § 32 (2) (PR #531)
- Rules editions `2026-11-24-12da8a9` and `2026-11-24-4adeed1`: new edition ids, the text unchanged (PRs #532 and #533)
- Rules edition `2026-11-25-1144bf3`: Process P-1 gains the order of the requests of a startup (PR #534)
- Rules edition `2026-11-25-2e5e651`: Process P-1 § 11 (5) names the reads of a startup in one request (PR #535)
- Rules edition `2026-11-25-fc984a6`: Process P-1 § 11 (5) says the clone made in a startup is the current source for its reads (PR #536)
- Rules edition `2026-11-27-ba1e7e4`: a new edition id, the text unchanged (PR #538)
- Tests for the harness cleanup under `BOOTSTRAP_TEST_KEEP_COPIES` (#540), for `set +m` in a plain run of `coverage.sh run` (#541), for the C# rows of the link check and of `expected_change` (#542), for the shard legs read from the workflow, the literal bash 3.2 pin and the failing hasher (#544), for the pointer check of `.sh` and `.yml` stubs and the exit-2 path of the rules-edition check (#546), and for the install path and the `shasum` branch of `coverage.sh` (#548)
- NEXT_SESSION: the newcomer pre-check on the v2.11.0 candidate, one stop, not a defect (the release prep is PR #524, which no release lists), and `STATUS.md` after the release (PR #526)

### Fixed
- The `.gitignore` of the template, of the bootstrapped project and of the node, web and React Native packs ignores `node_modules` as a directory and as a symlink: the line was `node_modules/`, which git does not match against a symlink, so a shared install linked into a worktree showed as untracked, and a test pins both (#554)
- The Rules edition check says that a push to `main` is not compared, and a failed lookup of the folder at the merge base is exit 2, not "absent" (#547)
- The line coverage run (`bootstrap/coverage.rb`) maps a stamped copy of a script whose commit stamp has upper-case hex digits, as `bootstrap/build.sh` accepts them, and a test pins the shapes of both stamps on the side where a copy is refused (PBI-1.54, item (3)) (PR #537)

## [2.11.0] — 2026-11-23

### Added
- When the pack is `csharp`, the setup tells the person about the .NET SDK in a note that does not stop it ("Press Enter to continue"), and the pack's `global.json` asks for SDK 10.0.100 or any later 10.0 SDK (`rollForward: latestFeature`); the Windows legs of the bootstrapper tests run in nine shards (PBI-1.75) (PR #519)
- Rules edition `2026-11-23-b4bccd0`: the thread name in a progress message carries no PR number, and the staging-file search says what the session does when it finds no entry (PR #523)
- Rules edition `2026-11-23-f808479` (PR #520)
- Rules edition `2026-11-23-cae4996` (PR #518)

### Changed
- Backlog: PBI-1.75 added, specified with a minimum SDK version and put into NOW by Adam (PRs #512, #514, #515, #516, #517)
- Backlog: PBI-1.23 (the C# pack) marked done, with the end-to-end run of 2026-11-23 as evidence, and moved to `docs/BACKLOG-DONE.md` (PR #522)
- Backlog and `STATUS.md`: PBI-1.75 recorded as built, reviewed and merged (PR #521)
- NEXT_SESSION: the newcomer pre-check and the C# end-to-end run on v2.10.0 recorded (PRs #511, #513)

## [2.10.0] — 2026-11-23

### Added
- The setup script offers `csharp` as a fifth pack (answer `5`, or `--pack csharp`), with a C# section in `docs/DEV_INFRASTRUCTURE.md` and a guard test that every folder of `languages/` is in the pack lists of the setup and of the end-to-end check (PBI-1.23 part 2) (PR #504)
- The end-to-end check, `bootstrap/e2e-check.sh`, checks a project made with the `csharp` pack, which needs no `package-lock.json` (PBI-1.23 part 2) (PR #502)
- Rules edition `2026-11-23-7a5adac` (PR #506)
- Rules edition `2026-11-23-dbc106a` (PR #505)
- Rules edition `2026-11-23-633e09d` (PR #503)
- Rules edition `2026-11-23-56f4746`: the startup process says how much of a project's staging file a session reads at startup (PR #500)

### Changed
- `languages/csharp/code-standards.md`: every project under `src/` must target a framework the `net10.0` test project can reference; web, desktop and mobile projects are outside the pack (PBI-1.23 part 2) (PR #507)
- Backlog: PBI-1.23 part 2 (the C# pack offered by the setup) specified and approved by Adam (PR #501)
- Backlog: PBI-1.73 added for the finding F18 of the incremental audit of 2026-11-23 (PR #499)
- Backlog: PBI-1.69 marked done with the release v2.9.4 as evidence (PR #498)
- Backlog and `STATUS.md`: PBI-1.23 part 2 recorded as built (PR #508)
- The changelog lists the Rules editions #503 and #505 (PR #509)

## [2.9.4] — 2026-11-23

### Added
- NEXT_SESSION: the newcomer pre-check on the v2.9.3 candidate, two stops, neither a defect (PR #473)
- `STATUS.md` after the v2.9.3 release (PR #474), and Adam's choice that end-to-end run 5 runs on v2.9.3 (PR #475)
- Rules edition `2026-11-19-b3a6a7b`: one paragraph added to the Rules, the rest of the text unchanged (PR #482)
- Rules edition `2026-11-19-c13d97b`: a new edition id, the text unchanged (PR #487)
- Backlog: PBI-1.66 to PBI-1.72, the findings of the incremental audit of 2026-11-19, due 2026-11-26 (PR #488)
- NEXT_SESSION and `STATUS.md`: end-to-end run 5 started (PR #489), its result so far (PR #490), the re-run of the end-to-end check (PR #491), and Adam's decision that it passed (PR #492)

### Changed
- Backlog: PBI-1.43, PBI-1.50, PBI-1.52 and PBI-1.53 closed, PBI-1.29 and PBI-1.30 marked done (PR #476); PBI-1.42 and PBI-1.44 closed and PBI-1.45 narrowed (PR #480); PBI-1.46 and PBI-1.48 closed (PR #485)
- `memory/context.md`: two directives replaced by citations of the Rules (PBI-1.44) (PR #477)
- `STATUS.md`: the comment at the top cites Process P-9 § 6 (PBI-1.42) (PR #478)
- `docs/NEXT_SESSION.md`: line 7 is a pointer to Process P-1 § 4 (3) and Process P-8 § 4 (PBI-1.66) (PR #493)
- Backlog: PBI-1.66 to PBI-1.68 closed, PBI-1.69 to PBI-1.72 given a status line, and the changelog lists #473 to #493 (PBI-1.67) (PR #494)
- Backlog: PBI-1.70 to PBI-1.72 closed with #495 as evidence, PBI-1.54 item (3) recorded (PR #496)
- Shipped docs cite the Rules in place of restating them: `docs/DEV_INFRASTRUCTURE.md` and the `NEXT_SESSION.md` stub (PBI-1.45) (PR #479)
- Backlog: only the markers of Process P-9 § 2 (2) (PBI-1.51) (PR #481)
- `RULES.md` L § 8 (2): cites the paragraphs it overrides (PBI-1.47) (PR #483), and keeps the session trailers on edition squash commits (PBI-1.49) (PR #486)

### Fixed
- `bootstrap/coverage.sh run` removes its temporary folder and stops the suite when it is interrupted (PBI-1.54, item (3)) (PR #495)
- The changelog reminder that the workflow posts after a merge cites Process P-4 § 5 (1) in place of restating it (PBI-1.45) (PR #484)

## [2.9.3] — 2026-11-18

### Added
- Rules edition `2026-11-11-e009519`: session startup gains a paragraph on reading the Rules again after a session's earlier turns have been replaced by a summary (PR #452)
- Rules edition `2026-11-16-9e09241`: a session chooses the model and effort of the agents it starts, and the default model is the cheaper one, reviews included (PR #453)
- Rules edition `2026-11-16-aa00f03`: a new edition id, the text unchanged (PR #454)
- Rules edition `2026-11-17-425b1d0`: the text of one paragraph changed (PR #455)
- Rules edition `2026-11-17-7e5c44a`: the text of Process P-1 § 1 (2) changed (PR #456)
- Rules edition `2026-11-17-bb66a05`: a record goes into the PR of its work or into one open records PR per repository, and the end-of-session check, the changelog rule and the status-file rule follow (PR #457)
- Rules edition `2026-11-17-e55333d`: the session-end process gains a section on one task per session (PR #459)
- Rules edition `2026-11-17-a112b03`: session startup gains a section on making fewer requests per task, and the merge process changes how a session waits for CI (PR #460)
- Rules edition `2026-11-17-63c045b`: a rule on how many agents run at once, and a rule on sessions whose earlier turns have been replaced by a summary (PR #461)
- Rules edition `2026-11-17-9a67d17`: a new edition id, the text unchanged (PR #462)
- Rules edition `2026-11-18-9f64f5e`: the review process gains one item on what a review's findings are (PR #463)
- Rules edition `2026-11-18-419596b`: one paragraph of the session-end process says what the first message for a fresh session holds (PR #464)
- Rules editions `2026-11-18-39911c8`, `2026-11-18-9058ca0`, `2026-11-18-5e0933f`, `2026-11-18-28f88ba` and `2026-11-18-7dc72e8`: new edition ids, the text unchanged (PRs #465 to #469)
- NEXT_SESSION cut from 134,970 bytes to a short handover: finished entries removed, open ones kept or listed in the new PBI-1.63 (PR #458)
- NEXT_SESSION: the newcomer pre-check on v2.9.2, the state of the release and what is left of PBI-1.54 (PR #444)
- `STATUS.md` and NEXT_SESSION after the v2.9.2 tag (PR #446)
- Tests for 32 lines of the setup script that no test reached, each shown to fail with its line broken, and PBI-1.54's progress: what is covered, what is unreachable and why (PBI-1.54 item (1), first group) (PR #447)
- Tests for the rest of the setup script's lines that no test reached, and PBI-1.54's record of every other such line: run but not counted, no command, unreachable or not observable, with the reason (PBI-1.54 item (1), second group) (PR #450)
- Backlog: PBI-1.64, the `STATUS.md` stub lacks the links rule of P-9 § 6 (7), and PBI-1.65, a proposal on the lag between Rules edition PRs and releases (PR #471)

### Fixed
- A stop of the setup script between two steps no longer names the step that had finished as still running: it says "after:" with that step, and a stop at a question names the question (end-to-end run 2, finding r2b) (PR #445)

## [2.9.2] — 2026-11-08

### Added
- Rules edition `2026-11-07-4fdfd54`: session startup gains a paragraph on the startup report (PR #410)
- Backlog: PBI-1.55, bootstrap options for an umbrella, and the decision that the concept is developed in this template (PR #411)
- Backlog: PBI-1.56 to PBI-1.58, template work that the product office's backlog held until now (PR #417)
- Backlog: PBI-1.55, the paths for existing repositories (PR #418)
- Backlog: PBI-1.59, the bootstrapper's README lists what it can set up (PR #419)
- Rules edition `2026-11-08-9239d41`: a new edition id, the text unchanged (PR #422)
- Rules editions `2026-11-08-7160ddd` and `2026-11-08-1233ece`: new edition ids, the text unchanged (PRs #426 and #427)
- Rules edition `2026-11-08-54894ce`: the delegation line of session startup names scheduled-task changes, tool installs and branch deletions (PR #430)
- Backlog: the `DONE` entries move to `docs/BACKLOG-DONE.md`, which `docs/BACKLOG.md` includes for vizi; `RULES.md` L § 2 (1) names the file (PR #429)
- Backlog: PBI-1.60 and PBI-1.61, follow-ups of the move (PR #431)
- Rules edition `2026-11-08-b70fd0c`: a new edition id, the text unchanged (PR #432)
- Rules edition `2026-11-08-6f35986`: session startup marks a file read in part on purpose, where no paragraph requires it in full (PR #435)
- Rules edition `2026-11-08-b47d79c`: a new edition id, the text unchanged (PR #436)
- Rules edition `2026-11-08-8378c33`: in `STATUS.md` fields, references to linkable things are written as links (P-9 § 6 (7)) (PR #438)
- Rules edition `2026-11-08-16a4865`: a new edition id, the text unchanged (PR #439)
- Rules edition `2026-11-08-9acd383`: the process on refusals gains P-5 § 7, on avoiding needless permission prompts (PR #442)
- NEXT_SESSION: the newcomer pre-check on v2.9.1 passed (PR #412); `STATUS.md` after the v2.9.1 tag (PR #414)
- Tests for 46 more lines of the setup script, with stand-ins that fail one gh or git call on purpose; the setup script is at 96.8% line coverage (PBI-1.54 part (b)) (PR #416)

### Changed
- The lint and format steps of `build` start with `set -euo pipefail` and their tests forbid a `shell:` key; `.shellcheckrc` and `.simplecov` need a test change like code; the coverage results download runs even when a test shard failed, so the gate prints its figure (PBI-1.54 part (a)) (PR #415)
- Ctrl-C while the setup script waits on a gh call now shows the stop and the command to continue: gh's output is redirected on gh itself, not on the function that runs it, so the stop no longer goes into a temporary file that is then deleted (PR #425)
- Ctrl-C while the setup script waits at a question now shows the stop: the question no longer silences error output while it waits for the answer (PR #428)

## [2.9.1] — 2026-11-07

### Added
- Recorded the newcomer pre-check on v2.9.0, findings p2.9.0-a to -c; `STATUS.md` after the tag (PR #376)
- Backlog: PBI-1.41 spec, approved by Adam (PR #378)
- Backlog: the findings of the product office's audit of 2026-11-06, PBI-1.42 to PBI-1.53 (PR #380)
- NEXT_SESSION: Adam's input for the p2.9.0-b and -c fixes (PR #383)
- CHANGELOG: PRs #376 to #383 (PR #384)
- Backlog: PBI-1.41 part (a) done, and the follow-ups from its review (PR #385)
- NEXT_SESSION: for p2.9.0-c, the first message is a pre-written one (PR #387), and the steps on Android (PR #388)
- CHANGELOG: PRs #384 to #388 (PR #390)
- CHANGELOG: PRs #389 to #391 (PR #394)
- Backlog: PBI-1.41 part (b) done, and the follow-ups from its review (PR #395)
- Backlog: the PBI-1.41 spec counts the copies of the scripts the tests run, approved by Adam (PR #396)
- The test harnesses keep the script copies they ran when `BOOTSTRAP_TEST_KEEP_COPIES=1`, for the coverage run (PBI-1.41 part (c1)) (PR #393)
- `THIRD-PARTY-NOTICES.md`: bashcov and simplecov (PR #397), then ShellCheck and shfmt (PR #404)
- CHANGELOG: PRs #393 to #396 (PR #398)
- Backlog: PBI-1.41 part (c1) done (PR #399); review inputs outside P-3 § 2, and Adam's decision that the merged four get no new reviews (PR #401, PR #402)
- Backlog: PBI-1.41 done, and PBI-1.54 for the tests of the lines no test reaches and the review follow-ups; `STATUS.md` (PR #405)
- CHANGELOG: PRs #397 to #404 (PR #406)
- NEXT_SESSION: for p2.9.0-c, where the new-session button is on Android (PR #408)

### Changed
- The Rules edition: 2026-11-06-643aba6 (PR #377), then 2026-11-06-d0973c4 (PR #382), then 2026-11-06-7b6a5b5 (PR #391)
- `build` lints the template's own scripts with shellcheck 0.11.0, pinned by its hash, and fails on any finding; `.shellcheckrc` turns off three checks the scripts break on purpose (PBI-1.41 part (a)) (PR #379)
- The bootstrapper's README and the setup's closing screen say to choose all files when adding the GitHub project to the Claude Project, how to start a chat in it on a computer and on an Android phone, and give the first message as text to copy: the start line of the Rules edition's P-1 § 2 (5), filled in with the project's owner and name on the screen (newcomer pre-check findings p2.9.0-b and -c) (PR #407)
- `bootstrapper-test` gates the line coverage of the template's own scripts at 80%: the Ubuntu test jobs run under bashcov 4.0.2 and simplecov 1.3.2, pinned by their hashes, keep the script copies the tests ran, and upload their results; the gate maps each true copy onto its script (`bootstrap/coverage.sh`, `bootstrap/coverage.rb`, `.simplecov`) (PBI-1.41 part (c2)) (PR #397)
- `RULES.md` L § 7 (3): the dated condition of the sign-off is replaced by the override that puts the coverage gate in `bootstrapper-test` (PR #403)
- Three tests that failed under coverage tracing now pass under it; two of them now give the gate step the environment GitHub gives it, so their failing cases fail for the right reason (PBI-1.41 part (c1)) (PR #393)
- The template's 21 scripts are formatted with `shfmt -i 2 -ci` (shfmt 3.14.1), with no change in behaviour (PBI-1.41 part (b)) (PR #386)
- `build` checks the format of the template's own scripts with shfmt 3.14.1 (`-i 2 -ci -d`), pinned by its hash, and fails on any difference (PBI-1.41 part (b)) (PR #389)

## [2.9.0] — 2026-11-06

### Added
- Release prep for v2.8.5 (PR #322)
- Recorded in NEXT_SESSION that the newcomer pre-check passed on the v2.8.5 candidate (PR #323)
- Recorded v2.8.5 as released and verified; run 5 next (PR #324)
- Backlog: PBI-1.34, several nightly persona runs when what a newcomer reads has changed (PR #325)
- Backlog: PBI-1.35, keep the clean-session checklist, drop `..wrap` and pins (PR #326)
- `CLAUDE.md`: every reply to the product owner ends with a "For you" block (PBI-1.32) (PR #327)
- Backlog: PBI-1.25 progress, parts 1 and 2 merged (PR #331)
- Backlog: PBI-1.25 part 4 measured, outside scope for its target (PR #332)
- PBI-1.26 spec: exclude macOS as a supported platform for now (PR #333)
- Backlog: PBI-1.25 part 4 dropped (PR #335)
- Backlog: PBI-1.25 done, part 3 dropped (PR #336)
- Backlog legend: the MOVED marker (PR #338)
- NEXT_SESSION: follow-ups from the review of PBI-1.26 PR 1 (PR #339)
- The bash 3.2 leg of the Bootstrapper tests on Linux: GNU bash 3.2.57 built from source by `bootstrap/bash32.sh`, cached by `bash32-cache.yml`, run in 8 shards, judged by the shard gate (PBI-1.26 PR 1) (PR #337)
- `CLAUDE.md`: "Both agents: third-party code and IP", the product office rule on using code, firmware, designs and assets the project did not write (PR #345)
- Backlog: PBI-1.26 done; PBI-1.27's scope names #340 (PR #341)
- CHANGELOG: PRs #331 to #340 (PR #342)
- NEXT_SESSION: item 19, points 1 and 5 answered (PR #343)
- Backlog header: link to vizi's backlog format spec (PR #344)
- CHANGELOG: PR #345 (PR #346)
- Backlog: PBI-1.36, harden the bash 3.2 leg of the Bootstrapper tests (PR #347)
- Notes: PBI-1.36 done, item 19 resolved; CHANGELOG for PRs #341 to #350 (PR #351)
- NEXT_SESSION: to-do 5 done (PR #352)
- Backlog: PBI-1.37, follow-ups to PBI-1.36; NEXT_SESSION item 20 resolved (PR #353)
- `CLAUDE.md`: text the product owner is to paste is given as a code block (PR #355)
- `.github/scripts/check-rules-edition.sh`, the check that a copy of the Rules edition is an unchanged build output, run by the template's `build` in template mode (PR #357)
- Backlog: PBI-1.38, ship the Rules edition to new projects (PR #360)
- Backlog: PBI-1.39, follow-ups to the Rules edition check (PR #362)
- The Rules edition, the public edition of the product office's Rules, in `bootstrap/stubs/rules/`: edition 2026-11-06-b9a15ae (PR #365), replaced by 2026-11-06-5b3a7bb (PR #372) and 2026-11-06-821d361 (PR #374)
- The `build` check of every new project checks its copy of the Rules edition against its `EDITION` (PR #361)
- `bootstrap/e2e-check.sh` checks the Rules edition in the made project (PR #367)
- Backlog: PBI-1.38 done, and PBI-1.40, its follow-ups (PR #368)
- Backlog: PBI-1.41, lint, format and line coverage gates for this repository's own scripts, due 2026-11-13 (PR #370)

### Changed
- CI and the pack checks run on pull requests and on pushes to `main` only, not twice per branch push; a check in the `build` job keeps it so (PBI-1.25 part 2) (PR #329)
- The Bootstrapper tests run in a shard count per OS (ubuntu 4, macOS 5, Windows 8), with measured durations for every test; the Windows leg's wall time fell from about 23 to about 12.5 minutes (PBI-1.25 part 1) (PR #328)
- On a Mac the setup stops at once with a plain message, before it changes anything, and the macOS leg and the macOS steps in the READMEs are out of the Bootstrapper tests and docs: macOS is not supported for now (PBI-1.26 PR 2; PBI-1.27 brings it back) (PR #340)
- The Bootstrapper's bash 3.2 leg is split and held to the shard-time limit by its own measured durations (a new `ubuntu-bash32` column), not ubuntu's; the fixed floor of 8 shards is gone (PBI-1.36 part 1) (PR #348)
- `bootstrap/bash32.sh` takes no hash from the environment: the `BASH32_SHA256` test hook is gone, and the tests fake the hasher instead (PBI-1.36 part 2) (PR #349)
- Time limits on getting bash 3.2: `curl --max-time` on each download, and `timeout-minutes` on the "Get bash 3.2" steps and on the jobs that run them (PBI-1.36 part 3) (PR #350)
- The template's `build` fails a change that deletes the Rules edition folder (PR #358)
- New projects get a `CLAUDE.md` entry point that points to the Rules edition and a `RULES.md` for their local rules, which opens with the project's sign-off to the Rules; they no longer get `memory/roles.md`, `memory/standards.md`, `docs/CROG_ONBOARDING.md`, `docs/ROUTINES.md` or `docs/decisions/0001-rebuild-workflow.md` (PBI-1.38) (PR #363)
- The backlog, `STATUS.md` and README stubs give the formats the Rules edition points to (PBI-1.38) (PR #364)
- Shipped files point to the Rules edition instead of restating its rules (PBI-1.38) (PR #366)
- The template itself is bound to the product office's Rules: `RULES.md` holds its sign-off and its local rules, `CLAUDE.md` is a short entry point, and `memory/roles.md`, `memory/standards.md`, `docs/CROG_ONBOARDING.md` and `docs/ROUTINES.md` are gone (PR #369)
- `memory/project.md`: the goals follow the cutover (PR #371)
- `STATUS.md` after the cutover (PR #373)

## [2.8.5] — 2026-10-30

### Added
- Release prep for v2.8.4 (PR #312)
- `STATUS.md`: the newcomer persona pre-check comes before run 5; the run 5 tester is no longer a blocker (PR #313)
- PBI-1.30 spec: the newcomer persona pre-check (PR #314)
- Recorded in NEXT_SESSION and `STATUS.md` that v2.8.4 is released and verified, with GitHub showing the bootstrapper's own README (PR #316)
- The newcomer persona pre-check (PBI-1.30): `docs/NEWCOMER_PRECHECK.md` (the persona, its fixed instruction, the procedure, the stand-in values, the pass rule) and the harness test that writes the screen of the setup a newcomer meets (PR #315)
- Recorded in NEXT_SESSION the pre-check on v2.8.4, findings p2.8.4-a to -d (PR #317)
- Recorded in NEXT_SESSION that p2.8.4-c is fixed and p2.8.4-e found; the PBI-1.30 entry follows #318's wording (PR #320)

### Changed
- On Windows, the guide for a missing Node.js says to type `q` at the pause and copy the command it shows, then close the window, open Git Bash from the Start menu and run that command; the README says the same (p2.8.4-c) (PR #318)
- After the setup, the README and the script's closing lines say how to create a Claude Project and add the GitHub project to it, with links to Claude's help pages (p2.8.4-a, p2.8.4-d) (PR #319)
- On Windows, the guides for a missing git and a missing or old gh end the same way as the Node.js guide (p2.8.4-e) (PR #321)

## [2.8.4] — 2026-10-30

### Added
- Release prep for v2.8.3 (PR #297)
- Recorded in NEXT_SESSION that winget stays in the script's gh guide (r3b) (PR #298)
- Recorded in NEXT_SESSION and `STATUS.md` that v2.8.3 is released and verified; run 3 next on it (PR #299)
- Recorded run 3 on v2.8.3 as passed; PBI-1.17 done; run 5 next (PR #300)
- Backlog: PBI-1.29, the bootstrapper needs nothing from the template (PR #301)
- NEXT_SESSION: Adam rehearses run 5 first, on v2.8.3 (PR #302)
- Recorded the run 5 rehearsal findings r5r-a to r5r-g; PBI-1.29 widened to the bootstrapper's own README (PR #303)
- PBI-1.29 spec, confirmed by Adam, and the draft of the bootstrapper's own README; the template README's setup part marked for the build to copy and ordered for a newcomer; "Working from another computer" in the README a new project starts with; backlog PBI-1.31, the Claude parts of a project as an add-on (`[LATER]`) (PR #304)
- Backlog: PBI-1.30, a newcomer persona as a pre-check before human runs (PR #305)
- The bootstrapper gets its own README: the release build writes `.github/README.md` from `bootstrap/bootstrapper-README.md` with the template README's setup part copied in, so the steps exist in one place; `languages/README.md` no longer ships (PBI-1.29) (PR #306)
- Backlog: PBI-1.32, the product office's "For you" rule in `CLAUDE.md` for every bootstrapped project, and PBI-1.33, a regular check for new versions of the language packs' components (PR #307)
- Backlog: PBI-1.33, Adam's WHAT and the path for urgent updates (PR #308)
- The setup section of the README a new project starts with is headed "Finishing the setup", with nothing asking the reader to delete it; the setup removes `.github/README.md`; `e2e-check.sh` checks that it is gone (PBI-1.29) (PR #309)
- What ships no longer points to the template outside the record of origin: `docs/DEV_INFRASTRUCTURE.md` and `docs/ROUTINES.md` lose their template pointers, and the setup removes the other packs' sections from `docs/DEV_INFRASTRUCTURE.md` instead of linking them to the template (PBI-1.29) (PR #310)
- Recorded in NEXT_SESSION that the run 5 rehearsal findings r5r-a to r5r-g are addressed by PBI-1.29, with r5r-d's leftover in the project README kept for later (PR #311)

## [2.8.3] — 2026-10-29

### Added
- Release prep for v2.8.2 (PR #270)
- Recorded in NEXT_SESSION, `STATUS.md` and CHANGELOG that v2.8.2 is released and verified (PR #272)
- The C# base language pack, part 1 (PBI-1.23): `languages/csharp/`, a class library, a console app and an xUnit v3 test project on .NET 10, with `dotnet format`, a build with nullable reference types and every warning an error, and an 80% line coverage gate over every project under `src/`; its job in `packs.yml` and its rows in the layout table. The setup does not offer it yet (part 2) (PR #271)
- Backlog: PBI-1.23 part 1 merged, review note N8 kept for part 2 (PR #273)
- Backlog: PBI-1.23 blocked while part 2 waits on the end-to-end runs (PR #275)
- A check that `STATUS.md` and the shipped stub keep the headings the product owner's overview reads (`tools/check-status.sh`, run in the `build` job; NEXT_SESSION item 15) (PR #276)
- The README and the stub README that ships to projects have a section "Working without Claude": what works without Claude, what does not, and how a team of people works with the project (product office PO-62) (PR #277)
- Backlog: PBI-1.24, a setup option for whether a project includes Claude support (PR #278)
- Backlog: PBI-1.25, CI that costs less per change without loosening the testing requirement (PR #279)
- Backlog: PBI-1.26, exclude macOS for now while keeping its code working, and PBI-1.27, re-enable it (PR #281)
- Backlog: PBI-1.28, the setup checks that the computer meets the minimum versions of everything it needs to finish (PR #282)
- Backlog: PBI-1.27 brings macOS back together with PBI-1.28's minimum-version checks (PR #284)
- End-to-end run 3 moves from macOS to Windows (Git Bash) in NEXT_SESSION and `STATUS.md`; backlog: PBI-1.26 does not wait for the end-to-end runs (PR #285)
- Backlog: PBI-1.25 to NEXT, in the unattended batch; it does not wait for the end-to-end runs (PR #286)
- Recorded end-to-end runs 3 and 4 on v2.8.2 in NEXT_SESSION and `STATUS.md`: run 3 (python, Windows, Git Bash) stopped at finding r3f, the python project's `build` failing; run 4 (react-native, `--non-interactive`) passed (PR #287)
- End-to-end run 3, r3f: the chain test (`packs.yml`) builds each pack's project with the files the setup keeps in `languages/<pack>/`, as the setup does, and the python pack's `code-standards.md` now passes ruff's format check, which failed `build` in every python project set up with v2.8.2 (PR #288)
- Recorded in NEXT_SESSION that r3f is fixed on main (PR #289)
- End-to-end run 3, r3d: a no at "Proceed?" stops like every other stop: it saves the answers and shows the command to start again with `--again` (with `--resume`, the command to continue), so an Enter by accident no longer means typing every answer again (PR #291)
- End-to-end run 3, r3e: the note under the wait for the project's checks says on its own what the limit is ("The script waits at most 20 minutes for build to pass. ...") (PR #292)
- End-to-end run 4, r4a: on Windows the npm guide says why Git Bash must be opened again from the Start menu: a window opened from an existing one keeps the old list of folders where programs are found, so it would not find the new npm (PR #293)
- End-to-end run 3, r3a: README step 0 says every choice of the Git for Windows installer is kept as it is, the editor (Vim) included, Next on each screen and Install on the last one; the setup script never opens that editor (PR #294)
- End-to-end run 3, r3b: README step 0 and the script's gh guide (Windows without winget) name the option cli.github.com shows: Download MSI, not WinGet (PR #295)
- Recorded in NEXT_SESSION what was checked in the script for r3c (the Git Bash window that stopped responding at the git check); no cause found, left open (PR #296)

## [2.8.2] — 2026-10-28

### Added
- Release prep for v2.8.1 (PR #258)
- Recorded in NEXT_SESSION, `STATUS.md` and CHANGELOG that v2.8.1 is ready to tag, with the plan for the tablet and Mac runs (PR #259)
- Recorded in NEXT_SESSION and `STATUS.md` that v2.8.1 is released and verified (PR #260)
- Recorded end-to-end run 2 repeated on a Windows tablet with nothing installed, its result and findings r2f to r2l, in NEXT_SESSION and `STATUS.md` (PR #261)
- End-to-end run 2 repeated, r2h: README step 0 and the script's sign-in guides say that GitHub may first ask you to sign in, before the page for the code (PR #262)
- End-to-end run 2 repeated, r2i and r2j: on Linux and in WSL the npm guide says to choose Linux on nodejs.org and, after the install, to start the script again in a new window, where the new npm is found (PR #263)
- End-to-end run 2 repeated, r2f and r2g: README step 0 has a step for Linux on Windows (WSL): `wsl --install -d Ubuntu`, what to do when Ubuntu does not appear, the first start, the user name and password (PR #264)
- Recorded in NEXT_SESSION and `STATUS.md` that r2f to r2j are fixed, with the reviews' notes (PR #265)
- End-to-end run 2 repeated, r2k: the README says a physical keyboard is recommended, not required, and that Ctrl-Q wakes a window that stopped after text was selected in it (PR #266)
- End-to-end run 2 repeated, r2l: at a stop the script saves the answers next to itself and shows a short command, `cd <folder> && bash bootstrap-project.sh --again`, which works from a new window too (PR #267)
- Recorded in NEXT_SESSION and `STATUS.md` that r2k is done and r2l decided (PR #268)
- Backlog: PBI-1.23, the C# base language pack, built in two parts so it cannot delay acuteping (PR #269)

## [2.8.1] — 2026-10-28

### Added
- Release prep for v2.8.0 (PR #251)
- Recorded in NEXT_SESSION, `STATUS.md` and CHANGELOG that v2.8.0 is released and verified, with the Git Bash check of r1f (PR #253)
- Recorded end-to-end run 2 (Linux through WSL), its result and findings r2c to r2e, in NEXT_SESSION and `STATUS.md` (PR #254)
- End-to-end run 2, r2c: the README says to open https://github.com/login/device yourself when gh cannot open a browser, as in WSL (PR #256)
- End-to-end run 2, r2d: README step 1's folder example makes the folder first, so it works on every system (PR #257)
- End-to-end run 2, r2e: in WSL, an npm on a Windows drive (the Windows one, reached through WSL) counts as no npm, and a guide says how to install Node.js inside Linux (PR #255)

## [2.8.0] — 2026-10-27

### Added
- Release prep for v2.6.0; it was left out of the 2.7.0 section (PR #230)
- Release prep for v2.7.0 (PR #244)
- Recorded in NEXT_SESSION, `STATUS.md` and CHANGELOG that v2.7.0 is released and verified (PR #245)
- Run 2 of the end-to-end runs is on Linux, through WSL (PR #246)
- Recorded run 1 on v2.7.0, its result and findings r1f to r1i, in NEXT_SESSION and `STATUS.md` (PR #249)
- Run 1 is not repeated again; run 2 is interactive and checks the fixes for r1f to r1i (PR #250)
- End-to-end run 1, r1f: keys typed while the script works are dropped before the run offer, "Proceed?" and the guide pause, so a stray Enter no longer answers them; a Ctrl-C there leaves the terminal as it was (PR #247)
- End-to-end run 1, r1g to r1i: questions, the lines that explain them, commands and the log each have their own colour, with a four-line colour key; the stars of the wait are not dim and stand on a line of their own; a blank line separates questions from the log that follows (PR #248)
- End-to-end run 1, r1g: the lines that explain a question are bold magenta, not yellow, which is hard to read on a light background (Adam's choice) (PR #252)

## [2.7.0] — 2026-10-27

### Added
- PBI-1.22: the harness's stand-ins start with fewer processes (PR #224)
- PBI-1.22: the every-guide test runs with far fewer processes (PR #225)
- PBI-1.22: the OS matrix runs only when a PR touches what the tests read (PR #228)
- Recorded the product owner's answers on #224, #225 and #228 (PR #231)
- Recorded in NEXT_SESSION and `STATUS.md` that v2.6.0 is released and verified (PR #232)
- PBI-1.22: refreshed the measured test durations after #224 and #225 (PR #233)
- Fixed a flaky test: the failing fake awk reads its input before it fails (PR #234)
- Recorded the repeated end-to-end run 1 on v2.6.0, its result and findings, in NEXT_SESSION (PR #238)
- PBI-1.22 marked done with the measured result (PR #241)
- `bootstrap-project.sh --version` prints the version of the script and the commit it was built from (PR #240)
- End-to-end run 1, r1c: after a no at a guided check, the script offers the command again (PR #236)
- Added CHANGELOG entries for PRs #224, #225, #228, #231, #233, #234 and #241 (PR #242)
- End-to-end run 1, r1d: the instruction and the command to run are in two colours, the progress log is dim, and a colour key opens a run with colour (PR #237)
- Recorded the v2.7.0 handoff in NEXT_SESSION (PR #243)
- End-to-end run 1, r1b: every guide, stop message and README step that has the user run `gh auth login` or `gh auth refresh` says to answer Yes when gh asks "Authenticate Git with your GitHub credentials?" (PR #235)
- End-to-end run 1, r1e: `--without-deploy` carries a no to "Add the publishing files?" in the continue command; a resumed run past the pack step takes the choice from the setup's change, and the copy's check works in Git Bash on Windows (PR #239)

## [2.6.0] — 2026-10-27

### Added
- Tests: no `grep -q` at the end of a pipe under pipefail, which made tests flaky through SIGPIPE; a lint keeps it out (PR #208)
- Release prep for v2.5.0 (PR #212)
- Added PBI-1.21: the release tag created by merging the release prep, for the template and every bootstrapped project (PR #213)
- An empty `STATUS.md` stub ships with every bootstrapped project (PR #214)
- Added the template's own `STATUS.md` (PR #215)
- Recorded NEXT_SESSION item 15's status: `STATUS.md` as the contract the product office reads, and its follow-ups (PR #216)
- Recorded in NEXT_SESSION that v2.5.0 is released and verified (PR #217)
- Added CHANGELOG entries for PRs #208, #212-#214, #217 (PR #218)
- `STATUS.md`: a blocker that waits on the product owner starts with "Product Owner:", in the shipped stub and the template's own file (PR #219)
- Added PBI-1.22: make the template's CI faster without losing coverage (PR #220)
- CLAUDE.md: parallel sessions coordinate through the repo (claim PRs, listing open PRs, merging instead of rebasing) (PR #222)
- CLAUDE.md: the `STATUS.md` rule for both agents (PR #223)
- Parked two PBI-1.22 questions for the product owner in NEXT_SESSION and STATUS.md, and the lesson to batch doc-only changes (PR #226)
- PBI-1.22: the bootstrap test shards of each OS leg are split by measured test duration (`bootstrap/test-durations.txt`, made by `bootstrap/durations-from-logs.sh`); `bootstrapper-test` still fails unless every test ran exactly once (PR #227)
- Added CHANGELOG entries for PRs #220, #226 and #227 (PR #229)

## [2.5.0] — 2026-10-26

### Added
- Added PBI-1.18: shorten the Windows leg of `bootstrapper-test` (PR #177)
- Recorded in NEXT_SESSION that the release prep merged (#176), the PBI-1.18 state and what waits for Adam (PR #179)
- Staged the product office overview idea as NEXT_SESSION item 15 (PR #180)
- Recorded the decision to release v2.4.0 with the tag straight after the release prep (PR #181)
- Staged the multi-agent bootstrapped project idea as NEXT_SESSION item 16 (PR #182)
- Added PBI-1.19: make the setup command short enough to type (PR #183)
- PBI-1.18: the bootstrap script's tests run in 4 shards per OS leg; `bootstrapper-test` also fails when a shard is missing or a test ran twice or not at all (PR #178)
- Added CHANGELOG entries for PRs #177-#183 (PR #184)
- Recorded in NEXT_SESSION the verified v2.4.0 release, Adam's answer on #178 and the end-to-end run plan (PR #185)
- Marked PBI-1.18 done (PR #186)
- Added CHANGELOG entries for PRs #184-#186 (PR #187)
- Dated the 2.4.0 entry by its release, 2026-10-23 (PR #188)
- Recorded the decision that a release is dated by the day its tag and GitHub release are created (PR #189)
- Added CHANGELOG entries for PRs #187-#189 (PR #190)
- Staged Adam's unanswered question on saved setup answers as NEXT_SESSION item 17 (PR #191)
- CLAUDE.md: sessions delete their fired one-shot scheduled tasks (PR #192)
- CLAUDE.md: ground rule against loose ends (PR #193)
- Recorded the findings of end-to-end run 1 in NEXT_SESSION (PR #194)
- README step 0 says how to open Git Bash (run-1 finding 1) (PR #195)
- Added PBI-1.20: the user journey from an itch to a project (PR #196)
- Staged rolling back a bad release by re-tagging as NEXT_SESSION item 18 (PR #197)
- The bootstrap script says why the default answer to "Proceed?" is no (run-1 finding 5) (PR #198)
- The product owner question says where its default comes from (run-1 finding 4) (PR #199)
- `changelog.yml` posts no reminder on a PR that already changed CHANGELOG.md, such as a project's setup PR (run-1 finding 11) (PR #200)
- Added the bootstrapper's tagline to PBI-1.20 (PR #201)
- The bootstrap script sets its questions, the plan, its stops and the closing "What to do next" apart from its progress log: one blank line before each, and one restrained colour on the lines to act on when writing to a terminal (`NO_COLOR` and `TERM=dumb` turn it off) (run-1 finding 8) (PR #202)
- The bootstrap script prints the command to continue before its first change on GitHub, so a stop that runs no trap (Ctrl-C in Git Bash) still leaves it (run-1 finding 6) (PR #203)
- While it waits for `build`, the bootstrap script shows a `*` per second and a "Checking the build status" line with the time waited against the limit, gives the checks page link, and says that the minutes are a limit and what happens then (run-1 finding 9) (PR #204)
- A `--resume` run shows the six steps of the plan, with the steps done and the next one marked (run-1 finding 7) (PR #205)
- The closing text says to create a Claude Project for the project and chat inside it, and its last line says Clead is there to help when stuck; the READMEs match (run-1 finding 10) (PR #206)
- A `--resume` run that first misses the project keeps `--resume` in the command it shows once the project is found (PR #207)
- `e2e-check.sh` no longer stops with exit 141 when the copy has thousands of unsaved files (PR #209)
- The PBI-1.14 spec text in the backlog follows the run-1 fixes (PR #210)
- Recorded the status of every run-1 finding, the open review notes and what waits for v2.5.0 in NEXT_SESSION (PR #211)

## [2.4.0] — 2026-10-23

### Added
- Prepared the 2.3.0 changelog (PR #126)
- Closed NEXT_SESSION item 7 after the verified v2.3.0 release (PR #127)
- Marked PBI-1.16 Part 1 (protection of the bootstrapper's `main`) done in the backlog (PR #128)
- Recorded Adam's PBI-1.14 decision that `--resume` refuses a repo stamped by an older bootstrapper version, and his go for slices S1 and S3 (PR #129)
- PBI-1.14 S3: `packs.yml` creates the lockfile with `npm install --package-lock-only`, the command the bootstrap script will use (PR #130)
- PBI-1.14 S1: the pack layout table moved into `bootstrap/stubs/bootstrap-project.sh` (`layout-pack` subcommand); `tools/layout-pack.sh` is a wrapper; the script ships at the bootstrapper root, executable and LF (PR #131)
- Recorded PBI-1.14 S1 and S3 done in NEXT_SESSION, with the deferred review notes (PR #132)
- PBI-1.14 S2: `build.sh` stamps the version and commit into the script as well as `CHANGELOG.md`, in place, keeping the executable bit (PR #133)
- Added CHANGELOG entries for PRs #126-#133 (PR #134)
- Recorded PBI-1.14 S2 done in NEXT_SESSION (PR #135)
- PBI-1.14 S4: the bootstrap script's test harness (`bootstrap/test-bootstrap-project.sh`), the `BOOTSTRAP_GH` and `BOOTSTRAP_RUN` test hooks and the message helpers in `bootstrap-project.sh`; `bootstrapper-test` runs the harness (PR #136)
- Recorded PBI-1.14 S4 done in NEXT_SESSION and parked its review notes (PR #137)
- Recorded the temporary arrangement until 2026-10-05 13:00 UTC: Clead runs in a Claude Code cloud session and starts Crog as subagents; added NEXT_SESSION item 12 (PR #138)
- Corrected the evidence behind the 2026-10-01 decision on Crog sessions in `memory/decisions.md`; the decision stands (PR #139)
- Added Adam's token-use hypothesis and Clead's data to NEXT_SESSION item 12 (PR #140)
- Added CHANGELOG entries for PRs #136-#140 (PR #141)
- Staged the template's value and target user in NEXT_SESSION item 13 (PR #142)
- Recorded Adam's answer on PBI-1.14 in NEXT_SESSION item 13 (PR #143)
- Staged Adam's entry-point idea in NEXT_SESSION item 13 (PR #144)
- Reworded NEXT_SESSION item 13 question 3 to Adam's one-path model (PR #145)
- PBI-1.14 S6: the bootstrap script's inputs and their validation (PR #146)
- Session handoff in NEXT_SESSION: S6 done, item 5 audit, items 13 and 14 (PR #147)
- PBI-1.14 S7: guided checks on this computer before setup (PR #148)
- PBI-1.14 S8: guided GitHub checks before setup (PR #149)
- PBI-1.14 S9: the plan, then create the project and protect `main` (PR #150)
- Recorded PBI-1.14 S7 to S9 and their review notes in NEXT_SESSION (PR #151)
- PBI-1.14 S10: the copy on this computer, its line of work, the pack and the tidy-up (PR #152)
- PBI-1.14 S11: fill the placeholders from one fixed table (PR #153)
- PBI-1.14 S12: lockfile, licence and CHANGELOG (PR #154)
- PBI-1.14 S13: self-check, commit, push and setup PR (PR #155)
- PBI-1.14 S13a: check the licence in the preflight and Actions after protect (PR #156)
- Recorded PBI-1.14 S10 to S13a and their review notes in NEXT_SESSION (PR #157)
- PBI-1.14 S14: wait for build, require it, merge, finish and report (PR #158)
- PBI-1.14 S15: resume, failures and private repos (PR #159)
- Recorded PBI-1.14 S14 and S15 and their review notes in NEXT_SESSION (PR #160)
- PBI-1.14 S5: `bootstrapper-test` as one aggregate check over an OS matrix (PR #161)
- Recorded PBI-1.14 S5 and its review notes in NEXT_SESSION (PR #162)
- CI: run the bootstrapper workflow once per PR push and cancel superseded runs (PR #163)
- PBI-1.14 S16: `bootstrap/e2e-check.sh`, the read-only checker for the end-to-end runs (PR #164)
- Recorded S16 merged and the #163 and S16 review notes in NEXT_SESSION (PR #165)
- PBI-1.14 S17: docs and process (PR #166)
- Recorded the handover of the Clead role (app and cloud Claude Code) in NEXT_SESSION (PR #167)
- Recorded S17 merged (#166), the handover state, and S18 as next in NEXT_SESSION (PR #168)
- PBI-1.14 S18a: refuse a CRLF README or CHANGELOG before anything is written (PR #169)
- PBI-1.14 S18b: gh preflight, bare-word message, help and plan wording (PR #171)
- Recorded S18 merged (#169, #171), follow-ups and deferred items in NEXT_SESSION (PR #172)
- Handed the Clead role back to the Claude app in NEXT_SESSION (PR #173)
- PBI-1.14 S19: README steps for the bootstrap script (PR #174)
- Recorded S19 merged (#174), the deferred review notes and the unverified items in NEXT_SESSION (PR #175)

## [2.3.0] — 2026-10-02

### Added
- Prepared the 2.2.0 changelog: renamed the Unreleased section and listed PRs #73-#75 (PR #76)
- Removed the two Routine trigger IDs from `memory/decisions.md`; they stay in git history (PR #77)
- Aligned the branch-prefix docs with practice: `feat/`, `fix/`, `docs/` (PR #78)
- Recorded Adam's decisions on PBI-1.4 (stays LATER), PBI-2.2 (not approved as written) and PBI-4.2 (closed as done) (PR #79)
- Added PBI-1.11 (backlog visualiser) and PBI-1.12 (delegation level option for the bootstrapper) as ideas (PR #80)
- Added PBI-1.13: the next tool refresh, as a dated LATER item (PR #81)
- Resolved NEXT_SESSION item 8 after Adam's decisions; only his branch-cleanup click remains (PR #82)
- Added CHANGELOG entries for PRs #76-#82 (PR #83)
- Removed NEXT_SESSION item 8: the head-branch setting is on and the merged branches are deleted (PR #84)
- Added "Model and effort" to CLAUDE.md: Sonnet at High by default, Opus agents for reviews and architecture design, Clead recommends switches it cannot make itself (PR #85)
- Made `..wrap` the end-of-session check instead of a memory flush, with the graduation rule folded in; recorded in decisions.md (PR #86)
- Removed NEXT_SESSION item 7 as obsolete (PR #87)
- Added "Working unattended" to CLAUDE.md and graduated NEXT_SESSION item 9 (PR #88)
- Applied the reviewers' wording notes from #85, #86 and #88 to CLAUDE.md and the decisions row (PR #89)
- Added CHANGELOG entries for PRs #83-#89 (PR #90)
- Staged the four wording notes from the #89 review as NEXT_SESSION item 6 (PR #91)
- Recorded that the Clead and Crog Routines were deleted (PR #92)
- Recorded two decisions in `memory/decisions.md`: the licence, and Crog agents staying inside Clead's session (PR #93)
- Added the 2026-10-01 session to `memory/context.md` (PR #94)
- Added CHANGELOG entries for PRs #90-#94 (PR #95)
- Named this repo's README after the repo (PR #96)
- Proposed PBI-1.14, the turn-key bootstrap script (spec) (PR #97)
- Recorded Adam's approval of PBI-1.14 (PR #98)
- Added PBI-1.15 and PBI-1.16 to the backlog (PR #99)
- Gated the acuteping bootstrap on a verified toolchain (PR #100)
- Tested the chain: build the bootstrapper, make a project from it, run each pack (PBI-1.15) (PR #101)
- Fixed the Python code block spacing that ruff 0.16.9 reformats (PR #102)
- Said that cleaning up `languages/` is required, not optional (PR #103)
- Recorded how test-first applies in this template repo (PR #104)
- Added PBI-1.17: test-first applies by default at every level (PR #105)
- Specified PBI-1.17 (PR #106)
- PBI-1.17 PR 1: added the require-test-change check and its tests (PR #107)
- PBI-1.17 PR 2: the template build runs the test-first check; the stub `ci.yml` moved to stubs (PR #108)
- PBI-1.17 PR 3: each pack's CI runs the test-first check; a chain test proves it (PR #110)
- Made PBI-1.11 (backlog visualiser) a pointer: it is its own project, not a template feature (PR #111)
- Pointed the template and bootstrapper paths at the `factoincognito` org (PR #112)
- Added CHANGELOG entries for PRs #95-#112 (PR #113)
- Marked PBI-1.15 done in the backlog (PR #114)
- Staged the repo-move handoff in NEXT_SESSION (PR #115)
- PBI-1.17 PR 4: the test-first rule in the docs (PR #116)
- Staged the PBI-1.14 build plan in NEXT_SESSION (PR #117)
- Consolidated the parallel sessions' pending work in NEXT_SESSION (PR #118)
- Added Adam's to-do list to NEXT_SESSION (PR #119)
- Recorded in NEXT_SESSION how a Clead cloud session reaches GitHub (PR #120)
- Added the "what waits for what" table and the product-office handoff to NEXT_SESSION (PR #121)
- Recorded the move to the `factoincognito` org and the rule never to recreate the old names under `sugose` in `memory/decisions.md` (PR #122)
- Added the 2026-10-01 evening and 2026-10-02 entry to `memory/context.md` (PR #123)
- Added CHANGELOG entries for PRs #113-#123 (PR #124)
- Recorded the decision to release v2.3.0 before PBI-1.14, with no further tag until its slice S15 merges (PR #125)

## [2.2.0] — 2026-10-01

### Added
- Marked PBI-1.10 [NOW] until the first bootstrapper publish is verified, and corrected its known-limitation wording (PR #62)
- Refreshed both packs' tool versions (Node 24, TypeScript 6, Jest 30, Biome 2 with `--error-on-warnings`, Playwright 1.63, actions v7), and added a template-only workflow that tests every pack on GitHub's runners (PBI-1.6) (PR #63)
- Wrote `languages/README.md`: what a pack contains, the rules it must meet, how to add one (PBI-1.5) (PR #64)
- Added the Python pack (Python 3.14, Ruff, mypy strict, pytest with an 80% gate) and `docs/DEV_INFRASTRUCTURE.md` (PBI-1.1) (PR #65)
- Added the React Native / Expo pack (Expo SDK 57, jest-expo, React Native Testing Library, 80% gate; no device builds in CI) (PBI-1.3) (PR #66)
- Recorded research on Routines (API credentials, GitHub triggers, hourly limits) and reworded PBI-2.2 (PBI-2.3) (PR #67)
- Marked PBI-1.1, 1.3, 1.5 and 1.6 done in the backlog (PR #68)
- Added CHANGELOG entries for PRs #62-#67 (PR #69)
- Recorded the 2026-09-30 session: three decisions, a context section, and NEXT_SESSION items 8 and 9 plus a proposal for item 6 (PR #70)
- Stated only the observed tag-push refusal in NEXT_SESSION (PR #71)
- Added CHANGELOG entries for PRs #68-#71 (PR #72)
- Added the "Public repo" rule to CLAUDE.md: private information never goes into this public repository (PR #73)
- Stated in CLAUDE.md that Clead starts Crog as a separate agent without asking Adam first, and that this relaxes no review, CI or intent-approval rule (PR #74)
- Licensed the files the bootstrapper ships under the PolyForm Noncommercial License 1.0.0: the text and a Required Notice go in `licenses/` (not a root `LICENSE`), the stub README has a step for each project to choose its own licence, and a test pins the licence text (PR #75)

## [2.1.0] — 2026-09-30

### Added
- Operational lessons from a live fomo-f session folded into docs/BACKLOG.md
  and memory/standards.md: mandatory `.gitattributes` line-ending policy in
  PBI-1.1 scaffolding, Chrome PR-fetch cache-busting note in PBI-2.2, a
  refined PBI-4.1 finding (file writes and git ops are separate
  capabilities), and a Review Standard addition on verifying claims
  directly rather than via proxy signals (PR #14)
- Clarified that the `?i=N` PR-URL cache-busting param is Clead's own
  fetch-time responsibility, not something Crog needs to add when
  reporting URLs (docs/BACKLOG.md wording fix) (PR #16)
- Added PBI-P.1 (document the change-control model Adam stated
  2026-07-23) and PBI-P.2 (fix stale changelog.yml wording) to the
  backlog under a new "Process & team documentation" section (PR #17)
- Fixed the stale "push to main" wording in the automated
  changelog-reminder comment in .github/workflows/changelog.yml (now
  reads "Crog: open a PR updating CHANGELOG.md"); closed PBI-P.2 (PR #18)
- Committed two working-tree-only edits carried over uncommitted from a
  2026-06-28 Cowork-Clead session — a GitHub-connector-availability
  check added to CLAUDE.md's session startup routine, and a matching
  session-notes entry in memory/context.md (PR #19)
- Added the "Clean session end state" checklist to CLAUDE.md — six
  criteria for verifying (not assuming) a session is genuinely closed
  out: no uncommitted changes, every PR resolved and independently
  verified, every follow-up persisted in the repo, direct (not
  pattern-matched) verification, CHANGELOG.md currency, and grounded
  "no open items" claims (PR #21)
- Added docs/NEXT_SESSION.md (staging area for plan-adaptation reasoning
  not yet mature enough to be a PBI, decision, or formal doc update) and
  wired it into CLAUDE.md's session-start routine plus a graduation-rule
  note under "Session end" (PR #22)
- Amended PBI-1.1 to require docs/NEXT_SESSION.md as mandatory day-one
  scaffolding for projects derived from this template, same tier as the
  `.gitattributes` requirement (PR #23)
- Added four raw, unprocessed items to docs/NEXT_SESSION.md's "What
  needs adapting" section, verbatim as Adam gave them, awaiting future
  triage (PR #24)
- Fixed a stale claim in CLAUDE.md's "Clean session end state" section
  (item 3), which incorrectly said this template didn't have a
  NEXT_SESSION.md yet — updated to reference docs/NEXT_SESSION.md now
  that PR #22 added it (PR #25)
- Documented the Crog prompt delimiter convention (CROG PROMPT HH:MM #N
  format, session-unique incrementing ID) in docs/ROUTINES.md (PR #27)
- Closed out the pr_dump-in-PR-comments question in memory/decisions.md —
  confirmed not part of v2's review flow, not reintroduced (PR #28)
- Added "The PIN workflow" section to CLAUDE.md and a new condition 7
  ("Pin list is empty") to the Clean session end state checklist (PR #29)
- Triaged docs/NEXT_SESSION.md's 2026-07-23 raw items — Copi, pr_dump,
  Crog-prompt-indexing, and PIN-workflow questions each given a
  disposition (PR #30)
- Clarified the merge approval/execution split in memory/roles.md — Adam's act of requesting or pasting an already-presented, approved merge prompt is itself the approval; the mechanical click may be delegated to Crog or Clead (PR #31)
- Added CHANGELOG entries for PRs #27-#30 (this entry's own PR) (PR #32)
- Removed the resolved 2026-07-23 triage entries from docs/NEXT_SESSION.md now that all four items had a disposition (PR #33)
- Added a memory/decisions.md entry confirming doc-only changes can be committed directly via Chrome driving GitHub's web editor, with no Crog involvement (PR #34)
- Marked docs/BACKLOG.md PBI-4.1 confirmed — the Chrome-web-editor direct edit/commit/PR/merge path proven end-to-end (PR #35)
- Added an explicit "Change execution model" section to CLAUDE.md distinguishing Clead-direct doc-only changes from Crog-implemented code changes (PR #36)
- Added a "verify live state before asserting routing/authority/process facts" discipline to Clead's role rules in memory/roles.md, ported from local Cowork auto-memory so it persists in the repo (PR #37)
- Added a scope note to docs/ROUTINES.md clarifying it describes the Crog PR flow only, cross-referencing CLAUDE.md's Change execution model section for doc-only changes (PR #38)
- Added CHANGELOG entries for PRs #31-#38 (PR #39)
- Promoted six mid-session pins to docs/NEXT_SESSION.md as untriaged items (PR #40)
- Added item 7 to docs/NEXT_SESSION.md: judgment-call routing between Clead-direct and Crog-delegated execution (PR #41)
- Added the Node/TypeScript language pack (`languages/node/`), ported from v1 and fixed so a fresh project's CI is green on day one; PBI-1.2 done (PR #42)
- Enforced the Node pack's documented strictness: `noImplicitReturns` and `noUncheckedIndexedAccess` in tsconfig, and a `tsc --noEmit` typecheck step in CI (PR #43)
- Added PBI-1.6 (refresh pinned tool versions), PBI-1.7 (web pack), PBI-1.8 (licence choice at project setup) and PBI-1.9 (README setup wording) to the backlog (PR #44)
- Added the web language pack (`languages/web/`) for static single-file web apps: Vite single-file build, Jest, and Playwright against the built file at phone and desktop width in light and dark (PR #45)
- Added an optional Cloudflare deploy workflow (`deploy.yml`, `wrangler.jsonc`) to the web pack; checked with `wrangler deploy --dry-run`, not yet with a real deploy (PR #46)

- Added CHANGELOG entries for PRs #39-#46 (PR #47)
- Recorded the 2026-09-30 decisions: "complete" means every claim is true, acuteping as pilot, Cloudflare, Clead in the Claude app and Crog in Claude Code, Adam never the relay, reviews and merges delegated, branch protection, no Copilot recommendation (PR #48)
- Ignored `.wrangler/` in the web pack's gitignore (PR #49)
- Defined the escalation message format for the 3-round review cap in the Review Standard (PR #50)
- Documented the change-control model in CLAUDE.md; PBI-P.1 done (PR #51)
- Made CROG_ONBOARDING match how PRs actually flow (PR #52)
- Described the review and Crog triggering as it works today in ROUTINES.md (PR #53)
- Rewrote the README setup to match how the template is used; PBI-1.9 done (PR #54)
- Corrected the v2.0.0 release notes, which described planned items as delivered (PR #55)
- Marked stale backlog items and context notes; PBI-2.1 and 4.3 superseded (PR #56)
- Added `.gitattributes` pinning LF line endings (PR #57)
- Specified the bootstrapper pipeline, PBI-1.10 (PR #58)
- Made ROUTINES.md self-contained so it can ship to bootstrapped projects (PR #59)
- Added the bootstrapper pipeline: manifest, stubs, build and publish scripts with tests, and a workflow that publishes a clean bootstrapper to sugose/ai-project-bootstrap on a `v*` tag (PR #60)

## [2.0.0] — 2026-06-27

### Added
- Initial project setup from ai-project-template-v2
- Repo-committed memory system (memory/ directory)
- CLAUDE.md dual-audience router (Clead index + Crog stub)
- docs/decisions/ ADR log — ADR 0001 adopted as founding document
- GitHub Actions workflows: CI, review dispatch, changelog trigger
