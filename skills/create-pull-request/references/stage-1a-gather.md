# Stage 1a — Gather (repo info + PR type + work items)

Merges the old Stages 1.1 and 1.2. **Four turns total**, in this order:

1. run the repo-info script
2. **one** `AskUserQuestion` (4 questions)
3. **one** message issuing the repo lookup + the work-item fetch together
4. one state write (bundled with the first call of Stage 1b)

**Why so much up front:** resolve every failure-prone, remote-dependent value *before* the
description is generated, so the skill never fails *after* you've invested in a description.

## Terminology

- **PBI** (Product Backlog Item) = a feature.
- **PF** (Product Finding) = a bug.
- "Feature" below means either a feature or a bug fix.

## Step 1 — Run the repo-info script (one call)

All of the git plumbing is collapsed into one script. Run it from the repo working directory (the
tool's cwd):

```powershell
& "<skill>/scripts/stage-1-1-repo-info.ps1"
```

(`<skill>` is this skill's base directory — the path given in the SKILL.md header.) It refreshes
remote refs (`git fetch --all`), parses the origin remote, ranks target candidates, detects the
work-item ID, reads the PR template, and performs the fail-early **source-branch** push. It emits
one JSON object:

| field | use |
| --- | --- |
| `root` | → `repo.root` |
| `ado_org` / `ado_project` / `ado_repo` | → `repo.ado_org` / `repo.ado_project` / `repo.ado_repo` (already URL-decoded, e.g. `%20` → space) |
| `source_branch` | → `branch` (reused by Stage 4 `sourceRefName`) |
| `target_candidates[]` | **ranked** suggested targets — `Deployment/*` first, then `main` / `*/main`, then the latest `sprint/*` |
| `detected_work_item_id` | `\d{6}` from the branch name; `null` on zero or 2+ matches |
| `commit_subjects[]` | branch commit subjects — **suggestions only**, see Step 2 |
| `pr_template` / `pr_template_source` | template **content** + `"repo"` or `"fallback"` (Stage 3 consumes this — do not re-read the file) |
| `origin_branch_existed` / `pushed` / `unpushed_after` | pre-flight push status |

**Non-ADO remote.** If `ado_org` / `ado_project` / `ado_repo` come back `null`, the origin remote
wasn't an `https://…@dev.azure.com/…` URL (SSH or legacy `*.visualstudio.com`) → **ask the user**
for the project and repo (fold into Step 2's call as a 5th concern only if you must — otherwise ask
right after). `ado_org` is needed to build the PR web URL in Stage 4.

**Pre-flight push.** The script already ensured `origin/<source_branch>` == `HEAD` (pushing with
`-u` if the branch was missing, or a plain push if it was behind) so the Stage 2 diff matches what
the PR will contain. If `pushed` is `true`, tell the user you pushed. A push/permission failure
surfaces here as a script error — before any description work.

## Step 2 — ONE grouped question (4 questions, one call)

Every one of these depends only on script output, so they go in a **single** `AskUserQuestion`:

| # | Header | Question | Options |
| --- | --- | --- | --- |
| 1 | `Target` | Which branch should this PR target? | the **top 3** of `target_candidates[]` |
| 2 | `PR type` | What kind of PR is this? | Complete / Revision / Partial Implementation / Multi-Implementation |
| 3 | `Work item` | Work item for this PR? | `<detected_work_item_id>` if non-null, else the top 3 `commit_subjects[]` IDs as *suggestions* — "Other" absorbs a typed ID |
| 4 | `Auto-complete` | Set the PR to auto-complete? | Yes / No |

**The two caps are hard, and both are silent failures:**

- **Max 4 options per question.** `target_candidates[]` routinely exceeds this (a repo with several
  deploy branches can produce 5). Take the **top 3** — the script has already ranked them — and let the
  auto-added "Other" absorb the rest, including any custom branch the user types.
- **Max 4 questions per call.** This is exactly why *delete source branch* is **not** here; it
  lives on Stage 4's confirmation card.

Never author an "Other" option — `AskUserQuestion` adds it automatically.

PR type meanings, for the option descriptions:

- **Complete** — this PR implements the entire feature.
- **Revision** — the feature was already merged, but there was a bug or something missed; this PR
  fixes it.
- **Partial Implementation** — this PR implements only part of the feature; more PRs will follow.
- **Multi-Implementation** — this PR implements several work items at once.

### Target is a `Deployment/*` branch, never `main`

In these repos `main` is **production** and work branches are cut from it, so `main` is a valid
*source* but not a valid PR target. The script already ranks `Deployment/*` first; keep those in
question 1's top 3 and don't let `main` take a slot. Which deployment branch varies by repo
(commonly `Deployment/alpha` or `Deployment/Development`) — that's exactly why question 1 asks.

### Branch names no longer carry the work-item ID

The current convention is `feature/<desc>` for a PBI and `fix/<desc>` for a PF — **description
only, no ID**. So `detected_work_item_id` comes back `null` on the happy path: question 3 has no
pre-filled answer and the user supplies the ID. Older branches (`feature/PBI000000`, `dev/000000`)
still exist, so when the script *does* return an ID, confirm it as before.

**`commit_subjects[]` are suggestions, never authoritative.** Commit messages in these repos often
tag **sub-tasks** rather than the PR's PBI, so IDs scraped from them are frequently wrong for
`workItems`. Only extract `\d{6}` from them on the two rare paths below, and only to populate a
confirm-me list. When both sources disagree, **the branch name wins.**

### Follow-up prompts

- **PR type = Multi-Implementation** → one extra `AskUserQuestion`: a `multiSelect` of IDs
  extracted from `commit_subjects[]` (ranked by occurrence count, capped at 4 options), framed as
  suggestions to confirm. No extra git call — the subjects are already in hand.
- **`detected_work_item_id` is `null`** → now the normal case (see the branch-naming note above).
  Don't spend a second stop on it: the script's output is already in hand before Step 2, so put the
  commit-scanned suggestions straight into question 3's options and let "Other" take a typed ID.

## Step 3 — Repo lookup + work-item fetch (one message, two calls)

These are independent. Issue them **together**:

**a. Resolve the repository UUID.** `repo_repository` with `action: "get"`, `project` =
`repo.ado_project`, `repositoryNameOrId` = `repo.ado_repo`. Record the returned id as
`repo.repository_id`. This doubles as the workflow's auth/liveness check — a connection or auth
failure here is a **Halt** (see SKILL.md).

**b. Fetch the work item(s).** Strategy depends on the **final ID count**, not the PR-type answer —
a Multi-Implementation PR that resolved to one ID still takes the cheap path.

**Never hard-code a `fields=[...]` allowlist for a single-item fetch** — it silently drops custom
fields you didn't anticipate (`Custom.TechnicalSpecifications`, repro steps, acceptance criteria).

#### One ID → fetch broad, denylist on read

Fetch with `wit_work_item` (`action: "get"`, `expand: "All"` — **the enum is capitalized**;
lowercase `"all"` fails validation), then when **recording** to the state file keep every
field **except** this known-noise set (drop these, keep everything else — including any `Custom.*` /
`Microsoft.VSTS.*` field you didn't expect):

- Identity blobs: `System.AssignedTo`, `System.CreatedBy`, `System.ChangedBy`,
  `System.AuthorizedAs`, `Microsoft.VSTS.Common.ActivatedBy`
- Board extension markers: everything matching `WEF_*`
- Bookkeeping: `System.*Date`, `System.Watermark`, `System.PersonId`, `System.NodeName`,
  `System.AreaId`, `System.AreaLevel*`, `System.IterationId`, `System.IterationLevel*`,
  `System.Rev`, `System.CommentCount`, `*.BacklogPriority`, `*.StateChangeDate`, and `_links`

Whatever survives is signal. This can't drop a custom field you kept by default; the only cost is
one broad response in context, which is bounded and cheap for a single work item.

#### Two or more IDs → discover, then narrow-fetch

Fetching many fat payloads adds up, so minimize tokens instead:

1. Call `wit_work_item` with `action: "get_type"` (per distinct work-item type, passing
   `workItemType`) to enumerate every field's reference
   name, including custom ones.
2. Build a dynamic `fields` list: the always-useful System fields
   (`System.Title`, `System.Description`, `System.WorkItemType`, `System.State`, `System.Parent`)
   **plus** any field whose reference name is `Custom.*` or whose name contains
   `spec` / `repro` / `steps` / `acceptance` / `criteria` (case-insensitive).
3. Batch-fetch with that `fields` list via `wit_work_item` (`action: "get_batch"`, `ids: [...]`).

Narrow responses, custom fields still preserved.

#### For every work item, regardless of strategy

- **Description is the primary field** — the main source of what to implement. Always record it.
- Determine the **type** (PBI vs PF) from the type field. Supplementary fields to surface if
  present (pointers, not hard requirements):
  - **PBI (feature)** → `Custom.TechnicalSpecifications` (or similarly-named spec field).
  - **PF (bug)** → a repro-steps-like field (e.g. `Microsoft.VSTS.TCM.ReproSteps`, or any field
    whose name contains "repro" / "steps"). The name varies — match, don't assume.

Record `title`, `description`, and whichever supplementary fields were found for each work item
(`technical_specifications` / `repro_steps`, `null` when absent).

## Step 4 — Deployment gate (inline, no tool call)

Compute both from `repo.target_branch` with plain regex — **no script, no round-trip**:

- `is_deployment_target` — does it match `^deployment/` (case-insensitive, after stripping any
  `origin/` / `refs/heads/` prefix)?
- `target_env` — the segment after `Deployment/` (e.g. `Deployment/Alpha` → `Alpha`).

## Before moving on

Write the state file once for this whole stage — `repo` (`root`, `ado_org`, `ado_project`,
`ado_repo`, `repository_id`, `target_branch`), `branch`, `pr_type`, `work_items[]`,
`pr_template`, and the auto-complete answer — **bundled into the same message as Stage 1b's first
call**. Then echo a one-line summary to the user as a supervision checkpoint (not the full state —
it's long).
