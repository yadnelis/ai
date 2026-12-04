# Stage 4 — Create the PR (and open it)

Absorbs the old Stage 5. Prerequisite: Stage 3 wrote `stage_3.description_path`. The failure-prone
lookups (`repository_id`, source branch pushed) were resolved in Stage 1a, and auto-complete was
answered in Stage 1a's grouped question.

Creating a PR is an outward, irreversible action — **do not call the create tool until the user
approves the confirmation card (4.2).** That stop is deliberate and stays.

Use ADO MCP only for the ADO calls. All tool schemas were loaded at startup (see SKILL.md).

## 4.1 — Pre-create verification + parameter assembly (one message, no prompting)

Confirm the source branch on origin still matches local `HEAD`, in the **same message** as any other
independent work:

```powershell
git rev-list --count origin/$branch..HEAD
```

If new commits appeared (count > 0), **auto-push** and tell the user:

```powershell
git push origin $branch
```

Assemble from state — nothing here needs the user:

- `repositoryId` ← `repo.repository_id`.
- `sourceRefName` ← `refs/heads/<branch>`.
- `targetRefName` ← `refs/heads/<repo.target_branch>`.
- `workItems` ← a **space-separated string** of ids (the MCP expects a string, not an array):
  every id in `work_items[]` **plus** every `pr_subtask[].id` (parent work item(s) + the matched
  "PR to &lt;env&gt;" sub-task), deduped — e.g. `"123456 123459"`. If `pr_subtask[]` is empty
  (non-deployment target), it's just the parent id(s).
- `title`:
  - Single work item → **`<id> - <short summary>`**.
  - Several ids → join with commas: **`<id1>, <id2> - <short summary>`**.
  - The short summary is a concise (≤ ~70 char) phrase from the work-item title / the description's
    lead sentence. Same writing rules as Stage 3: technical, no PM language, never the word "flow".
  - **Carry the scope limit into the title** when the PR is a partial slice, e.g.
    `123456 - Move report generation to a background job (PDF export only)`.
- `description` ← the contents of `stage_3.description_path`.
  - **Enforce ADO's 4000-character limit.** If it exceeds 4000 chars, **stop**: report the length
    and ask the user to trim the file, then re-read and re-check. **Never auto-truncate.**
- `isDraft` ← `true` only if the user asked for a draft. Otherwise `false`. Shown on the card.
- `transitionWorkItems` — **decided, not asked**, from the parent work-item type(s):
  - All parents are **PBI** → `true` ("always complete related items").
  - Any parent is a **PF** → `false` ("manually complete the PR to &lt;env&gt; item"). Treat mixed
    PBI/PF as PF (conservative → manual).

## 4.2 — The single confirmation stop

**One message** containing (a) the card as text, (b) the full description inline, (c) the file path,
and (d) an `AskUserQuestion` call. That's one user stop covering description approval *and* the last
option.

> **(b) is mandatory. Paste the description's actual text into the message.** A path alone is not
> approval-ready — the user cannot approve what they cannot see, and pointing at the file instead of
> showing it forces them to ask "where is the description?", which costs the exact round-trip this
> stage exists to save. Render the whole body (Summary + Other Changes), and summarise only the
> checkbox block, e.g. `Unit tests ✓ · Manual testing ✓ (checked by agent) · Migrations ✗ …`.
> Give the path **in addition**, never instead.

Card:

```
Title:         <title>
Source:        <branch>
Target:        <repo.target_branch>
Repository:    <repo.ado_repo> (<repo.ado_project>)
Work items:    <id id ...>
Draft:         yes | no
Auto-complete: yes | no        (answered in Stage 1a)
Transition WI: yes | no        (auto, by type)

Description (also at <stage_3.description_path> — edit it there if you want changes):
<the full description, inline>
```

Then the questions, in the same message:

1. **Delete the source branch on completion?** Yes / No. **Ask this only when auto-complete = Yes** —
   branch deletion only applies via auto-complete. When auto-complete = No, skip the question and
   tell the user they'll choose it themselves when completing manually.
2. **Create this PR?** Create it / Let me edit the description first.

On "let me edit": stop, let them edit `pr-description.md`, then **re-read the file** and re-show the
card. On "create it": **re-read `pr-description.md` first regardless** — the user may have edited it
while the card was up — then set `stage_3.approved: true` and call `repo_pull_request_write` with
`action: "create"` and the assembled parameters (`repositoryId = repo.repository_id`, so `project`
is not needed).

**The create response is thin.** It returns `pullRequestId`, title, description, refs and draft
state — but **no `workItemRefs`, no `webUrl`, and no confirmation of completion options.** Do not
read the absence of those as failure; verify them in 4.4 instead.

## 4.3 — Completion settings + sub-task advance (one message, batched)

These two are independent — issue them **together**.

**a. Auto-complete.** If auto-complete = Yes, call `repo_pull_request_write` with
`action: "update"` on the new PR:
- `repositoryId = repo.repository_id`, `pullRequestId = <new id>`.
- `autoComplete = true`.
- `deleteSourceBranch = <answer from 4.2>`.
- `transitionWorkItems = <the type-based value from 4.1>`.
- **Leave `mergeStrategy` unset** → tool/ADO default (`NoFastForward`). Do not set `bypassReason`
  (policies are not bypassed). Leave every other option default.

**This response is thin too** — it echoes the same PR shape as create, without
`autoCompleteSetBy` or `completionOptions`. Its success code is not proof auto-complete stuck;
4.4's `get` is what confirms it.

If auto-complete = No, skip this call.

**b. Advance the "PR to &lt;env&gt;" sub-task(s).** For each entry in `pr_subtask[]` (deployment PRs
only — skip if empty), use a **single** `wit_work_item_write` (`action: "update_batch"`, payload in
`batchUpdates`) covering all of them so work shows as started and they can be completed later:

```json
[
  { "id": 123459, "op": "Add",     "path": "/fields/Microsoft.VSTS.Scheduling.CompletedWork", "value": "0" },
  { "id": 123459, "op": "Replace", "path": "/fields/System.State",                            "value": "In Progress" }
]
```

- **State → `In Progress` only if the recorded `state` is `To Do`** — don't regress an item that's
  already In Progress or further.
- **Completed Work → `0` only when it is currently unset.** 0 is required for the item to be
  completable later (manually for PFs, or via the auto-complete transition for PBIs), but writing it
  unconditionally **clobbers real logged hours** on a sub-task someone already worked. Use the
  `CompletedWork` value fetched in Stage 1b: if the field is absent or null, add `0`; if it already
  has any value, **omit the op entirely** and leave it alone.
- If both ops are skipped for an item (already In Progress *and* already has hours), issue **no
  update at all** for it rather than an empty one.
- Same gotchas as Stage 1b: `op` is **capitalized** in the batch tool (`Add` / `Replace`), and hours
  precede the state op. On failure, fall back to per-item `wit_work_item_write` (`action: "update"`)
  in one message.

Record `stage_4.completion` (`auto_complete`, `delete_source_branch`, `transition_work_items`) and
`pr_subtask[].advanced = true` per updated item.

## 4.4 — Verify, open, report (one message)

- **Verify with one read.** Call `repo_pull_request` (`action: "get"`, `project`,
  `repositoryId`, `pullRequestId`, **`includeWorkItemRefs: true`**). Neither the create nor the
  update response carries this, so **this call is required, not optional** — it is the only
  confirmation of all three things at once:
  - `workItemRefs[]` matches every id you passed. If any are missing, link them via
    `wit_work_item_link_write` (`action: "link_to_pull_request"`), or report the gap.
  - `autoCompleteSetBy` is present and `completionOptions.transitionWorkItems` is as intended
    (when auto-complete = Yes). `completionOptions.mergeStrategy: 1` is `NoFastForward`.
  - `mergeStatus` — ADO's `PullRequestAsyncStatus` enum: `0` notSet, `1` queued, **`2` conflicts**,
    **`3` succeeded**, `4` rejectedByPolicy, `5` failure. **Do not guess this mapping** — `2` is a
    *conflict*, not success. Corroborate with `lastMergeCommit`: it is present on a clean merge and
    absent when the merge could not be produced. **Report a conflicting merge to the user
    prominently** — auto-complete will not merge until the conflicts are resolved.
- **Open it in the browser** (this is the old Stage 5, folded in). The create response has **no
  `webUrl`**, and the `url` it does carry is the `_apis` REST endpoint, not a page a browser can
  render — so **construct the web URL**:
  ```
  https://dev.azure.com/<repo.ado_org>/<repo.ado_project>/_git/<repo.ado_repo>/pullrequest/<pr_id>
  ```
  (URL-encode the project if it contains spaces.) Then:
  ```powershell
  Start-Process "<pr-url>"
  ```
- **Report** the PR URL and id to the user.
- Record `stage_4`: `pr_id`, `pr_url`, `is_draft`, `title`, `created: true`, `opened: true`.

This is the final stage.
