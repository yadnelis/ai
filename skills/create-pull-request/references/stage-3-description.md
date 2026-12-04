# Stage 3 — PR description

Prerequisite: Stage 2 done (`stage_2.report` in the state file).

## 3.1 — Get the template

**Already in hand — no file read, no turn.** The Stage 1a script emitted the template *content* as
`pr_template`, and its origin as `pr_template_source` (`"repo"` or `"fallback"`). Use those and
record `stage_3.template_source` from the latter.

(The script prefers `<repo.root>/.azuredevops/pull_request_template.md` and falls back to the
bundled [../assets/fallback_pr_template.md](../assets/fallback_pr_template.md).)

## 3.2 — Fill the template

Sections depend on the template — fill only the sections that exist. Use `stage_2.report` as
the source of truth for what changed.

### Writing the Summary

The summary is a **high-level explanation of the code changes**: what the PR changes in the code
and how, so a reviewer knows what to expect before opening the diff. That is its whole job.

**The work item is linked to the PR — don't restate it.** The acceptance criteria, repro steps and
expected behavior already live there, and the reviewer can open it. Copying them into the
description is the most common way this stage goes wrong. So leave out:

- Acceptance criteria rewritten as bullets ("Filed returns: Amend shows… / Unfiled returns: Amend
  isn't there…").
- Before/after narration of the bug ("Before, it was disabled in the command bar and enabled in the
  menu, where clicking it showed an error").
- Behavior the PR doesn't change ("With several returns selected, it still doesn't show"). If no
  line of the diff produces it, it isn't a change. When the change adds a condition, describe only
  the side whose behavior changed, never the side that keeps working as before, even though the
  diff touches its lines: hiding an action on some returns means "hidden on X", not also "still
  shows on Y".
- The work item's reasoning paraphrased at length. One short clause of why is the most it gets, and
  only when the code change makes no sense without it.

**Do not list the changes file by file either.** The reviewer has the diff for that. Group the
changes by what they do, and say only what the reader needs. Most summaries are one or two
sentences plus two to four bullets.

**Talk about the code at a high level.** Describe the approach: where the logic now lives, what
was removed or replaced, which surfaces pick up the change. Naming a component, hook, endpoint or
service is fine when it makes the explanation clearer; dumping identifiers in backticks, method
signatures, or line-level detail is not.

- ❌ "Added `canDownloadTrialBalance(row) ? [...] : []` in `useTaxReturnsRowActions.ts`,
  `useTaxReturnsSelectionActions.ts` and `useTaxReturnDetailsActions.ts`; removed
  `grid.toast.trialBalanceIneligible` from `en/taxReturns.json` and `es/taxReturns.json`."
  (file by file)
- ❌ "Corporate returns: Download trial balance shows in the command bar, the row menu and the
  details overlay. Individual, CRIM and VOB returns: the action isn't there at all."
  (restates the acceptance criteria, and the corporate half is behavior that didn't change: the
  action already showed on corporate returns)
- ✅ "The grid's command bar, row menu and the details overlay now only add Download trial balance
  for returns that pass the existing eligibility check, instead of disabling it or rejecting the
  click. The click-time error toast and its strings are gone."

**What to cover:**

1. **The code changes and the approach**, grouped by what they do. This is the core.
2. **What it deliberately does not cover**, when the work item is one of several splitting a
   larger effort — name the work item that picks it up ("Notifications come in 123460").
3. **What is surprising after merge**, if anything — "nothing calls this yet", "the old endpoint
   stays until X". Skip it when there is nothing unexpected.

**Reasons come from the work item only.** Use the grounded reasons in `stage_2.report`, sparingly.
Where it says `(not specified)`, state what changed and write no reason — never invent one.

**Verify against the diff before presenting.** Every bullet must correspond to a change in the
Stage 2 `name_status` list. Never carry a change over from a commit message without confirming it
survived into the net diff — work that was reverted, folded into another file, or already present
in the target branch would otherwise show up as something the PR doesn't contain. The same goes
for the work item: an acceptance criterion the code already met before this PR is not a change.

**Plain, concrete wording.** Prefer specific verbs — Fixed, Added, Removed, Moved, Replaced,
Renamed — over marketing phrasing like "streamlined", "enhanced experience", "better UX".
**Never use the word "flow".**

#### Other Changes

Directly below the summary, add an **`## Other Changes`** section for changes that **aren't related
to the work item / main topic** — a drive-by fix, a cleanup, a dependency bump, an unrelated config
change. Judge relatedness against the work item from Stage 1a: if the change isn't needed to deliver
it, it goes here.

Same style as the summary, one line per change.

- Mention only changes a reviewer would want to know about. Mechanical fallout of the main change
  (generated files, resource strings, DI registration, test files) is **not** an "other change" —
  leave it out entirely.
- **If there are no unrelated changes, omit the section.** Don't write "None".

#### Examples

Backend (template with `## Summary`):

```
## Summary

The Filings Report endpoint now checks for filed returns before it queues the background job, and
returns right away when there are none.

- The response carries a flag saying whether any filed returns were found, plus the job's id and
  status when one was started.
- Report job failures are logged to Elmah through the standard logger.

## Other Changes

- Removed a setting that nothing was using anymore.
```

Frontend (template with `## Description`), the matching UI PR for the same work item:

```
## Description

The Filings Report download reads the new "no filed returns" flag from the endpoint and stops
polling when it's set, showing a warning toast instead.

- Regenerated the API client for the new response shape.
- Added the toast message in English and Spanish.
```

What makes them work:

- The first sentence says what the code now does differently, not what the user story asked for.
- Bullets cover the supporting changes a reviewer will see in the diff, grouped, not per file.
- Nothing in them repeats the acceptance criteria, and nothing describes behavior that didn't
  change.

### Template meta-instructions

Parenthetical notes in the template are **instructions to you**, not content. Follow them and
**strip the parenthetical from the output**:

- "(Only include this section for c# projects)" → include the section only if the Stage 2 diff
  touches `.cs` / `.csproj` files; otherwise omit it entirely.
- "(Include things like figma links. Work-item is not necessary)" → add known external links
  (e.g. a figma link from the work item). Do **not** add the work-item link. If none are known,
  leave the example line or remove it.

### Checklists

Check only the boxes that apply, judged from the Stage 2 diff.

**Checkbox sections get checkboxes and nothing else.** Don't add notes, explanations, sub-bullets,
or commentary under or beside a box, and don't reword the box labels. The only text this skill
adds is the `(checked by agent)` marker on Manual testing, below. Anything else is the user's call
to ask for.

- _Includes migrations_ → refers specifically to **Entity Framework Core migrations**. Check it
  only if the diff adds a **new migration file** (e.g. a `*_<Name>.cs` migration class under a
  `Migrations/` folder). **Do not** use the `*ModelSnapshot.cs` file to decide — empty migrations
  are sometimes added to run custom scripts, and the snapshot can change without a real migration.
- _App Settings Changed_ → check if `appsettings*.json` changed.
- _Unit / Integration tests added/updated_ → check if the corresponding test files changed.
- **Testing section:** always check **Manual testing** and append **`(checked by agent)`** next
  to it.

### Special sections

- **Screenshots** (if present): leave a placeholder line for the user to fill during review —
  the agent cannot produce screenshots. e.g. `_(add screenshots if applicable)_`.
- **Reviewer checklist** (e.g. "Checklist (high-signal review points)"): leave every box
  **empty/unchecked** — that's for the reviewer, not the author.

## 3.3 — Save

**Always** write the filled description to `pr-description.md` in the **session scratchpad
directory** and record its path as `stage_3.description_path`.

**Do not ask for approval here.** Approval happens once, on Stage 4's confirmation card, which
shows the description inline *and* gives this path — so the user can approve in one stop or bail out
to edit the file. Bundle the state write into the same message as Stage 4's first call and go
straight to Stage 4.
