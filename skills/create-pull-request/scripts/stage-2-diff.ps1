<#
.SYNOPSIS
  Stage 2 git plumbing, collapsed into one call.

.DESCRIPTION
  Brings the current branch up to date SAFELY (fetch, then fast-forward only — never a merge, and
  it refuses outright on a diverged branch), then diffs against origin/<TargetBranch> using the
  merge-base (three-dot) form that a PR shows.
  Prints --stat and --name-status inline (small) and writes the full diff to a file so huge
  diffs never flood context — read that file whole for normal PRs, or selectively for large ones.

  Run from the repo working directory (the tool's cwd). Does NOT stash: if the pull/diff is
  blocked by a dirty working tree, the agent handles stashing per Stage 2 guidance.

.PARAMETER TargetBranch
  Target branch WITHOUT the origin/ prefix (e.g. "Deployment/alpha"). From repo.target_branch.

.PARAMETER OutDir
  Directory to write the full diff into (the session scratchpad directory).

.OUTPUTS
  JSON: diff_base, pull_note, stat, name_status, files[], diff_path, diff_lines

  files[] carries PER-FILE added/removed counts so the agent can decide what to read WITHOUT
  reading it. Generated and plumbing files (*.Designer.cs, *.resx, *ModelSnapshot.cs) never earn a
  bullet in the description, so they should never be loaded into context — and they are often the
  largest entries in the diff.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $TargetBranch,
    [Parameter(Mandatory)] [string] $OutDir
)

$ErrorActionPreference = 'Stop'

$branch = git rev-parse --abbrev-ref HEAD

# Refresh remote refs WITHOUT merging anything.
git fetch origin --quiet

$originHasBranch = [bool](git ls-remote --heads origin $branch)
$ahead = 0
$behind = 0

if ($originHasBranch) {
    $ahead  = [int](git rev-list --count "origin/$branch..HEAD")
    $behind = [int](git rev-list --count "HEAD..origin/$branch")

    if ($ahead -gt 0 -and $behind -gt 0) {
        # DIVERGED -> refuse. This guard exists because the previous version ran a plain
        # `git pull` here, which after an interactive rebase would MERGE origin's pre-rebase
        # commits back in and silently resurrect work the rebase had removed. Never pull on
        # a diverged branch.
        throw ("Local '$branch' and 'origin/$branch' have DIVERGED (ahead $ahead, behind $behind). " +
               "Refusing to pull: a merge here would resurrect commits that a rebase rewrote. " +
               "If you just rebased, push with 'git push --force-with-lease origin $branch', " +
               "then re-run this script.")
    }

    if ($behind -gt 0) {
        # --ff-only, never a merge: fails loudly instead of inventing a merge commit.
        git pull --ff-only --quiet
        if ($LASTEXITCODE -ne 0) {
            throw "git pull --ff-only failed for '$branch'. Resolve manually, then re-run."
        }
        $pullNote = "fast-forwarded $behind commit(s) from origin/$branch"
    } else {
        $pullNote = "already current with origin/$branch (ahead $ahead, behind 0)"
    }
} else {
    $pullNote = 'no origin branch; skipped pull (local is latest)'
}

$base = "origin/$TargetBranch"

$stat  = (git diff --stat        "$base...HEAD" | Out-String).TrimEnd()
$names = (git diff --name-status "$base...HEAD" | Out-String).TrimEnd()

# Per-file added/removed counts. --numstat prints "<added>\t<removed>\t<path>"; binary files
# report "-" for both, which we surface as null so they're obviously not worth reading.
$files = @(
    git diff --numstat "$base...HEAD" | ForEach-Object {
        $parts = $_ -split "`t", 3
        if ($parts.Count -eq 3) {
            [pscustomobject]@{
                added   = if ($parts[0] -eq '-') { $null } else { [int]$parts[0] }
                removed = if ($parts[1] -eq '-') { $null } else { [int]$parts[1] }
                path    = $parts[2]
            }
        }
    }
)

if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Force -Path $OutDir | Out-Null }
$diffPath = Join-Path $OutDir 'pr-diff.txt'
git diff "$base...HEAD" | Out-File -FilePath $diffPath -Encoding utf8
$diffLines = (Get-Content $diffPath | Measure-Object -Line).Lines

[pscustomobject]@{
    diff_base   = $base
    pull_note   = $pullNote
    ahead       = $ahead
    behind      = $behind
    stat        = $stat
    name_status = $names
    files       = @($files)
    diff_path   = $diffPath
    diff_lines  = $diffLines
} | ConvertTo-Json -Depth 4
