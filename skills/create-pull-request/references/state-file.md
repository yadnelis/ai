# State file

The workflow persists gathered info and decisions to a single JSON file so they survive context
compaction and the user can inspect/correct them while supervising.

## Location & name

- Write it in the **session scratchpad directory** (Claude Code injects this path into the
  system prompt each session). This keeps it out of the target repo.
- Filename: `pr-state.json`.

## Format

JSON — machine-parseable across stages, and easy to echo back to the user for supervision.

## Schema (grows as later stages are added)

```json
{
  "repo": {
    "root": "C:/.../repo",
    "ado_org": "contoso",
    "ado_project": "MyProject",
    "ado_repo": "MyRepo",
    "repository_id": "<uuid>",
    "target_branch": "main"
  },
  "pr_type": "Complete | Revision | Partial Implementation | Multi-Implementation | Other",
  "branch": "feature/PBI123456",
  "work_items": [
    {
      "id": "123456",
      "type": "PBI | PF",
      "title": "...",
      "description": "...",
      "technical_specifications": "... | null",
      "repro_steps": "... | null"
    }
  ],
  "pr_subtask": [
    { "id": "123459", "title": "PR to Alpha", "env": "Alpha", "parent_id": "123456",
      "state": "To Do", "advanced": false }
  ],
  "completed_subtasks": [
    { "id": "123457", "title": "Add background job setup", "hours": "3" }
  ],
  "stage_2": {
    "diff_base": "origin/main",
    "stashed": "pr-skill-working-tree | null",
    "report": "Changes:\n- ...\nWhy:\n- ..."
  },
  "stage_3": {
    "template_source": "repo | fallback",
    "description_path": "<scratchpad>/pr-description.md",
    "approved": false
  },
  "stage_4": {
    "pr_id": 0,
    "pr_url": "https://dev.azure.com/.../pullrequest/0",
    "is_draft": false,
    "title": "123456 - ...",
    "created": false,
    "opened": false,
    "completion": {
      "auto_complete": false,
      "delete_source_branch": false,
      "transition_work_items": true
    }
  }
}
```

- `description` is the primary field per work item; `technical_specifications` (PBI) and
  `repro_steps` (PF) are supplementary and `null` when absent.

## Rules

- **Initialize** it at the end of Stage 1a — there is no longer a Stage 0 to write `stage_0`.
- **Write at stage boundaries only**, not per sub-step. Each write is a round-trip, and per-sub-step
  granularity isn't worth one. Compaction insurance is preserved either way.
- **Bundle the write into the same message as the next stage's first independent call** — a `Write`
  plus an unrelated tool call is one turn, not two.
- **On re-entry**, read `pr-state.json` first. If it already holds settled decisions, don't
  re-ask the user — resume from where the state indicates.
- Treat the file as the source of truth for what has been gathered and decided so far.
- `stage_5` is gone: opening the PR in the browser is now Stage 4's closing step, recorded as
  `stage_4.opened`.
