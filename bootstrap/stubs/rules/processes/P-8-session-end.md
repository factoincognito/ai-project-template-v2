# Process P-8. Session end

P-8 § 1 Writing as the work goes
(1) Records are written when a decision is made and when a PR opens, whether or not the session ends with a check. The end-of-session check catches what was missed.
(2) No stop word is used. There is no automatic end-of-session hook, so the session runs the end-of-session check itself.

P-8 § 2 End-of-session check
Whenever a session reports work as done, and when the product owner says they are stopping, in any words, the session, before replying:
(1) gives every staging-file entry it touched a disposition in accordance with P-8 § 4, and resolves every pin it wrote this session in accordance with Process P-9 § 5;
(2) writes anything agreed in the session and not yet written down, to the container Process P-9 assigns, into the PR that § 18 (1) assigns;
(3) runs the check of P-8 § 3 last, so that it checks the state after (1) and (2);
(4) reports the session clean, or what is open and why, links the PRs from (2), and shows the product owner the diff of every memory file touched.

P-8 § 3 Clean session end state
A session is clean only when each of the following was checked in this session, not assumed from an earlier report:
(1) `git status` is clean in every repository touched, carry-over from earlier sessions included;
(2) every PR opened in the session, a records PR of § 18 (1) included, is merged and verified in accordance with Process P-4 § 3, or left open with the product owner's knowledge and a stated reason;
(3) every follow-up is persisted in the repository, in the container Process P-9 assigns; private memory does not count;
(4) every claim of done or confirmed rests on a direct check of that claim;
(5) `CHANGELOG.md`, where the project keeps one, reflects all merged PRs except the one documenting itself;
(6) "no open items" is checked against the actual threads (uncommitted diffs, unmerged PRs, unchecked claims), not against an empty tracking list;
(7) every pin of the session is in the backlog or has been dropped by the product owner;
(8) every slip the session learned of is named in its report, and each that cost the product owner something has its entry and its preventive measure, made or persisted, as P-8 § 7 sets out.

P-8 § 4 Graduation of staging entries
(1) Every staging-file entry touched in a session is promoted (to a backlog item, a decision or a document), re-affirmed as still next, or deleted as resolved or obsolete before the session is clean.

P-8 § 5 One task per session
(1) A session does one task; the next task starts in a fresh session.
(2) The handover of what is not finished is written to the repository, in the container Process P-9 assigns, before the session tells the product owner to start a fresh session.
(3) In a session the product owner starts, Clead tells the product owner, when its task is done, to start a fresh session for the next one. In the same reply it gives the product owner, as a **Now** item of its For you block and as one code block, the complete first message for that session. The message holds, in this order: the start line of Process P-1 § 2 (5); the delegation line of Process P-1 § 7 (1); one marker line, `--- End of the generic startup message ---`, which ends the generic startup part (the start line and the delegation line); and, after the marker, the next task where one is open. Where none is open, the message ends at the marker.
(4) A session the product owner starts whose earlier turns have been replaced by a summary (Process P-1 § 1 (3)) is not resumed, also when it works unattended. Once it has read the Rules again as that paragraph requires, it does no further work on its task: it writes the handover as (2) sets out, runs the end-of-session check of P-8 § 2, and tells the product owner in the way (3) sets out, with the task in hand as the next task and the place of its handover in the first message; while the product owner is away, that message goes into the report of Process P-10 § 1 (4). The handover lists every agent still running at the stop with its task. At the stop the session starts no agent, and waits for a running one only within the step it is in. Process P-1 § 1 (3) alone applies to an agent and to a scheduled run.

P-8 § 7 Slips
(1) A slip is a deviation from a rule, or a claim of a session's own that proved wrong, that took effect. A deviation takes effect when a command has run, when a text has been posted or reported where a reader may act on it (a PR description, a comment, a report), or when a change has reached the default branch of its repository. A deviation in a file of an unmerged PR that its review or a check found before the merge is not a slip; the same deviation in the PR's description or a comment, or a claim of done that proved wrong, is. The session that made it, another session, the product owner, an audit or a check may find it.
(2) The session that learns of a slip (it found it, the product owner or a check told it, or an agent it started reported it) does (a) in the same session, and (b) to (d) too where the slip cost the product owner something ((7)). An agent whose task excludes these steps reports the slip to the session that started it and does not take them.
(a) It tells the product owner in its next report: the rule, what happened and what it cost, what it infers marked as inferred.
(b) It names the cause the evidence shows, and marks a cause it infers as inferred.
(c) It takes a preventive measure that works without a session having to remember the rule: a check, a test, a tool or a hook, or the rule changed so that the slip is no longer possible or no longer unnoticed. A rewording alone is a measure only where the cause under (b) is the wording itself. A promise to take more care is none.
(d) It writes the record as a backlog entry (Process P-9 § 1 (1)): the rule, what happened, the cause, the measure, and one line on how the measure would have stopped or exposed this slip. The entry goes in the backlog of the repository whose files the measure changes; where the measure changes the Rules or a process, that is the repository that holds them, also where the slip happened in another repository.
(3) The measure is in the rules: a measure that changes a rule or a process is that change; any other measure is named, with a pointer to it, in the paragraph of the Rules, the process or the local rule that the slip departed from. A measure that changes a rule, a process or code goes through Process P-2 to Process P-4 as any other change.
(4) Where the session does not make the measure in the session, the entry of (2)(d) is open with `due YYYY-MM-DD` (Process P-9 § 2 (4)) and the report names it. Where it makes the measure, the entry is marked `DONE` in the PR that carries the measure.
(5) A repeat that cost the product owner something ((7)) is reported, and added with its date to the entry of the slip while the measure there is only persisted; the due date stays. After the measure was made, such a repeat shows that the measure failed: the session applies (2) again, with a measure that replaces or backs the first, and the new entry names the earlier one.
(7) A slip cost the product owner something where it led to a wrong statement to the product owner, to lost or wrong work or to an approval that the product owner had to give, or where a session got around a safeguard. Tokens are no such cost. Any other slip, a repeat included, a session names in its next report in one line, and that is all. The same holds for a gap or an improvement that a session or a reviewer finds, without a slip, in these Rules or in the tools that make sessions follow them: it gets no entry and no change, unless it cost the product owner something of that kind or the product owner asks for it. What is only named in this way needs no follow-up (§ 17 (1)). This test does not apply to what a review finds in the PR under review, nor to the findings of an audit.
