<#
.SYNOPSIS
  Stage 1a git plumbing, collapsed into one call.

.DESCRIPTION
  Emits a single JSON object with everything Stage 1a needs from git and from disk, and performs
  the fail-early source-branch push. Run from the repo working directory (the tool's cwd).

  Everything here is pure computation deliberately moved OUT of the model: branch-name work-item
  detection, target-candidate ranking, and PR-template lookup were all costing inference turns.

  Does NOT do the interactive prompt or the ADO MCP repository_id lookup — one needs the user and
  the other must go through the ADO MCP.

.OUTPUTS
  JSON:
    root                  - repo top-level path
    ado_org/ado_project/ado_repo - parsed from the origin remote (null if not an ADO HTTPS URL)
    source_branch         - current branch (HEAD)
    target_candidates[]   - RANKED suggested targets (Deployment/* first, then main, then sprint/*)
    detected_work_item_id - \d{6} from the branch name; null on zero or 2+ matches
    commit_subjects[]     - branch commit subjects vs the top-ranked candidate (max 30)
    pr_template           - PR template CONTENT (repo template, else bundled fallback)
    pr_template_source    - "repo" | "fallback"
    origin_branch_existed - was origin/<source_branch> present before this run
    pushed                - did we push the source branch during the pre-flight
    unpushed_after        - unpushed commit count after the pre-flight (0 when in sync)
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$root = git rev-parse --show-toplevel

# Parse org/project/repo from the origin remote URL.
# ADO HTTPS: https://<user>@dev.azure.com/<org>/<project>/_git/<repo>
$origin = git remote get-url origin
$org = $project = $repo = $null
if ($origin -match 'dev\.azure\.com/([^/]+)/([^/]+)/_git/([^/]+?)(\.git)?/?$') {
    $org     = [Uri]::UnescapeDataString($Matches[1])   # URL-decode (%20 -> space)
    $project = [Uri]::UnescapeDataString($Matches[2])
    $repo    = [Uri]::UnescapeDataString($Matches[3])
}

$branch = git rev-parse --abbrev-ref HEAD

# Refresh remote-tracking refs before listing / diffing.
git fetch --all --quiet

# Candidate target branches: strip origin/ prefix and the HEAD alias line, then filter.
$remotes = git branch -r |
    ForEach-Object { $_.Trim() } |
    Where-Object { $_ -and $_ -notmatch '->' } |
    ForEach-Object { $_ -replace '^origin/', '' }

# RANKED so the top 3 are the useful ones — AskUserQuestion allows only 4 options per question,
# so anything past the top 3 is only reachable via the auto-added "Other".
$candidates = @()
# 1. Deployment/* — the usual target for feature work.
$candidates += $remotes | Where-Object { $_ -match '^Deployment/' } | Sort-Object
# 2. main / <something>/main, EXCLUDING work-branch prefixes. Without this exclusion, branches
#    like 'feature/main' and 'fix/main' pollute the list (both show up in real repos) and crowd
#    out real deploy targets.
$candidates += $remotes | Where-Object {
    ($_ -eq 'main' -or $_ -match '/main$') -and $_ -notmatch '^(feature|fix|bugfix|hotfix)/'
}
# 3. The latest sprint/* only.
$latestSprint = $remotes | Where-Object { $_ -match '^sprint/' } | Sort-Object -Descending | Select-Object -First 1
if ($latestSprint) { $candidates += $latestSprint }
$candidates = @($candidates | Select-Object -Unique)

# Work-item id from the BRANCH NAME — the primary and preferred source.
# Covers feature/PBI000000 and dev/000000. Null on zero or 2+ matches (ambiguous -> ask the user).
$idMatches = @([regex]::Matches($branch, '\d{6}') | ForEach-Object { $_.Value } | Select-Object -Unique)
$detectedId = if ($idMatches.Count -eq 1) { $idMatches[0] } else { $null }

# Commit subjects, for the RARE paths only (Multi-Implementation, or no id in the branch name).
# SUGGESTIONS ONLY: commit messages here often tag sub-tasks rather than the PR's PBI, so ids
# scraped from them are frequently wrong for the PR's workItems. The branch name always wins.
$commitSubjects = @()
if ($candidates.Count -gt 0) {
    $topBase = "origin/$($candidates[0])"
    try {
        $commitSubjects = @(git log --format='%s' "$topBase..HEAD" 2>$null | Select-Object -First 30)
    } catch {
        $commitSubjects = @()
    }
}

# PR template CONTENT, so Stage 3 doesn't spend a Read (and a turn) locating it.
#
# Use [IO.File]::ReadAllText, NOT Get-Content -Raw. Get-Content decorates its output with provider
# note properties (PSPath, PSDrive, ReadCount, ...), and PowerShell 5.1's ConvertTo-Json then
# serializes the string as an OBJECT ({"value": "...", ...}) instead of a bare string — this file's
# 742 chars ballooned to 451 KB of JSON and deserialized to a non-string. ReadAllText returns a
# plain .NET string with no ETS decoration.
$repoTemplate     = Join-Path $root '.azuredevops/pull_request_template.md'
$fallbackTemplate = Join-Path $PSScriptRoot '../assets/fallback_pr_template.md'
if (Test-Path $repoTemplate) {
    $prTemplate       = [IO.File]::ReadAllText($repoTemplate)
    $prTemplateSource = 'repo'
} else {
    $prTemplate       = [IO.File]::ReadAllText((Resolve-Path $fallbackTemplate))
    $prTemplateSource = 'fallback'
}

# Fail-early pre-flight: ensure the source branch is on origin and current.
$originExists = [bool](git ls-remote --heads origin $branch)
$pushed = $false
if (-not $originExists) {
    git push -u origin $branch --quiet
    $pushed = $true
    $unpushed = 0
} else {
    $unpushed = [int](git rev-list --count "origin/$branch..HEAD")
    if ($unpushed -gt 0) {
        git push origin $branch --quiet
        $pushed = $true
        $unpushed = 0
    }
}

[pscustomobject]@{
    root                  = $root
    ado_org               = $org
    ado_project           = $project
    ado_repo              = $repo
    source_branch         = $branch
    target_candidates     = @($candidates)
    detected_work_item_id = $detectedId
    commit_subjects       = @($commitSubjects)
    pr_template           = $prTemplate
    pr_template_source    = $prTemplateSource
    origin_branch_existed = $originExists
    pushed                = $pushed
    unpushed_after        = $unpushed
} | ConvertTo-Json -Depth 4
