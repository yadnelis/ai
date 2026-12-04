# Stage 1b — Sub-tasks (find "PR to &lt;env&gt;" + complete in-progress implementation sub-tasks)

Merges the old Stages 1.3 and 1.4. They fetched the **identical** children, so this stage fetches
them **once** and serves both purposes.

Prerequisite: Stage 1a done (`work_items[]`, `repo.target_branch`, `is_deployment_target`).
Runs before the PR is created. ADO MCP only.

Two purposes:

1. **Find the "PR to &lt;env&gt;" child sub-task** (deployment targets only) so its ID is known
   before description work and can be linked at create time.
2. **Complete the parent's in-progress *implementation* sub-tasks** — they're usually done by the
   time you open a PR but left in **In Progress** with no logged hours. Close them out here.

**Do NOT** complete the parent work item(s) or the "PR to &lt;env&gt;" task in this stage. The
parent is handled on merge (Stage 4's auto-complete transition); the "PR to &lt;env&gt;" task is
advanced in Stage 4 after the PR exists.

## Fetch the children — once, for both purposes

ADO has **no** "get sub-tasks" call — sub-tasks are **child work items** connected by a hierarchy
link. Discovery is two calls (relations, then titles).

**Gotchas (bake these in):**
- Pass `project` (`repo.ado_project`) **explicitly** — a work-item ID alone won't resolve, and the
  MCP can't prompt for it.
- `expand: "Relations"` is **mandatory** to see children (default `None` hides them). **The enum is
  capitalized** (`None` / `Relations` / `Fields` / `Links` / `All`) — lowercase fails validation.
- `expand` and `fields` **cannot be combined** on `wit_work_item` `action: "get"` — that's why discovery
  (relations) and the title lookup (batch) are two separate calls.
- Child IDs are the **trailing integer of each relation `url`** (e.g. `.../workItems/123459` → `123459`).
- `System.LinkTypes.Hierarchy-Forward` = **child** (sub-task, points down);
  `System.LinkTypes.Hierarchy-Reverse` = **parent** (points up). Don't mix them up.

**Procedure:**

1. **Discover children — usually free.** Stage 1a's single-work-item fetch uses `expand: "All"`,
   whose response **already includes `relations`**. So for the common single-work-item PR, **skip
   this call entirely** — parse the children out of the payload you already have. Only issue
   `wit_work_item(action="get", id=<parent>, project=<repo.ado_project>, expand="Relations")` for parents
   whose relations you don't have yet (i.e. the extra parents on a Multi-Implementation PR, which
   took the narrow-fetch path), and issue those **all in a single message**.

   Keep relations where `rel == "System.LinkTypes.Hierarchy-Forward"`; parse each child's `url`
   trailing integer.
2. **Fetch titles — one batch call across all parents' children:**
   `wit_work_item(action="get_batch", ids=<all childIds>, project=<repo.ado_project>,
   fields=["System.Id","System.Title","System.WorkItemType","System.State",
   "Microsoft.VSTS.Scheduling.CompletedWork"])`.

   **A field absent from the response means unset** — `CompletedWork` is simply omitted rather than
   returned as `null`. Stage 4.3b's clobber guard depends on reading it that way.

   **Not every child is a sub-task.** The batch may include `Impediment` items (e.g.
   `PR Dependency: 123460`) alongside `Task`s. Purpose 2's `In Progress` + not-`PR to ` filter
   already excludes closed ones, but don't treat a non-`Task` child as an implementation sub-task.

   Fetch `CompletedWork` here so Stage 4 doesn't have to go back for it — see the clobber guard in
   Stage 4.3b.

## Purpose 1 — the "PR to &lt;env&gt;" sub-task (deployment targets only)

**Gate: only run this part when `is_deployment_target` is true** (from Stage 1a). For any other
target (`main`, `*/main`, `sprint/*`, custom) there is no "PR to &lt;env&gt;" sub-task to link —
skip to Purpose 2.

1. **Match** each child title against `^PR to (.+)$` (case-insensitive); capture the env token.
2. Compare against `target_env` from Stage 1a (e.g. `Deployment/Alpha` → `Alpha`), **case-insensitive
   and abbreviation-tolerant** — treat them as matching when either string is a **prefix** of the
   other. Real titles are abbreviated: `PR to Dev` is the sub-task for `Deployment/Development`,
   and `PR to Prod` for `Deployment/Production`. Exact-only matching sends the common case down the
   "ask the user" path for nothing.
   - **A sub-task matches the branch env** (one or more) → use those.
   - **Exactly one `PR to *` sub-task exists and it doesn't prefix-match** → still **ask**, but say
     what you found; with only one candidate there's nothing to disambiguate, so a plain confirm is
     enough.
   - **Several `PR to *` sub-tasks exist and none prefix-matches** → **ask** via `AskUserQuestion`:
     single-select of the found sub-tasks, plus a **none/skip** option. Fold this into the hours
     prompt below (same call) whenever both are needed — they're both about these children.
   - **No `PR to *` sub-task exists at all** → report it and continue without an env link.

Record the matched sub-task(s) to `pr_subtask[]` (`id`, `title`, `env`, `parent_id`, and current
`state` from the batch fetch). Stage 4 adds these IDs to the PR's `workItems` and uses `state` to
decide whether to advance them.

## Purpose 2 — complete the in-progress implementation sub-tasks

**Select** children where **`System.State == "In Progress"`** **and** the title does **not** match
`^PR to ` (case-insensitive). This excludes To Do / already-Done items and the "PR to &lt;env&gt;"
task.

If none qualify → say so and continue to Stage 2. **No prompt at all** in that case.

### Ask for hours — ONE grouped call

Ask **all** selected sub-tasks in a **single** `AskUserQuestion`: one question per sub-task (id +
title in the question text), options `1` / `2` / `4` / `skip`. The auto-added "Other" covers any
other number, including fractions.

- **4 questions max per call** → spill to a second call only at 5+ sub-tasks.
- **4 options max per question** → that's why the list is `1` / `2` / `4` / `skip` and not longer.
- `skip` is the safety valve — e.g. a Partial Implementation PR where an In Progress task isn't
  actually finished. Skipping leaves that task untouched.

### Complete them — ONE batched write

Replace the old per-sub-task loop with a **single** `wit_work_item_write` call with
`action: "update_batch"`. The payload goes in **`batchUpdates`** — a **flat array** of
`{id, op, path, value}`, so hours + state for *every* sub-task go in one call. (Don't reach for
`updates`; that parameter belongs to `action: "update"`, which takes no `id` per entry.)

```json
[
  { "id": 123457, "op": "Add",     "path": "/fields/Microsoft.VSTS.Scheduling.CompletedWork", "value": "3" },
  { "id": 123457, "op": "Replace", "path": "/fields/System.State",                            "value": "Done" },
  { "id": 123458, "op": "Add",     "path": "/fields/Microsoft.VSTS.Scheduling.CompletedWork", "value": "1" },
  { "id": 123458, "op": "Replace", "path": "/fields/System.State",                            "value": "Done" }
]
```

**Two gotchas:**

- **`op` is capitalized in `update_batch`** (`Add` / `Replace` / `Remove`) — unlike the lowercase
  `"add"` / `"replace"` that single-item `action: "update"` takes. Getting this wrong fails
  validation.
- **Hours must come before the state transition** for a given id (an item isn't completable without
  hours). This relies on the batch preserving array order per work item. **If a sub-task lands in
  `Done` with empty `CompletedWork`, or the transition is rejected, fall back** to per-item
  `wit_work_item_write` (`action: "update"`) calls — hours first, then state — issued in **one
  message** (still one turn, just N calls).

Sub-tasks answered `skip` get **no entries** in the array.

## Before moving on

Write `pr_subtask[]` and `completed_subtasks[]` (`id`, `title`, `hours`) to the state file, bundled
into the same message as Stage 2's script call. Then continue to Stage 2.
