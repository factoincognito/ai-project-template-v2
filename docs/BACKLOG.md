# ai-project-template-v2 Product Backlog

**Status:** Living document
**Owner:** Adam with Clead

---

## How to read this backlog

| Marker | Meaning |
|---|---|
| [NOW] | Active — being worked on |
| [NEXT] | Queued — ready to start after current work |
| [LATER] | Confirmed future work, not yet scheduled |
| [BLOCKED] | Waiting on dependency or decision |
| [DONE] | Completed and merged, or no longer needed or tracked elsewhere; the notes say which |

The format of this file is set by Process P-9 § 2.

The entries marked `DONE` are in [`docs/BACKLOG-DONE.md`](BACKLOG-DONE.md) (`RULES.md` L § 2 (1)).

---

## Phase 1 — Language packs and bootstrap wizard

**Goal:** Make v2 a fully usable template — clone it, run the wizard,
get a working project in any supported language.

- **[LATER] PBI-1.13** (Adam, 2026-10-01: leave as a dated LATER) — Next
  tool refresh of the language packs, not before 2026-10-28, when Node 26
  is expected to become LTS (date not verified; check before starting).
  Also: TypeScript 7 once ts-jest supports it, and the Expo SDK's Jest
  version for the react-native pack. Follows the PBI-1.6 method: update,
  then run every pack's CI on GitHub's runners.

- **[LATER] PBI-1.12** (unvalidated, needs discussion; pinned by Adam, 2026-10-01) — Delegation level as
  a bootstrapper option: when a project is bootstrapped, the product
  owner chooses how much control or delegation the processes give them.
  Adam's own setting today: merges, code-change reviews and more are
  delegated to Clead and Crog, while Adam still gives intent approval for
  architecture. A product owner who is a very skilled programmer might
  want to be involved in many more decisions. Open questions, not yet
  decided: whether the options can go further in the delegating
  direction than today's setting, and which rules in CLAUDE.md the option
  would change (review gates, merge delegation, intent approval).

- **[LATER] PBI-1.16** (Adam, 2026-10-01; he reports `main` on
  `factoincognito/ai-project-bootstrap` is not protected) — Protect the
  bootstrapper repo's default branch. **What.** Part 1 (done 2026-10-02):
  Adam set `main` in that repo's settings to block force-pushes and
  deletion, with no pull-request or status-check requirement; Clead read
  the rule back through the API, and the v2.3.0 publish push went through
  it. Part 2, research first (written when the repo was user-owned; it is
  now in the `factoincognito` organisation, so the organisation-only
  options below may apply; not re-checked): whether a ruleset or a
  bypass allowance can limit writes to the publish token on a user-owned
  repo. The docs say push `restrictions` are organisation-only; whether
  `bypass_pull_request_allowances` or a ruleset works on a user-owned repo
  is not verified. If neither works, PBI-1.15 carries the verification.
  Optional later layer: a post-publish check inside the bootstrapper repo,
  which would have to be guarded
  (`if: github.repository == 'factoincognito/ai-project-bootstrap'`) so projects do
  not inherit a failing or pointless job.

- **[LATER] PBI-1.19** (Clead, 2026-10-23, on Adam's request; the WHAT is Adam's, the HOW is Clead's; not yet specced, reviewed or intent-approved) — Make the setup command short enough to type by hand.

  **Why.**
  Adam, 2026-10-23: typing in the step 1 command line "is a recipe for failure". A user at home on the command line pastes it; one who is not may type it. The line is 175 characters with a quoted header and a redirect, and one wrong character (a space for the hyphen in `bootstrap-project.sh`, a dropped quote) makes it fail with an error that user cannot read. The goal is to remove that risk, not to save keystrokes.

  **Proposed HOW (to be specced): a gh extension.**
  - A public repo `factoincognito/gh-bootstrap-project` holding an executable `gh-bootstrap-project` (the setup script). The gh manual (`gh extension`) requires the repo name to start with `gh-` and to contain an executable of the same name.
  - README step 0 gains one line after the login: `gh extension install factoincognito/gh-bootstrap-project`. Step 1 becomes `gh bootstrap-project`.
  - gh forwards all arguments to the extension (gh manual), so `--resume` and the options work as today. gh checks for a new version every 24 hours and shows an upgrade notice (gh manual); `gh extension upgrade bootstrap-project` updates it.
  - Rejected: a `gh alias set` line in step 0 (the alias line is as long as today's command, and has no update path); `curl … | bash` from a short URL (still a URL to type, and it skips the gh login check that the `gh api` download gives for free).

  **To settle in the spec.**
  1. Publishing: the release pipeline (`bootstrap/publish.sh`, `.github/workflows/bootstrapper.yml`) also publishes the script to the extension repo at the same version, or the extension is a thin launcher that downloads the script from the bootstrapper repo (one copy, but two downloads). Decide which.
  2. Versions: the script checks the bootstrapper's version stamp at step 4, and `--resume` refuses a repo stamped by an older version. An outdated installed extension must stop with a message naming `gh extension upgrade bootstrap-project`, not a refusal the user cannot act on. How `install` and `upgrade` fetch a script extension (a clone of the default branch, or a release) is UNVERIFIED.
  3. Windows: whether gh runs a bash script extension from Git Bash, and from cmd or PowerShell, is UNVERIFIED; it needs a real run on each OS, macOS `/bin/bash` 3.2 included. If it works only from Git Bash, the README still says so.
  4. Messages: the commands the script prints to restart or continue, its usage text and the stub README's setup section give the download line and `bash bootstrap-project.sh`. Each must give the command that works for the user.
  5. Whether the README keeps today's line as a fallback, or gives one way only.
  6. Trust: gh states that extensions are not verified by GitHub. The trust is the same as for today's downloaded script; the README says so plainly.

  **Done when.**
  - On Windows (Git Bash), macOS and Linux, a project is set up with README step 0 plus `gh bootstrap-project`, typed by hand: an end-to-end run on each OS.
  - Every restart or continue command the script prints works as printed when the script runs as the extension (a test).
  - An outdated installed extension stops with a message naming `gh extension upgrade bootstrap-project` (a test).

  **Rules that apply.**
  Script, workflow and release-pipeline changes are code and config: test-first, reviewed by the role that did not write it. The spec needs Adam's intent approval, because it adds a public repo and changes the command every user types.

- **[LATER] PBI-1.20** (Clead, 2026-10-26, from Adam's questions after end-to-end run 1; the WHAT is Adam's, the HOW is Clead's; not yet designed, specced or reviewed) — The user journey from an itch to a project being built.

  **Adam's WHAT (2026-10-26).**
  - "All the user knows is that I want to do something. That something may be more or less crisp, or just an itch. The user has been told there is an AI package you can use to help you do all this, you just need to describe WHAT and it fixes the rest."
  - "From the user's perspective there must be a clear entry point and a solid process to get there, initially by use of the bootstrapper." v2.4.0 is solid but covers only part of the journey.
  - The user bootstraps the idea, not the project. The product office is Adam's own; it does not exist in the user's world. (This is about Adam's own product office; an umbrella bootstrapped for someone else is PBI-1.55, Adam, 2026-11-07, `memory/decisions.md`.)
  - **The test for every HOW decision:** it fits the journey of the intended user, who never needs to be aware of technical setup details. Wherever the user needs technical knowledge or help, that is a defect (the rule of the end-to-end runs).
  - The bootstrapper's tagline (Adam, 2026-10-26): "Have an itch? Solve it with a project!"
  - Adam's stance on the trial (2026-10-26): not sure a proposal covers the gaps, so it is tried and tested, and what the test shows decides what stays.

  **The journey and what covers it today (Clead, read from `main` 2026-10-26).**
  1. Finding the entry point: not covered; the README starts with installing tools.
  2. Installing the tools: README step 0 (with the run-1 findings).
  3. Creating the project: the script, v2.4.0; solid in run 1.
  4. Turning the itch into a clear WHAT: not covered.
  5. Design, and the HOW choices (the pack and others): not covered; the script asks the user for the pack up front.
  6. Starting work with Clead: partly (run-1 finding 10).
  7. The build loop (specs, PRs, reviews): the template's workflow.

  **Clead's candidate HOW (not decided): bootstrap the idea.** The script asks only WHAT questions (name, the idea in a sentence or two, licence, owner) and creates the project with no pack; the first Clead session in the project shapes the idea into `memory/project.md` and a high-level design in `docs/SPEC.md`, asking one question at a time; when the design settles, Clead picks the pack, explains why in plain words, and adds it through a PR. Known HOW problem, unchecked: protection requires a green `build`, which comes with the pack today, so a project without a pack needs a basic check until then. An earlier candidate (a planning chat outside the project, a planning guide and a `--design-note` file) was dropped the same day: it needs the user to plan before the entry point.

  **Next.** A design draft of the whole journey (CLAUDE.md, "Model and effort": written on Opus, reviewed by Crog), checked stage by stage against the test above; then Adam's intent approval; then the spec. Not part of the run-1 fix batch.

  **Done when.**
  - Someone with only an itch, who has never used a terminal, goes from the entry point to a project with a first spec and its pack, following only what the journey gives them; every point where they needed technical knowledge or help is recorded as a finding and fixed.

  **Rules that apply.**
  Script, workflow and release changes are code and config: test-first, reviewed by the role that did not write it. README and first-session changes are process: reviewed by Crog. The design needs Adam's intent approval, because it changes what every user does.

- **[LATER] PBI-1.21** (Clead, 2026-10-26, agreed with Adam in chat; the WHAT is Adam's, the HOW is Clead's; not yet specced or reviewed) — The release tag is created by merging the release prep PR, not by hand.

  **Why.** Today Adam creates every `v*` tag from the Releases page, because the access proxy refuses tag and release writes from a Clead session (checked again 2026-10-26: `POST git/refs` and `POST releases` both return 403 from the proxy, nothing created). Adam does not want a release to depend on him being at his computer or on its browser (2026-10-26).

  **Candidate HOW (not decided).** A workflow on `main` creates the `v*` tag at the merge commit when a merged PR from a `release/*` branch adds a new version heading to `CHANGELOG.md`, using the existing publish token (a tag pushed with the default `GITHUB_TOKEN` does not start the tag run). The tag run then tests and publishes as today. The trigger stays narrow, so a stray CHANGELOG edit can never release; the token's added scope is checked in the design.

  **Scope (Adam, 2026-10-26).** Built for every bootstrapped project, not only for the template: the workflow and a short release section in the shipped docs go into `bootstrap/manifest.txt`, so a new project releases the same way from day one. The template's own extra steps (publishing to `ai-project-bootstrap`, stamping the script) stay template-only. Existing projects get it only through NEXT_SESSION item 1 (applying v2 workflows to other projects), which is still open. The product office does not hold the procedure; at most it asks each project whether a release waits for Adam's go (NEXT_SESSION item 15).

  **Conditions (Adam, 2026-10-26).**
  - Adam's go stays the gate: a release prep PR merges only with his explicit yes in chat, recorded on the PR. It replaces his click on Publish.
  - Built after NEXT_SESSION item 18 (rolling back by re-tagging) has been tried once, because releasing on merge makes a known way back more important.

  **Done when.** Merging a release prep PR, with Adam's recorded yes, creates the tag at its merge commit, the tag run is green including `publish`, and a PR without that branch name or heading creates no tag (tested in the workflow tests). A freshly bootstrapped project has the same workflow and doc, and a release prep PR there creates its tag (checked in an end-to-end run).

  **Rules that apply.** A release-process change: the workflow is code (test-first, reviewed by Crog), the process change needs Adam's intent approval, and CLAUDE.md, `docs/DEV_INFRASTRUCTURE.md` and the release decision rows are updated with it.

- **[LATER] PBI-1.78** (Claude, 2026-11-30, from the reviews of #544, #545 and #548; not yet specced, reviewed or intent-approved; no decision of Adam's needed) — Three loose ends the reviews of the PBI-1.37, PBI-1.61/1.76 and PBI-1.54 PRs left, none a correctness gap against those specs, the first a small bug.

  1. **A patch with leading zeros is accepted** (#545): `dotnet_sdk_accepted` in `bootstrap/stubs/bootstrap-project.sh` returns 0 for a patch of ten characters or more without comparing it, so `10.0.0000000099` is accepted though the patch is 99, below `DOTNET_SDK_MIN_PATCH`. `dotnet --list-sdks` does not print such a version; it is a defect of the function only. Strip leading zeros before the length test, with the test first (`test_bootstrap_project`'s dotnet rows).
  2. **`sha256_ok ... || die` in `cmd_install` of `bootstrap/coverage.sh` is not pinned by a test** (#548): with the `die` removed every install test stays green. A refused download must stop `install` before the gems are installed.
  3. **`hasher()` of `bootstrap/bash32.sh`: its `shasum` branch is untested** (#544): the tests put fake hashers first on `PATH`, so `sha256sum` is always the one in use; a test needs a `PATH` without the real `sha256sum`. Also from #544: `test_workflow_shard_counts_keep_every_legs_slowest_shard_short` takes a leg's shard count from its first matrix line, and the test that checks the `of:` values names the three legs; a new leg with inconsistent values would pass.

  **Done when.** Each of the three is fixed, test first (`RULES.md` § 30), or closed with a reason.

- **[LATER] PBI-1.77** (Adam, 2026-11-23 23:41, in chat, "lets ignore it for now. make a later pbi for it", after Clead's recommendation of 23:38; not yet specced, reviewed or intent-approved; Adam's decision needed on what the script offers) — A private project on a plan that cannot protect it: offer the ways on as one choice at the terminal, in the run that meets GitHub's refusal.

  **Facts (read in `bootstrap/stubs/bootstrap-project.sh` at `c0880fc`, 2026-11-23; the script was not run for this entry).**
  - `protect_main` stops on GitHub's 403 for a private project on a plan without protection. Its guide (`guide_protect`) names three ways on: upgrade the plan, make the project public, or carry on without protection with `--allow-unprotected`.
  - At a terminal, `offer_public` then asks only "Make the project public now?", the one way that cannot be undone. On "no" the run ends with the plain `--again` command, which meets the same refusal again; the `--allow-unprotected` command appears only in the guide printed above it.
  - The script cannot read the plan before it creates the project (the design in `docs/BACKLOG-DONE.md`, "Private repo, no protection possible"), so on a free plan it warns before creating the project and stops right after.
  - A person who ran the setup on a private project in a free-plan organisation hit it on 2026-11-23, said no to going public, and had to find the other command in the guide.

  **Proposal (Clead's; Adam has not decided it).** Replace the yes/no with a choice of the three ways at a terminal, acted on in the same run: (a) carry on unprotected, which writes the decision into the project's `memory/decisions.md` as `--allow-unprotected` does today; (b) make the project public, still behind its own typed `yes` that `--yes` does not cover; (c) stop to upgrade the plan. The closing command matches the choice. `--non-interactive` keeps today's behaviour.

  **Done when.** Adam has decided what the script offers; a specification is approved; the change is made test-first (`RULES.md` § 30, L § 5) with a test for each choice.


- **[LATER] PBI-1.24** (Adam, 2026-10-29, from a product office session on PO-62; the WHAT is Adam's, the HOW is Clead's; not yet specced, reviewed or intent-approved) — A setup option for whether a project includes Claude support.

  **Why (Adam, 2026-10-29).** The person setting up a project chooses whether the AI files are included in the GitHub project. A project without Claude support is the conventional development project that "Working without Claude" in the README describes (PO-62, PR #277).

  **Approach (Adam chose Clead's recommendation, 2026-10-29).** Files that a project needs either way are written in role-neutral wording, so one version works with and without Claude. The option then only leaves out the files that exist only for Claude. There are not two versions of each file.

  **Facts (Clead, checked 2026-10-29 at main e9fa8cd).**
  - Files that exist only for Claude, so the option can leave them out: `CLAUDE.md`, `memory/roles.md`, `memory/context.md`, `docs/CROG_ONBOARDING.md`, `docs/ROUTINES.md`, `docs/NEXT_SESSION.md`. (`.github/workflows/review.yml` and `.github/workflows/changelog.yml` were in this list when checked; they no longer ship, #555, and the template repository no longer has them, #557.)
  - Files a project needs either way that name Claude, Clead or Crog, so they need role-neutral wording: `README.md`, `.github/PULL_REQUEST_TEMPLATE.md`, `memory/standards.md`, `docs/SPEC.md`, `docs/BACKLOG.md`, `docs/DEV_INFRASTRUCTURE.md`, `docs/decisions/0001-rebuild-workflow.md`, `CHANGELOG.md`, `licenses/NOTICE`, `languages/README.md`, every pack's `code-standards.md`, and the script's closing messages (`say_left_for_clead` and the "What to do next" text).
  - The script already removes files at setup: `tidy_up` drops the README's setup section and every pack but the chosen one. Leaving out more files uses the same step.
  - What it touches beyond that: the fill table, the answer file that `--again` and `--resume` read, `bootstrap/e2e-check.sh`, the tests in `bootstrap/test-bootstrap-project.sh`, and the end-to-end run plan, which gets a second variant.

  **Open (Clead, for the spec).** The option's name and default, and how the interactive question words it. What "Working without Claude" says in a project set up without Claude support. Whether a project set up without Claude support can add it later, and how.

  **Order (Clead's proposal, not decided).** After the end-to-end runs (`docs/NEXT_SESSION.md`, Adam's to-do 2) have passed, because the option changes the bootstrap script that the runs test.

  **Rules that apply.** The spec needs Adam's intent approval. Script, test and workflow changes are code: test-first, reviewed by Crog on Opus. Wording changes to process documents are reviewed by Crog.

  **Done when.** Written when specced.

- **[LATER] PBI-1.27** (Adam, 2026-10-29, from a product office session; the WHAT is Adam's, the HOW is Clead's; not yet specced or reviewed) — Re-enable macOS as a supported platform, after PBI-1.26.

  **Scope (Clead's recommendation, chosen by Adam).**
  1. Open the way in again: remove PBI-1.26's stop.
  2. Put the macOS leg back in the Bootstrapper matrix and `check-shards.sh`, and fix what it finds that the faked-`uname` tests and the bash 3.2 leg could not. PBI-1.26's removal PR is #340 (`9f9167d`): its diff is the list of what goes back (the matrix entries, the macOS step, the two removed workflow tests, the leg lists in `bootstrap/test.sh`).
  3. Put the macOS steps back in the README, the stub README and the docs, starting from what PBI-1.26's removal PR (#340, `9f9167d`) took out.
  4. A human-run end-to-end run on a Mac with macOS 13.5 or later (Node.js 24's minimum).

  **Together with PBI-1.28 (Adam, 2026-10-29).** macOS returns with PBI-1.28's minimum-version checks in place, so the setup on any Mac goes ahead with what that computer can run and says what it cannot (for example: Node.js 24, and so the node, web and react-native packs, needs macOS 13.5 or later). PBI-1.28 is done first, or in the same step.

  **Rules that apply.** As for PBI-1.26; adding the leg back changes what `bootstrapper-test` covers, so the spec needs Adam's intent approval.

- **[LATER] PBI-1.28** (Adam, 2026-10-29, from a product office session; the WHAT is Adam's, the HOW is Clead's; not yet specced or reviewed) — Before it changes anything, the setup checks that this computer meets the minimum versions of everything the setup itself needs to finish.

  **Why (Adam, 2026-10-29).** The check is not about a minimum operating system version as such: it is whether the platform the setup runs on has what the setup needs to complete successfully.

  **Where things stand (Clead, checked on main 2026-10-29).** `bootstrap-project.sh` checks bash for version 3.2 or later. It checks gh by the options it uses (`repo create --template`, `pr checks --json`, `pr merge --match-head-commit`), not by version. It checks only that git and npm are installed (and, in WSL, that npm is not the Windows one), with no version. It runs `npm install --package-lock-only` on the user's computer for the node, web and react-native packs, while the packs' CI uses Node.js 24; what an older Node.js does at that step is not checked. Node.js 24 needs macOS 13.5 or later (Node's v24.x `BUILDING.md`).

  **Scope (for the spec).** For each tool the setup runs on the user's computer: its minimum version, how the script reads it, and a guide when it is too old, as gh has today. Where a minimum depends on the operating system (as Node.js 24 does on macOS), the guide says so.

  **Rules that apply.** Script and test changes are code: test-first (red run in the PR), reviewed by Crog on Opus.

- **[LATER] PBI-1.31** (Adam, 2026-10-29, during the PBI-1.29 spec session; not specced) — The Claude parts of a bootstrapped project become an add-on.

  **Why (Adam, 2026-10-29).** A bootstrapped project's instructions are built around Claude. Without Claude, the project is still a well set-up project with GitHub's checks and balances (the project README's "Working without Claude"). For a WHAT person like Adam that is never enough; for someone with a lot of HOW knowledge it may well be, and bring value. "The more I think about it, the more I see the Claude parts of a bootstrapped project as an add-on."

  **For now (Adam, 2026-10-29).** The setup script keeps its Claude parts built in as they are. Done iteratively, when there is value in it; nothing is built until Adam takes it up.

- **[LATER] PBI-1.33** (Adam, 2026-10-29, from a product office session; the WHAT is Adam's, the HOW is Clead's; not yet specced or reviewed) — A regular check for new versions of the language packs' components (tools, libraries, GitHub Actions, the SDKs and runtimes they pin), so that updates are brought into the template.

  **Why (Adam, 2026-10-29).** The packs pin exact versions; nothing tells us when they fall behind. PBI-1.6 refreshed the node pack's versions once, by hand.

  **The WHAT (Adam, 2026-10-29).** The template's components are updated regularly when updates are available. The mechanism and the timing are Clead's to decide (HOW).

  **Urgent updates (Adam asked, 2026-10-29; Clead's answer).** Yes, they need their own path: an update that fixes a security vulnerability (a GitHub security advisory or a CVE against a pinned version) goes in at once, with its own release, not with the monthly batch. A bug fix that is not about security but breaks something the packs use is treated the same way when it affects the template or new projects; otherwise it waits for the batch.

  **Clead's thoughts (2026-10-29; the spec settles them):**
  - Cadence: check weekly, bring updates in as one PR per pack about once a month, and a security fix at once. Each update runs the full CI and needs a release before projects get it, and the packs pin exact versions on purpose.
  - Tool: GitHub's Dependabot can find new versions and open the PRs without Claude and without using Adam's usage (npm, pip, NuGet and GitHub Actions). Whether it handles the packs' layout (`languages/<pack>/`) is not checked. A Claude scheduled task adds judgement where it is needed: major versions, release notes, breaking changes, and the runtimes and SDKs Dependabot does not cover. Possibly both: Dependabot finds, a session judges and bundles.
  - Not in scope unless Adam says so: bringing the updates into projects already bootstrapped.

  **Rules that apply.** Workflow and config changes are code: test first, reviewed by the role that did not write it.

- **[LATER] PBI-1.34** (Adam, 2026-10-30, from a product office session; the WHAT is Adam's, the HOW is Clead's; not yet specced or reviewed) — The newcomer pre-check (PBI-1.30) runs several times, nightly, whenever what a newcomer reads has changed.

  **Why (Adam, 2026-10-30).** The persona is not consistent: a run can read past something that the next run stops at (seen on 2026-10-30: the second run stopped at five lines the first read past). Several runs per change lower the risk of a skipped stop.

  **The WHAT (Adam, 2026-10-30).** A scheduled task is started every night. Its control step first checks whether anything has changed that a persona test would touch; only then does it run the persona test several times (Adam's 5 or 10 are examples, not decided).

  **Clead's thoughts (2026-10-30; the spec settles them):**
  - The control step compares against the last commit the persona checked, recorded with its results, not against the previous night, so a missed night loses nothing. What it compares: the files that make the two texts (the template README's setup part, `bootstrap/bootstrapper-README.md`, the setup script). Nothing changed: the task ends at once, at little cost.
  - Changed: the two texts are made once, then N persona runs on Haiku at low effort, in parallel; N starts at 5 and is raised if the last runs still add new stops, lowered if they never do.
  - The persona agents read the prompt from a file, so the session that runs the task does not paste it N times; the instruction's "use no tools" allows that one read, and the quote check stays (a procedure change to `docs/NEWCOMER_PRECHECK.md`, reviewed by Crog).
  - The stops of all runs are merged into one list, with how many runs hit each one (a signal of how likely a person is to stop there); each quote is checked against the texts; the findings, with Clead's verdicts, go into `docs/NEXT_SESSION.md` through a PR.
  - The same N runs become the pre-check before each release tag.
  - Limits: more runs lower random misses, not a blind spot that every run of the same model shares; the human run stays.
  - Not checked: how much of Adam's plan usage a scheduled task's session draws; measured on the first runs and reported.

  **Rules that apply.** The procedure is a process document: reviewed by Crog. Any script, workflow or test is code: test first, reviewed by the role that did not write it. The scheduled task's prompt follows the product office's rules for scheduled tasks (it runs without asking for approval; its setting is reported).

- **[LATER] PBI-1.35** (Adam, 2026-10-30, from a product office session: "as per your recommendation"; the WHAT is Adam's, the HOW is Clead's; not yet specced or reviewed) — Keep the clean-session checklist, drop the `..wrap` ritual and the PIN workflow.

  **Why (2026-10-30).** Adam has not used `..wrap` in a long time. Decisions are now written to the repo through a PR when they are made, the stop hook flags uncommitted and unpushed work after each turn, and the weekly loose-ends sweep catches what is left across the repos; `..wrap` rarely finds anything those missed. Pins live only in a chat and are not used.

  **The WHAT (Adam, 2026-10-30, Clead's recommendation).** The seven conditions of "Clean session end state" stay. A session checks them itself whenever it reports work as done, or when Adam says he is stopping, in any words; no stop word is needed. `..wrap` and the PIN workflow come out of `CLAUDE.md`, in the template and so in every new project.

  **For the spec.** Where `CLAUDE.md` names `..wrap` or pins (the "Session end" section, the graduation rule, the PIN workflow, condition 7) and any other file that does (search the repo, `bootstrap/stubs/` included); whether projects already bootstrapped get the change (not in scope unless Adam says so); the product office's own `CLAUDE.md` and memory notes that mention `..wrap`, through the product office.

  **Rules that apply.** A process change to `CLAUDE.md`: reviewed by Crog. Any check or test that pins the text is code: test first.

- **[LATER] PBI-1.40** (Clead, 2026-11-06, from the non-blocking notes of the Clead reviews of #363, #364, #366 and #367 and the author's runs; the HOW is Clead's; not yet built) — Follow-ups to PBI-1.38.

  **Scope.**
  1. **The stub-path check** in `bootstrap/test.sh` only matches paths ending in `/`, `.md` or `EDITION`; a pointer to a `.sh` or `.yml` file in the stubs is not checked to exist (#363 N4).
  2. **"No rule text" in the `CLAUDE.md` stub** is checked as at most 15 non-empty lines, which catches growth but not one rule sentence in the existing lines (#363 N5).
  3. **The `CLAUDE.md`-section pointer pattern** still passes three forms no shipped file uses (`` `CLAUDE.md` § … ``, "`CLAUDE.md`, under …", "`CLAUDE.md` (…)"); the citation test checks paragraphs, not subsections; Part 1's per-paragraph check passes when any subsection of a paragraph is cited; its empty-parse message can mislead (#366 notes).
  4. **`e2e-check.sh`**: `--help` still says the checker only reads, though the new `rules-edition` check runs the copy's own script; the exit-2 path (the script cannot run) has no test (#367 N1, N3).
  5. **Possibly flaky:** `test_ctrl_c_during_the_discard_puts_the_terminal_mode_back` and `test_keys_typed_before_a_question_are_discarded_at_a_real_terminal` failed once in shard 4 on a 2-core machine shared with other suites, and passed three times out of three alone. Watch CI; give them a timing margin if they fail there.

  **Rules that apply.** Test and script changes: test first, reviewed on Opus by the role that did not write them; one PR per point.

  **Progress, 2026-11-30.** Points 1 and 4 are done in [#546](https://github.com/factoincognito/ai-project-template-v2/pull/546), test first: the stub-path check also takes a pointer to a `.sh`, `.yml`, `.yaml` file (`(/|\.md|\.sh|\.ya?ml|EDITION)`), and a pointer to a file that is not there fails it; the `--help` of `bootstrap/e2e-check.sh` says that the `rules-edition` check runs the copy's own `check-rules-edition.sh`, and a script that cannot run is exit 2 with its exit code in the reason (a test for each). Open: point 2 (what the `CLAUDE.md` stub's test should hold to catch one rule sentence in the existing lines is a choice of what to pin, which the entry does not make) and point 3 (the same: which of the three pointer forms to refuse, and what the citation test checks, are not specified). Point 5: no job failed on the final head of any of #539 to #550 (checked from the check-run conclusions when each merged), so there is nothing to give a margin yet; a failure on an earlier head would not show there. #546's reviewer noted that the help test pins only the file name `check-rules-edition.sh`, so a wrong "only reads" sentence reworded would pass it.

---

## Phase 2 — Validate unproven pieces

**Goal:** Prove the two load-bearing assumptions before claiming full
autonomy. Use a real project as the pilot: acuteping (decided
2026-09-30; previously python-blackjack-v2, see Phase 3).

- **[LATER] PBI-1.55** (Adam, 2026-11-07, in a product office session; the WHAT is Adam's, the HOW is Clead's; not yet specced, reviewed or intent-approved) — Bootstrap options beyond a single project: an umbrella, an umbrella with its first project, and a project into an existing umbrella.

  **Adam's WHAT (2026-11-07).** What the bootstrapper can set up:
  - A. A project, with Claude support (A1) or without it (A2). Already PBI-1.24 (the setup option) and PBI-1.31 (the Claude parts as an add-on); not repeated here.
  - B. An umbrella bootstrap, only with Claude support.
  - C. B and A1 together.
  - D. A1 into an umbrella that already exists.

  **Paths for existing repositories (Adam's questions, 2026-11-08 00:10; the list is Clead's proposal, recorded at Adam's "apyr", 00:12).** None is covered by the bootstrapper today: the setup script refuses a repository it did not create, and the migration branch of PBI-1.4 was superseded on 2026-10-01 without becoming an item of its own.
  - E1. An existing repository becomes a standalone project with Claude support.
  - E2. An existing repository into a project with Claude support under an existing umbrella. Done by hand so far: fomo-f and acuteping's interim repository, both repositories without the template's files, were brought in line and signed off to the product office's Rules by a session in each, at the 2026-11-05 cutover.
  - E3. An existing repository into a project with Claude support under a new umbrella: C with an existing repository in place of a new one.
  - E4. An A1 project made by the bootstrapper joins an umbrella later, new or existing; its own copy of the Rules gives way to the umbrella's. Done by hand so far: vizi, made by the bootstrapper on 2026-11-04 and signed off to the product office's Rules on 2026-11-05.
  - E5. A pre-project inside an umbrella: a folder in the umbrella's repository, with its own status and rules, that later moves into a repository of its own.
  - Left out: an existing repository into a project without Claude support. It would add only branch protection, CI and the test-change check, which the owner it suits can set up without the bootstrapper (Adam and Clead, 2026-11-08).
  - Already open elsewhere: an A2 project adding Claude support later (PBI-1.24, "Open").

  **What an umbrella is (Clead's reading, to be confirmed when specced).** A repository above several projects, like the product office is for Adam's own: the single entry point for work with Claude, the home of the rules and processes the projects sign off to, the list of projects, the ideas, and the view of each project's status read from its `STATUS.md`. In D, the new project is listed in the umbrella and signs off to its rules instead of carrying its own copy of them.

  **Adam's question, Clead's answer (2026-11-07, not confirmed by Adam).** Adam asked whether an umbrella without Claude support would make sense. Clead: no. Its rules bind sessions, and its sign-offs, audits, status view and list of what waits for the owner are carried out by sessions; without them it is a folder of documents that nobody keeps to. For the same reason Clead does not propose an A2 project under an umbrella.

  **Settled (Adam, 2026-11-07 23:27 and 23:28, `memory/decisions.md`).** The concept is not private, even though Adam's own product office is: an umbrella bootstrapped for someone else is developed and shipped by this template. PBI-1.20's "The product office is Adam's own; it does not exist in the user's world" is about his own office and does not rule it out.

  **Order (Clead's proposal, not decided).** After PBI-1.24, since C and D build on A1 and that option, and after the end-to-end runs, because both change the setup script the runs test.

  **Rules that apply.** The spec needs Adam's intent approval. Script, test and workflow changes are code: test first, reviewed by the role that did not write them. Wording changes to process documents are reviewed by Crog.

  **Done when.** Written when specced.

- **[LATER] PBI-1.59** (Adam, 2026-11-08 00:14; the WHAT is Adam's, the HOW is Clead's; not yet specced; when it is built is not decided) — The bootstrapper's README says which kinds of setup it supports, which are not supported but planned, and, where relevant, which are not supported and not planned.

  **Why (Adam, 2026-11-08).** A reader should see from the README what the bootstrapper can set up today and what not, before starting.

  **Facts (Clead, checked 2026-11-08 at `main`).** The README is `bootstrap/bootstrapper-README.md`, built into the bootstrapper's `.github/README.md` (`bootstrap/build.sh`). The setup script supports one kind of setup: a new project with Claude support, with the node, web, python or react-native pack (`--pack`), and continuing a stopped setup (`--resume`, `--again`). The C# pack is laid out by `layout-pack` but not offered by the setup (PBI-1.23 part 2). Planned: PBI-1.24 (without Claude support), PBI-1.55 (umbrellas and existing repositories), PBI-1.23 part 2. Not planned: the paths PBI-1.55 leaves out.

  **Open (Clead, for the spec).** Where the list sits in the README, and how a planned item's line stays true when its PBI changes status (a test against the backlog, or a step in each PBI's "Done when").

  **Rules that apply.** The README is shipped and its prose is checked by `bootstrap/test.sh`; a README change and its tests: test first, reviewed by Crog. The spec is approved by Adam in chat (§ 29 (2)).

  **Done when.** Written when specced.
- **[LATER] PBI-2.2** (Adam, 2026-10-01: not approved as written; both
  design points below stay unresolved, so nothing is built) — Start Clead's review automatically when a PR
  opens, instead of Clead having to notice it. Reworded 2026-09-30:
  the original premise (confirm the GitHub connector can write) is
  superseded; see PBI-2.3's findings. Possible mechanism, not built or
  tested: a Clead review Routine with **GitHub triggers** on
  `pull_request` (one trigger per action, or all actions with filters:
  base branch `main`, not draft), whose saved prompt is the Review
  Standard and which posts its verdict on the PR. Open design points
  for Adam's intent approval before building:
  - **Independence would be by prompt only.** A Routine clones the
    whole repo on every run, `memory/` included, so "reads only the
    diff, `docs/SPEC.md` and `memory/standards.md`" would be an
    instruction, not a structural limit as `memory/standards.md` §7
    requires.
  - **Identity.** A Routine acts on GitHub as its owner, so verdicts
    would be posted under Adam's account, as all PR activity already is.
  Setup it needs from Adam: install the Claude GitHub App on the repo
  and create the Routine (web, Desktop app or CLI `/schedule`; GitHub
  triggers from the CLI need Claude Code v2.1.225 or later). Fallback
  channel note, still valid: when Clead reads PR pages through Chrome,
  it appends an incrementing cache-busting parameter (`?i=1`,
  `?i=2`...) to each fetch, because GitHub can serve a stale cached
  view. Git and the API do not need this.

---

## Phase 3 — python-blackjack-v2 migration

**Goal:** Migrate python-blackjack from v1 to v2.

**Status:** undated. No longer the template's pilot; acuteping took
that role on 2026-09-30.

- **[LATER] PBI-3.1** — Bootstrap python-blackjack-v2 from v2 template

- **[LATER] PBI-3.2** — Populate python-blackjack-v2 with specs,
  processes, and docs — written fresh, informed by v1, adapted to v2
  philosophy. Adam reviews v1 backlog (done and not-done) and makes
  WHAT call on each item. Completed v1 work may be revisited.

- **[LATER] PBI-3.3** — Port test suite from python-blackjack v1 with
  v2 spec as target. Each test evaluated: does this behaviour belong in
  v2 spec? Does it express it in v2 terms? Rewrite or discard if not.
  All red is the correct end state.

- **[LATER] PBI-3.4** — Port src from python-blackjack v1 with v2 spec
  as target. Adapt, do not copy. Make tests green.

---

## Phase 4 — Autonomous PR loop and Copi reactivation

**Goal:** Eliminate Adam's remaining manual touchpoints for doc-only
changes and session-end writes, and reactivate Copi as a specialist
third-layer reviewer for complex src PRs.

- **[LATER] PBI-4.4** — Wire autonomous src PR loop (Path B).
  GitHub Actions holds Crog's bearer token as an Actions secret.
  Cowork-Clead posts a task marker comment on a PR or sentinel
  location. Actions detects marker, fires Crog with clean task
  (no embedded credentials). Crog implements, opens PR, posts
  pr_done. Actions fires Cowork-Clead review Routine with scoped
  inputs {diff, SPEC.md, Review Standard}. Clead reviews, posts
  approval. Actions fires Crog merge instruction. Adam asleep.
  Prerequisites: PBI-4.1, PBI-4.3 confirmed.
  Reference: memory/decisions.md open question #2 (Path B) for
  full findings and dead ends already investigated.

- **[LATER] PBI-4.5** — Reactivate Copi as Layer 3 reviewer for
  complex src PRs.
  Three-layer review model:
  - Layer 1: Cowork-Clead alone — doc-only, memory writes (no review)
  - Layer 2: Crog implements, Clead reviews — standard src PRs
  - Layer 3: Copi added — large/complex/multi-file src PRs where
    cross-file consistency is the real risk
  Copi invoked by Clead's explicit decision per PR, not by default.
  Label-based trigger model from v1 applies unchanged.
  Reference: sugose/ai-project-template docs/COPILOT_LIMITATIONS.md
  for all operational lessons — do not re-investigate dead ends
  already documented there.
  Decision criteria for Layer 3: multi-file changes, interface
  changes, significant new components, any PR where Clead's
  diff-only review flags uncertainty about cross-file consistency.

---

## Process & team documentation

Committed follow-up work, not raw ideas — tracked here rather than left
to fall out of a chat session.

- **[NEXT] PBI-1.93** (follow-up of PBI-1.92, the lock it left unbuilt; product office PO-226; Clead, 2026-12-18) — A check that runs the rules of `.github/scripts/merge-pr.sh` on each PR and becomes a required check of `main`, so that a merge by hand cannot skip them. Branch protection exists: `main` requires `build` and `bootstrapper-test`, applies to admins, and blocks force-pushes and deletions (read through the API, 2026-12-18 11:57); it does not require the rules of the script.
  - (a) The script gets `--check PR`: it reads the PR as it does for a merge, merges nothing, and needs no `--session-link`, no `--message-file` and no `CLAUDE_CODE_SESSION_ID`. It leaves out the rules about those three. It judges every other rule, the check runs of the head included (PBI-1.95), with the check runs named `lock` and `lock-run` left out of every rule. It prints each reason, exits 0 when there is none and 1 when there is one, and 2 for a usage error. When a check run of the head other than `lock` is not completed, or a required check has no run yet, the verdict of the rule on the time of a verdict cannot be judged, and the result is "pending", not a refusal.
  - (b) `.github/workflows/lock.yml` runs it and sets a commit status `lock` on the head of the PR: `success`, `failure` (the description holds the first reason and the count of reasons; the job log holds all) or `pending`. The status is a commit status and not a check run, so that a run caused by a comment, which GitHub attaches to the default branch, still lands on the head, and so that the script's rule on the time of a verdict does not see it. Triggers: `pull_request` (opened, edited, synchronize, reopened, ready_for_review), `issue_comment` (created, edited, deleted; only on a PR), and `workflow_run` (completed) of the workflows that make the head's checks, so a verdict comment or a finished run changes the status. The job checks out `main` and never the PR's head, reads the PR and its comments only through the API, and holds `statuses: write` and read access to the rest.
  - (c) Shadow first: the status is posted but not required. It is required, as one more required check next to `build` and `bootstrapper-test`, once it has been `success` on the head at the merge of each of the next 5 PRs that merge and no PR it refused was one the script merged; a refusal of the lock that the script did not make is a finding to fix first. Clead tells Adam before it makes the setting (Adam, 2026-12-18 11:59). Removing it from the required checks is Adam's; a session never does it.
  - (d) `RULES.md` L § 7 (2) lists `lock` among the required checks, and L § 14 gets a paragraph for the job, when it becomes required. Tests: `tools/test-merge-pr.sh` gets cases of `--check` (each refusal, the pending case, a clean PR, no need of the three arguments, an unreadable PR), the Bootstrapper workflow runs them, and a wiring test pins the triggers, the permission and the checkout of `main`.
  - Not covered: a PR whose check runs are re-run after the last event (the status can be stale until the next event; the merge itself is judged again by the script); a PR from a fork (it gets no `statuses: write`, so the status is missing and the merge is blocked, which is wanted); a merge by an admin who removes the required check; bootstrapped projects (they have neither the script nor this check); acuteping and the product office.
  - Risk: with `enforce_admins` on, a wrong refusal of the lock blocks every merge. That is why (c) runs it as a non-required check first, and the way out is Adam's setting.
  - Done when: (a) and (b) are on `main` with tests that fail without each, a real run on a PR posts the status on its head, the shadow count of (c) is met, `lock` is a required check of `main`, and (d) is in.
  - Approved: Adam, 2026-12-18 11:59, "If you recommend it i agree", then "Then I approve apyr", to Clead's recommendation of 11:57 and 11:59 (the lock, shadow first, the setting told before it is made).
  - Progress: (a) and (b) are on `main` in #579 (Crog APPROVE at `8198af1`, 2026-12-18); (c) has begun with #580, whose head had `lock` at `success` when the script merged it (the count is read from the merges: the statuses of each head at `repos/OWNER/REPO/commits/<head>/statuses`, taken before the merge call). Settle PBI-1.94 to PBI-1.96 before (c) makes the status required. #579 was merged with the script of its own branch, because the script of `main` counted the job's own check run, which finished after the verdict, as a check run of the head.
  - PBI-1.95 changed (a): the count of (c) restarts after #585, the PR that built it. #585's own head was judged by the lock of `main`, which runs the old script, so it is not counted; the first PR that merges after #585 is the first of the 5 (Clead's reading of "restarts at that PR").

- **[NEXT] PBI-1.94** (follow-up of PBI-1.93, findings 1, 3, 5 and 6 of the Crog review of #579; Clead, 2026-12-18) — Harden `lock.yml` before it is required. (i) A failed read ends the job green or with no status and leaves an earlier `success` on the head: the state of the PR, the lookup of the PR of a `workflow_run`, an unreadable PR (the script prints `failure -`) and a failed status POST. Post `pending` at the start of a run, and treat a failed read as an error. (ii) The guard for a default branch with no `--check` (added in #579 for that one PR) is not needed now that `main` has it: remove it with its pin. (iii) The `workflow_run` of a fork PR has an empty `pull_requests`: its concurrency group is then the head SHA, and a head shared by two PRs updates one of them; make both per PR. (iv) The run block has no test that runs it: test it against a fake `gh`. Done when each part has a test that fails without it. A PR converted back to draft has no trigger; GitHub blocks that merge itself, so it stays.

- **[NEXT] PBI-1.95** (follow-up of PBI-1.93, finding 2 of the Crog review of #579; Clead, 2026-12-18) — Decide a gap in (a) before (c). `--check` leaves out the rule that every check run of the head is green, on the ground that the required checks cover it. `main` requires only `build` and `bootstrapper-test`; `description` (`RULES.md` L § 14 (2)) and the `pack-*` jobs are not required, and the merge script refuses a red or missing one. With `lock` required, a merge by hand can still skip those. Either `--check` judges the check runs that `main` does not require, or the gap is accepted and recorded.
  - Decided: Adam, 2026-12-18 17:34, "apyr", to Clead's recommendation of 17:32: `--check` judges `description` and the `pack-*` runs too, as the merge script does, with the runs named `lock` and `lock-run` still left out. Build it test first, in one PR with Crog's review. The script requires a run on the head only of `build`, `bootstrapper-test` and `description`, and accepts a skipped run of any other name; `--check` does the same, so a pack that a path rule skips is no refusal (the builder checks this against the script and the workflows before building). When it is built, (a) of PBI-1.93 loses its sentence that the rule on green check runs is left out, and the shadow count of (c) restarts at that PR (the recommendation Adam approved gave this as Clead's reading, not a rule).
  - Progress: built in #585 (tests first, Crog review); a records PR after the merge marks it done and moves it to `docs/BACKLOG-DONE.md`. `--check` takes the rules of the merge for the check runs. The one difference: a run that is not completed, and a required check with no run yet, give "pending" (exit 3), not a refusal; the merge refuses both. Open: the header comment of `.github/workflows/lock.yml` still says the rule on green check runs is left out. PBI-1.94's PR #584 claims that file, so the sentence is fixed once #584 has merged.

- **[NEXT] PBI-1.96** (follow-up of PBI-1.93, finding 4 of the Crog review of #579; Clead, 2026-12-18) — The merge script picks the `Crog review:` comments by their text and not by their author. A stranger's comment that begins so and holds a head, the session link and ID and the words "threat model" passes the verdict rules; one that begins so without a threat model makes `verdict-threat-earlier` refuse until a maintainer deletes it, and with `lock` required that blocks the merge of any PR whose comments anyone can write. Make the script take only verdicts of the accounts that may review, before (c). Test first.

---

## Moved from the product office (2026-11-08)

Template work that the product office's backlog held until the product owner decided, on 2026-11-08, that a project's work lives in its own backlog. Each entry names the product office entry it came from, which now points here.

- **[LATER] PBI-1.56** (Adam, 2026-10-01; moved 2026-11-08 from the product office's PO-12) — Renew the bootstrapper's publish token `fi-bootstrap-publish` before it expires on 2027-10-02.
  Create a new token with the same permissions (Contents and Workflows, read and write, only `factoincognito/ai-project-bootstrap`), update the `BOOTSTRAP_PUSH_TOKEN` secret in this repository, and delete the old token. Adam does all three; a session cannot. A calendar reminder goes in around 2027-09-18. The setup this token belongs to is described under PBI-1.10.

- **[LATER] PBI-1.57** (Clead, 2026-10-26, from Adam's decision that the template propagates the product office's rules to new projects; moved 2026-11-08 from the product office's PO-56, part 2) — A check that the purpose and goal in a made project's `memory/project.md` are filled in once its setup phase is over. The bootstrapper already leaves them for the first Clead session; after that phase the check fails CI.
  Part 1 of the product office entry, the `STATUS.md` stub, is done (`bootstrap/stubs/STATUS.md`, checked 2026-11-08). Part 3, the product office's reader skill flagging a project whose purpose or goal is missing, belongs to the product office and stays there.

- **[LATER] PBI-1.58** (Clead, 2026-10-26, a HOW decision Adam delegated in chat; moved 2026-11-08 from the product office's PO-51) — Skills and subagents in the template, so that made projects inherit them. One PBI each, in this order:
  1. Crog as fixed subagent definitions (`.claude/agents/`): a reviewer on Opus whose only input is the diff, `docs/SPEC.md` and `memory/standards.md`, and a merger on Sonnet (verdict comment first, then squash-merge). This replaces briefing Crog afresh in every Clead session. Not checked: how a made project's Claude setup picks up agent files; test it before promising it. The product office entry pointed to `docs/NEXT_SESSION.md` item 13 for the "roster" part; no such item was found there on 2026-11-08.
  2. A handover skill (`.claude/skills/`) carrying the procedure for handing a session's role back, so it runs when a session is told to hand over.
  Whether the inputs in item 1 still match the review inputs of the Rules (P-3 § 2) is checked when the PBI is specced.

- **[LATER] PBI-1.62** (Clead, 2026-11-08) — The `build` check downloads shellcheck from `github.com/koalaman/shellcheck/releases` (`.github/workflows/ci.yml`, step "Check the scripts with shellcheck") with `curl --retry 3`, so a GitHub outage on release downloads blocks every merge. Seen on 2026-11-08: from about 09:11 UTC every CI run failed on HTTP 504 for that download (runs 42466069856 on `main`, 42466077633 three attempts until 10:11 UTC, 42468753924, 42469213520); a run at about 09:01 UTC still passed. Possible fixes, to be specced: cache the checked archive between runs (`actions/cache`, keyed on version and SHA-256), or fall back to a second source with the same checksum. The same holds for the shfmt download in the next step.

- **[LATER] PBI-1.63** (Clead, 2026-11-17, from cutting `docs/NEXT_SESSION.md` from 134,970 bytes to a short handover) — Triage the notes the old staging file held. Their whole text is in the file at commit `070efd6` ([link](https://github.com/factoincognito/ai-project-template-v2/blob/070efd632f10c9fc73d235c9159627ea0d736d45/docs/NEXT_SESSION.md)); each group below, by line of that file, still needs a disposition under Process P-8 § 4: still open (its own PBI or an `IDEAS`-style entry), done (drop, with the PR that did it), or obsolete (drop, with the reason). None was checked against the code when the file was cut; the cut removed what the file itself marked as done or released.
  - **Open review notes marked non-blocking or "to keep":** lines 75, 86 to 96, 108, 114, 126, 130 to 131, 134 to 135, 138 to 144 (r3c, not reproduced), 162 (the project README still names "Cowork" and `docs/decisions/0001-rebuild-workflow.md` §6), 173 to 174, 182 and 193 (the wording item left for after run 5: say once what `build` and "line of work" are), 197 (what is left of PBI-1.54), and the notes by slice in 334 to 388 (slices S1 to S19 and PBI-1.18).
  - **Older entries cut as stale or answered; check each for something still open:** entry 5, a process audit of 2026-10-02 (283 to 302); entry 6, `CLAUDE.md` wording nits (304 to 312); entries 9 to 11 (390 to 413); entry 12, Clead in Code or in the Claude app, with an unanswered token-use question (415 to 425); entry 13, the template's value and its open questions (428 to 441); entry 14, answered (470 to 472); entry 15, the status overview, built as `STATUS.md` with two follow-ups left (473 to 496); the hand-back snapshot of 2026-10-15 (11 to 45); to-do 4, Adam's PC clone (204); "What waits for what" and the situation summary of 2026-10-02 (208 to 249).

- **[LATER] PBI-1.65** (Clead's proposal, 2026-11-18, from the release prep of v2.9.3, #470; Adam has not decided it) — Nothing prompts a release when Rules edition PRs merge. The bootstrapper (rebuilt only at a `v*` tag, L § 9 (1)) shipped edition `2026-11-08-9acd383` (v2.9.2) while `main` held `2026-11-18-7dc72e8`: ten days and 17 edition PRs (#452 to #469) behind. Decide whether that needs a rule, a check or nothing, and what it costs.

## Audit findings (2026-11-06)

The findings of the product office's audit of this project (Process P-6 § 8 (2)). Adam's decision: conditional accept, 2026-11-06.

## Audit findings (incremental audit, 2026-11-19)

The findings of the product office's incremental audit of this project that are new or not resolved (Process P-6 § 8 (2)). Adam's decision: a new conditional accept, 2026-11-19.

## Audit findings (incremental audit, 2026-11-23)

The finding of the product office's incremental audit of this project that is new (Process P-6 § 8 (2)). Adam's decision: a new conditional accept, 2026-11-23.

- **[NEXT] PBI-1.73** (incremental audit of 2026-11-23, finding F18, record `audits/ai-project-template-v2.md` in the product office; Adam's new conditional accept, 2026-11-23; due 2026-12-28, set by Adam's new conditional accept of 2026-12-18; it was moved from 2026-11-30 to 2026-12-21 on 2026-12-18 03:43; not met at the audit of 2026-12-18: the merge commits of `main` in #501, #555 and #556 have no trailers) — (§ 7): P-2 § 4 (5): commit `f6c7264` on #494's branch, a merge of `origin/main` into it, has neither `Claude-Session:` nor `Session-ID:`; all other commits of #488 to #498 and all 11 squash commits have both. Done when: the PRs merged after #498 have every commit, merge commits of `main` included, carry both trailers (a session that merges `main` into its branch gives the merge commit a message with both), or merge nothing into their branches; checked by an incremental audit of those PRs. If it is not met by the date, Clead recommends extending this entry (Process P-6 § 11 (4)).
  - Count (Adam, 2026-12-18 09:58, "The streak numbers are ok.", to Clead's proposal of 09:51): the next 10 PRs merged after #571 (merged 2026-12-18T08:52:15Z) show none missing, in a row; a miss restarts the count. Every merge commit of `main` among them carries both trailers; if none appears among the 10, the count rests on `tools/merge-main.sh` and the audit says so.

## Audit findings (incremental audit, 2026-12-18)

The findings of the product office's incremental audit of this project that are new or not resolved (Process P-6 § 8 (2)). Adam's decision: a new conditional accept, 2026-12-18, due 2026-12-28. Its conditions are F8, F9, F13, F15, F16, F17 and F18 (PBI-1.73, PBI-1.79 to PBI-1.84); F19 to F23 are not.

- **[NEXT] PBI-1.79** (incremental audit of 2026-12-18, finding F8, record `audits/ai-project-template-v2.md` in the product office; Adam's new conditional accept, 2026-12-18; due 2026-12-28) — (§ 7): P-2 § 4 (5), (1), `CLAUDE.md` L § 8 (2): the squash commits of #500 and #503 lack `Claude-Session:` and those of #559 and #560 lack `Session-ID:`; branch commits `a22ef30` (#503) and `21d8dd4` (#559) lack a trailer; the descriptions of #507, #508, #509 and #529 give the session link without the ID; 20 `Review agent tokens:` comments on 12 PRs name no session (P-3 § 4 (3), whose form names none, was removed 2026-12-07). Done when: in the PRs merged after #564 every commit and every squash commit carries both trailers and every description and comment names the session by link and ID; checked by an incremental audit.
  - Count (Adam, 2026-12-18 09:58, "The streak numbers are ok.", to Clead's proposal of 09:51): the next 10 PRs merged after #571 (merged 2026-12-18T08:52:15Z) show none missing, in a row; a miss restarts the count.
- **[NEXT] PBI-1.80** (incremental audit of 2026-12-18, finding F9, record `audits/ai-project-template-v2.md` in the product office; Adam's new conditional accept, 2026-12-18; due 2026-12-28) — (§ 7): P-4 § 5 (1): `CHANGELOG.md` at `52a6e54` names none of #528, #553 and the edition PRs #559 to #563; the edition PRs #531 to #536 and #538 waited 8 to 12 days for #552. Done when: it names those PRs and every PR merged after #564 except the one documenting itself (how edition PRs are listed is Adam's decision, open when this entry was made); checked by an incremental audit.
  - Count (Adam, 2026-12-18 09:58, "The streak numbers are ok.", to Clead's proposal of 09:51): the next 10 PRs merged after #571 (merged 2026-12-18T08:52:15Z) show none missing, in a row; a miss restarts the count.
- **[NEXT] PBI-1.81** (incremental audit of 2026-12-18, finding F13, record `audits/ai-project-template-v2.md` in the product office; Adam's new conditional accept, 2026-12-18; due 2026-12-28) — (§ 7): P-2 § 2 (3), (4): the titles of #543 (no scope), #544, #546 and #547 (summary starting with upper-case "PBI"). Done when: the titles of the PRs merged after #564 follow P-2 § 2 (3); checked by an incremental audit.
  - Count (Adam, 2026-12-18 09:58, "The streak numbers are ok.", to Clead's proposal of 09:51): the next 10 PRs merged after #571 (merged 2026-12-18T08:52:15Z) show none missing, in a row; a miss restarts the count.
- **[NEXT] PBI-1.82** (incremental audit of 2026-12-18, finding F15, record `audits/ai-project-template-v2.md` in the product office; Adam's new conditional accept, 2026-12-18; due 2026-12-28) — (§ 7): P-3 § 1 (2): the final `APPROVE` came before the head's CI had finished in 12 of the 20 gated PRs merged after #498 (#507, #540, #541, #543 to #548, #550, #554, #555). Done when: each gated PR merged after #564 shows its `APPROVE` posted after the CI of its head finished; checked by an incremental audit.
  - Count (Adam, 2026-12-18 09:58, "The streak numbers are ok.", to Clead's proposal of 09:51): the next 5 PRs merged after #571 that need a review (a change outside the records files) show none missing, in a row; a miss restarts the count. If fewer than 5 have merged by the due date, an extension under Process P-6 § 11 (4) is recommended, as the audit says. A Rules edition PR (`RULES.md` L § 8) needs no review and is not counted (Adam, 2026-12-18 17:24, "Apyr", to Clead's recommendation of 13:58).
- **[NEXT] PBI-1.83** (incremental audit of 2026-12-18, finding F16, record `audits/ai-project-template-v2.md` in the product office; Adam's new conditional accept, 2026-12-18; due 2026-12-28) — (§ 7): P-2 § 4 (1) to (3): 10 of the 20 gated PRs merged after #498 went to review without a claim step (#530, #541 to #548, #550). Done when: each gated PR merged after #564 shows a claim step (empty first commit, `[claim]` marker removed before review); checked by an incremental audit.
  - Count (Adam, 2026-12-18 09:58, "The streak numbers are ok.", to Clead's proposal of 09:51): the next 5 PRs merged after #571 that need a review (a change outside the records files) show none missing, in a row; a miss restarts the count. If fewer than 5 have merged by the due date, an extension under Process P-6 § 11 (4) is recommended, as the audit says. A Rules edition PR (`RULES.md` L § 8) needs no review and is not counted (Adam, 2026-12-18 17:24, "Apyr", to Clead's recommendation of 13:58).
- **[NEXT] PBI-1.84** (incremental audit of 2026-12-18, finding F17, record `audits/ai-project-template-v2.md` in the product office; Adam's new conditional accept, 2026-12-18; due 2026-12-28) — (§ 7): P-3 § 3 (1): the verdict on #507 has no threat model. Done when: every verdict on a gated PR merged after #564 has one before its findings; checked by an incremental audit.
  - Count (Adam, 2026-12-18 09:58, "The streak numbers are ok.", to Clead's proposal of 09:51): the next 5 PRs merged after #571 that need a review (a change outside the records files) show none missing, in a row; a miss restarts the count. If fewer than 5 have merged by the due date, an extension under Process P-6 § 11 (4) is recommended, as the audit says. A Rules edition PR (`RULES.md` L § 8) needs no review and is not counted (Adam, 2026-12-18 17:24, "Apyr", to Clead's recommendation of 13:58).
- **[NEXT] PBI-1.85** (incremental audit of 2026-12-18, finding F19, record `audits/ai-project-template-v2.md` in the product office; not a condition of the accept) — (§ 7): P-2 § 7 (2): the branch of #529 was force-pushed 16 seconds after the PR was opened. Done when: no PR merged after #564 shows a force-push.
- **[NEXT] PBI-1.86** (incremental audit of 2026-12-18, finding F20, record `audits/ai-project-template-v2.md` in the product office; not a condition of the accept) — (§ 7): P-2 § 1 (3): the branch of #558 is `records/changelog-557`; `records` is no commitlint type. Done when: every branch of a PR merged after #564 is `<type>/<description>` with a commitlint type.
- **[NEXT] PBI-1.87** (incremental audit of 2026-12-18, finding F21, record `audits/ai-project-template-v2.md` in the product office; not a condition of the accept) — (§ 7): P-9 § 6 (4): #564 changed the "Next step" of `STATUS.md` and left "Last update: 2026-11-23"; the PR that adds this entry sets it. Done when: every PR merged after #564 that changes a field of `STATUS.md` sets "Last update".
- **[NEXT] PBI-1.88** (incremental audit of 2026-12-18, finding F22, record `audits/ai-project-template-v2.md` in the product office; not a condition of the accept) — (§ 7): P-2 § 3 (2), P-3 § 3 (4): #554 (a shipped `.gitignore` change with a new test) has no test coverage narrative table, and its verdict did not ask for one. Done when: every PR merged after #564 that changes code has the table, or its verdict asks for it.
- **[NEXT] PBI-1.89** (incremental audit of 2026-12-18, finding F23, record `audits/ai-project-template-v2.md` in the product office; not a condition of the accept) — (§ 7): `RULES.md` § 27 (1): #545 holds three unrelated wording points of three backlog entries (PBI-1.61, 1.64, 1.76). Done when: no PR merged after #564 holds unrelated changes.
  - Prevention: the review standard of the product office, Process P-3 § 3 (8), has the reviewer check that the diff holds one fix (Adam, 2026-12-18 10:03, "F23 - yes"); it reaches this repository with the Rules edition of #575.

## Decision log (updated)

| Date | Decision | Rationale |
|---|---|---|
| 2026-06-27 | Language packs not carried over in skeleton | Skeleton is workflow structure only. Packs ported as explicit PBIs so each is reviewed against v2 structure. |
| 2026-06-27 | Bootstrap wizard deferred to PBI-1.4 | Language packs must exist before wizard can generate them. |
| 2026-06-27 | ~~python-blackjack-v2 as pilot project~~ — superseded 2026-09-30 | Originally: real, complex, known codebase. acuteping became the pilot instead; see memory/decisions.md. |
| 2026-06-27 | Doc-only changes owned by Cowork-Clead, no review gate | Cowork is both author and reviewer for its own memory writes — review adds no value. Review gate reserved for src changes where Crog implements and Clead reviews independently. |
| 2026-06-27 | Copi reactivated as Layer 3 only for complex src PRs | Copi's value is cross-file consistency on large/complex changes. Default reviewer role removed — called in deliberately by Clead's judgment. |
| 2026-06-27 | ~~Session-end autonomous write via Cowork schedule skill~~ — superseded 2026-06-28 | Originally: inactivity timeout as primary trigger. Superseded by the PBI-4.2 reframe — event-driven memory writes replace the inactivity model; the schedule-skill investigation is deprioritised. See PBI-4.2. |

---

## Explicitly out of scope for Phase 1

- ~~C# language pack~~ — moved into Phase 1 as PBI-1.23 (Adam, 2026-10-28), as a base pack
- Elixir language pack — planned in v1, not yet built, not a Phase 1 priority
- Automated merge — Adam merges, always

<!-- vizi:include BACKLOG-DONE.md -->
