# Stage 2 — Differences

Prerequisite: Stages 1a and 1b done (repo info + work item(s) in the state file).

Purpose: gather **what** changed — factually, from the diff. **Never guess *why*.** Do not
invent rationales (e.g. "added X to improve readability" when that wasn't the actual reason).
This stage gathers information for the next stage; it is not the final result.

## 2.1 — Gather the diff (one script call)

Run the diff script from the repo working directory, passing the target branch (from
`repo.target_branch`, without the `origin/` prefix) and the session scratchpad directory:

```powershell
& "<skill>/scripts/stage-2-diff.ps1" -TargetBranch "<repo.target_branch>" -OutDir "<scratchpad>"
```

(`<skill>` is this skill's base directory.) It pulls the current branch (tolerating
no-tracking-upstream and never-pushed branches — it never sets an upstream or pushes), then diffs
against `origin/<repo.target_branch>` using the merge-base (three-dot) form that a PR shows. It
emits one JSON object:

| field | use |
| --- | --- |
| `diff_base` | → `stage_2.diff_base` (e.g. `origin/Deployment/alpha`) |
| `pull_note` | what the update did (informational) |
| `ahead` / `behind` | commit counts vs `origin/<branch>` — `behind > 0` means the script fast-forwarded |
| `stat` | `git diff --stat` output |
| `name_status` | `git diff --name-status` output |
| `files[]` | **per-file `added` / `removed` / `path`** — decide what to read from this |
| `diff_path` | full diff written to `<scratchpad>/pr-diff.txt` |
| `diff_lines` | line count of the full diff |

### Read selectively — never read the whole diff by default

`files[]` gives you per-file line counts *before* you load anything, so use it to skip files that
say anything useful in the description. **Never read these** — they're mechanical fallout of other
changes, and they are frequently the largest entries in the diff:

- Generated files — `*.Designer.cs`, `*ModelSnapshot.cs`
- Resource strings — `*.resx`
- Lock/package noise — `*.lock.json`, `packages.lock.json`

Read the rest from `diff_path` — whole when the remaining total is small, otherwise file by file,
largest-signal first. Time-to-first-token scales with prompt size, so this is the difference the
user actually feels on a big PR.

Note in the report (not to the user) any file you skipped, so Stage 3 can't silently omit something
surprising.

### If the script throws "DIVERGED" — do not work around it

The script **refuses to pull** when local and `origin/<branch>` have diverged (both `ahead` and
`behind` are non-zero). This is almost always because the user rebased. **Never** substitute a plain
`git pull`, `git merge`, or a re-run with the guard bypassed: a merge would resurrect the very
commits the rebase removed, silently putting reverted work back into the PR.

Instead, **stop and tell the user** they have a diverged branch and that it needs
`git push --force-with-lease origin <branch>` (their call — force-pushing rewrites the remote
branch, so do not run it yourself). Re-run the script once they've pushed.

Corollary: if a rebase happens **mid-workflow**, re-verify the diff before continuing. The file list
and the description may both be stale.

**Dirty working tree (fallback).** The user often leaves config edits in the working tree; do not
commit or revert them. The script does not stash. **Only if** a dirty tree blocks the pull/diff
(the script errors), stash and re-run:
```powershell
git stash push -u -m pr-skill-working-tree
```
Then **leave it stashed** (do NOT pop); tell the user it's under `pr-skill-working-tree` to
`git stash pop` later. Record `stage_2.stashed` accordingly (`"pr-skill-working-tree"` or `null`).

## 2.2 — Distilled change report (kept for the next stage)

From the diff, produce a report in this shape:

```
Changes:
- Replaced bulky code with IXService
- Moved X logic to IXService
- IXService handles doing Y for T
Why:
- <grounded reason, or "(not specified)">
```

- **`Changes:`** — the factual "what changed", grouped semantically from the diff. No intent,
  no speculation about motivation.
  - **Source it from the diff only — never from commit messages or branch history.** A commit
    message describes what a commit intended at the time; the net diff against the target branch
    is what the PR actually contains. Work that was later reverted, folded into another file, or
    already present in the target will appear in the log but not in the diff. Every entry must
    trace to a file in `name_status`.
- **`Why:`** — derived **strictly from the Stage 1a work-item context** (title / description /
  type). If a change's reason is not derivable from the work item, write `(not specified)`.
  **Never fabricate a reason, and do not prompt the user for it.**

Do **not** display this report to the user (it can be long). Persist it to the state file as
`stage_2.report` so it survives context compaction into later stages.
