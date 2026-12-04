---
name: create-pull-request
description: Create an Azure DevOps (ADO) Pull Request through a supervised, staged workflow — gathering work-item info, then (in later stages) drafting and opening the PR. Use whenever the user wants to make/open/create a pull request or PR in Azure DevOps, even if they don't say "skill". Triggers on "make a PR", "create a pull request", "open a PR", "start a PR for this work item" or similar phrases.
---

# Create Pull Request (Azure DevOps)

A staged, supervised workflow for creating an ADO Pull Request. The user drives it and answers
questions along the way. Run the stages **in order** and **do not proceed past a stage that halts.**

## Hard rules

- **ADO MCP is the ONLY channel for ADO API data.** Use the Azure DevOps MCP server
  (`mcp__AzureDevOps__*` tools) for every ADO read/write — work items, pull requests,
  project/repo metadata, etc. Do not use any alternative tool or API to reach that data.
- **Ordinary git operations against the repo are allowed** — `git remote`, `git fetch`,
  `git branch`, `git rev-parse`, etc. Git is the VCS transport, analogous to the az-for-auth
  carve-out below; it is not the ADO API.
- **Never call the Azure CLI (`az`) directly.** The CLI is used only by the MCP server, under the
  hood, for auth. If auth is the problem, tell the user — don't run `az` yourself.

## Speed rules (read before running anything)

This workflow is optimized for **few round-trips and few user stops**. Two rules do most of the
work — follow them literally:

- **Batch every independent call into ONE message.** Wherever a stage lists calls that don't
  consume each other's output — several `Read`s, a git command plus an ADO read, two work-item
  updates — issue them as multiple tool calls in a single message. The stages are written as
  numbered prose for clarity; that numbering is **not** an instruction to take one turn per step.
- **Group user questions.** `AskUserQuestion` takes up to **4 questions per call** and up to
  **4 options per question** (an "Other" option is added automatically — never author one).
  Never ask serially what can be asked together. Both caps are hard: exceeding either is a silent
  failure, so truncate the option list and let "Other" absorb the tail.

Target for a full run: **~16 model turns, 3 user stops** (4 for a Multi-Implementation PR).

## Startup — load the ADO tools (replaces the old system check)

The `mcp__AzureDevOps__*` tools are deferred. Load **all** of them the workflow can need in **one**
`ToolSearch` call — each unanticipated tool later costs a `ToolSearch` *plus* a "Tool loaded" turn:

```
select:mcp__AzureDevOps__repo_repository,mcp__AzureDevOps__wit_work_item,mcp__AzureDevOps__wit_work_item_write,mcp__AzureDevOps__repo_pull_request,mcp__AzureDevOps__repo_pull_request_write,mcp__AzureDevOps__wit_work_item_link_write
```

These are **action-based tools**: one tool per resource, with the operation chosen by an `action`
parameter. Six tools cover the whole workflow:

| Tool | Actions this workflow uses |
| --- | --- |
| `repo_repository` | `get` — resolve `repository_id` (Stage 1a) |
| `wit_work_item` | `get`, `get_batch`, `get_type` — work items, children, field metadata |
| `wit_work_item_write` | `update_batch`, `update` — hours + state on sub-tasks |
| `repo_pull_request` | `get` — post-create verification (Stage 4.4) |
| `repo_pull_request_write` | `create`, `update` — create the PR, then set auto-complete |
| `wit_work_item_link_write` | `link_to_pull_request` — only if a `workItems` link is missing |

### Do not halt on a name mismatch

The ADO MCP server renames and consolidates its tools between versions. **A zero-match
`ToolSearch` on the exact names above means the query is stale, not that the MCP is missing.**
Before halting, re-query by keyword to discover the current names — e.g.:

```
+AzureDevOps repository pull request work item
```

Halt **only** when no `mcp__AzureDevOps__*` tool exists at all. If the names differ from the table,
use the current ones and **tell the user the skill's tool list needs updating** — the mapping in
these stage files is a naming convention, not a contract.

**There is no separate liveness ping.** Stage 1a's `repo_repository` (`action: "get"`) call is
required anyway (it resolves `repository_id`) and proves the server is reachable *and* authenticated
*and* that the project/repo exist. If that call fails with a connection or auth error → **Halt**.

### Halt behavior (strict)

- **Stop immediately** and tell the user, plainly, that **the Azure DevOps MCP is not available**.
- Do **not** investigate the cause.
- Do **not** suggest or attempt any fallback.
- Do **not** use any alternative tool or API.
- Do **not** run the Azure CLI (`az`) or any other command.

End the workflow there. The user will fix the MCP/auth and re-run the skill.

## State

This workflow persists gathered info and decisions to a state file so they survive context
compaction and the user can inspect them. **Read `references/state-file.md`** for the schema,
location, and read/write rules. Write it at **stage boundaries**, bundled into the same message as
the next independent call.

## Stages

**Read the stage files in two batched messages, not one per stage:**

1. First message — `references/state-file.md` + `references/stage-1a-gather.md` +
   `references/stage-1b-subtasks.md` (3 `Read` calls, 1 turn).
2. Second message, once Stage 1b is done — `references/stage-2-differences.md` +
   `references/stage-3-description.md` + `references/stage-4-create-pr.md` (3 `Read` calls, 1 turn).

| Stage | What it does | Reference |
| --- | --- | --- |
| 1a | Gather — repo info script, **one grouped 4-question prompt**, work item(s) | [references/stage-1a-gather.md](references/stage-1a-gather.md) |
| 1b | Sub-tasks — find the "PR to &lt;env&gt;" child (deployment targets only), complete in-progress implementation sub-tasks | [references/stage-1b-subtasks.md](references/stage-1b-subtasks.md) |
| 2 | Differences — pull, diff vs origin/target, distilled change report | [references/stage-2-differences.md](references/stage-2-differences.md) |
| 3 | PR description — fill the PR template, write it to a file | [references/stage-3-description.md](references/stage-3-description.md) |
| 4 | Create the PR — confirm (description + options on one card), create, auto-complete, advance sub-task, open in browser | [references/stage-4-create-pr.md](references/stage-4-create-pr.md) |
