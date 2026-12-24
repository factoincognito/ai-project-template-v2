<!--
The format and upkeep of this file are set by Process P-9 § 6. Keep the
headings as they are: the product owner's overview of all projects reads
them.
-->

# Status

Last update: 2026-12-24

## Phase
Build and release. the last tag is v2.11.0 (2026-11-23, tag on `721f49f`, release prep [#524](https://github.com/factoincognito/ai-project-template-v2/pull/524); the Bootstrapper run on the tag succeeded, `publish` included, and the bootstrapper repository carries the script at v2.11.0). v2.11.0 ships the setup's note about the .NET SDK and the pack's minimum SDK version (PBI-1.75, [#519](https://github.com/factoincognito/ai-project-template-v2/pull/519)) and the Rules edition `2026-11-23-b4bccd0`. The tag before it, v2.10.0, shipped the `csharp` pack in the setup script and `bootstrap/e2e-check.sh`.

## Current focus
PBI-1.23, the C# pack, is done (moved to [`docs/BACKLOG-DONE.md`](https://github.com/factoincognito/ai-project-template-v2/blob/main/docs/BACKLOG-DONE.md)): its "Done when, part 2" (c) is met: the end-to-end run of the setup with `--pack csharp` passed on v2.10.0 on 2026-11-23 (run 6, `docs/NEXT_SESSION.md`). PBI-1.75, the setup's note about the .NET SDK with a minimum SDK version in the pack, is done too (built, reviewed and merged in [#519](https://github.com/factoincognito/ai-project-template-v2/pull/519), released in v2.11.0; its two non-blocking follow-ups are PBI-1.76). Then the rest of PBI-1.54, in the same file. Adam is having a C# app designed as a final proof of concept in another session; this repository holds nothing about it.

## Next step
[PBI-1.100](https://github.com/factoincognito/ai-project-template-v2/blob/1de5e936b5fe8fd7105fe8434b57df5961c887c2/docs/BACKLOG.md?plain=1#L438), [PBI-1.101](https://github.com/factoincognito/ai-project-template-v2/blob/1de5e936b5fe8fd7105fe8434b57df5961c887c2/docs/BACKLOG.md?plain=1#L440), [PBI-1.102](https://github.com/factoincognito/ai-project-template-v2/blob/1de5e936b5fe8fd7105fe8434b57df5961c887c2/docs/BACKLOG.md?plain=1#L442), [PBI-1.103](https://github.com/factoincognito/ai-project-template-v2/blob/1de5e936b5fe8fd7105fe8434b57df5961c887c2/docs/BACKLOG.md?plain=1#L444) and [PBI-1.104](https://github.com/factoincognito/ai-project-template-v2/blob/1de5e936b5fe8fd7105fe8434b57df5961c887c2/docs/BACKLOG.md?plain=1#L446) in [`docs/BACKLOG.md`](https://github.com/factoincognito/ai-project-template-v2/blob/main/docs/BACKLOG.md), due 2027-02-01: the conditions of the conditional accept after the incremental audit of 2026-12-20. The checks that keep the slips from recurring ([#610](https://github.com/factoincognito/ai-project-template-v2/pull/610), [#611](https://github.com/factoincognito/ai-project-template-v2/pull/611), [#614](https://github.com/factoincognito/ai-project-template-v2/pull/614), [#616](https://github.com/factoincognito/ai-project-template-v2/pull/616)) are rules of the product office's merge script since [#635](https://github.com/factoincognito/ai-project-template-v2/pull/635); the entries stay open until an incremental audit shows the counts. That audit starts once the PRs that the last three lack have merged, at the latest on 2027-02-01. [PBI-1.99](https://github.com/factoincognito/ai-project-template-v2/blob/1de5e936b5fe8fd7105fe8434b57df5961c887c2/docs/BACKLOG.md?plain=1#L388), the measure for the slips of the unattended batch, is due 2026-12-28.

## Blockers
acuteping no longer waits for run 5; what else it waits for is kept in the product office.
