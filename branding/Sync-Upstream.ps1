<#
.SYNOPSIS
    Prepare the merge of a new upstream Safe Exam Browser release into the branded branch
    and open a pull request for human review. Never pushes to the branded branch itself.

.DESCRIPTION
    1. Finds upstream's latest release that is neither a pre-release nor a draft.
    2. Does nothing if that release is already merged, or already proposed.
    3. Branches from the branded branch and merges the release.

       The merge is done on re-branded copies of the upstream trees: Rebrand.ps1 is run on
       the release and on the merge base first, so the three sides differ only by real
       changes. Branding therefore never causes a conflict and neither side is discarded.

    4. Re-applies the rebrand and runs "Rebrand.ps1 -Check". A stale result FAILS the run
       and nothing is pushed.
    5. Pushes the work branch and opens a pull request. If real conflicts remain, the files
       are committed with their conflict markers and the pull request is opened as a draft
       that lists them.

.PARAMETER Tag
    Merge this upstream release tag instead of the latest one. It must still be a published,
    non-pre-release release.

.PARAMETER Base
    The branded branch to merge into. Default: branding/examina.

.PARAMETER Upstream
    owner/name of the upstream repository.

.PARAMETER Reviewer
    GitHub login to request a review from (optional).

.PARAMETER NoPush
    Do everything locally, but do not push and do not open a pull request. For testing.

.EXAMPLE
    pwsh ./branding/Sync-Upstream.ps1 -NoPush
#>
param(
    [string]$Tag,
    [string]$Base = 'branding/examina',
    [string]$Upstream = 'SafeExamBrowser/seb-win-refactoring',
    [string]$Reviewer,
    [switch]$NoPush
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
Set-Location $repo

function Invoke-Git {
    $out = & git @args
    if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' ') failed with exit code $LASTEXITCODE" }
    return $out
}

function Write-Result([string]$name, [string]$value) {
    Write-Host "$name=$value"
    if ($env:GITHUB_OUTPUT) { Add-Content -Path $env:GITHUB_OUTPUT -Value "$name=$value" -Encoding utf8 }
}

function Invoke-Rebrand([string]$root, [switch]$Check) {
    # Windows PowerShell and PowerShell 7 are both fine; use whichever is running this script.
    $shell = (Get-Process -Id $PID).Path
    $script = Join-Path $root 'branding\Rebrand.ps1'
    if ($Check) { & $shell -NoProfile -ExecutionPolicy Bypass -File $script -Check | Out-Host }
    else        { & $shell -NoProfile -ExecutionPolicy Bypass -File $script | Out-Host }
    return $LASTEXITCODE
}

# Commit a re-branded copy of an upstream commit and return the new commit id.
function New-BrandedCopy([string]$commit, [string]$rebrandScript, [string]$workRoot) {
    $dir = Join-Path $workRoot ("tree-" + $commit.Substring(0, 12))
    Invoke-Git worktree add --quiet --detach $dir $commit | Out-Null
    try {
        $branding = Join-Path $dir 'branding'
        $hadBranding = Test-Path $branding
        if (-not $hadBranding) { New-Item -ItemType Directory -Path $branding | Out-Null }
        $target = Join-Path $branding 'Rebrand.ps1'
        $hadScript = Test-Path $target
        if ($hadScript) { $backup = [System.IO.File]::ReadAllBytes($target) }
        Copy-Item $rebrandScript $target -Force

        if ((Invoke-Rebrand $dir) -ne 0) { throw "Rebrand.ps1 failed on $commit" }

        # Leave no trace of the helper script in the branded copy.
        if ($hadScript) { [System.IO.File]::WriteAllBytes($target, $backup) } else { Remove-Item $target -Force }
        if (-not $hadBranding) { Remove-Item $branding -Recurse -Force }

        Push-Location $dir
        try {
            Invoke-Git add -A | Out-Null
            $tree = Invoke-Git write-tree
            return (Invoke-Git commit-tree $tree -p $commit -m "Re-branded copy of $commit")
        }
        finally { Pop-Location }
    }
    finally {
        Invoke-Git worktree remove --force $dir | Out-Null
    }
}

# ---- 1) Which release? ------------------------------------------------------
$endpoint = if ($Tag) { "repos/$Upstream/releases/tags/$Tag" } else { "repos/$Upstream/releases/latest" }
$json = & gh api $endpoint
if ($LASTEXITCODE -ne 0) { throw "Could not read the upstream release ($endpoint)." }
$release = ($json -join "`n") | ConvertFrom-Json
if ($release.draft -or $release.prerelease) {
    Write-Host "Upstream release '$($release.tag_name)' is a draft or pre-release - nothing to do."
    Write-Result 'status' 'none'
    exit 0
}
$Tag = $release.tag_name
if ($Tag -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$') { throw "Unexpected upstream tag name '$Tag'." }
Write-Host "Latest upstream stable release: $Tag ($($release.published_at))"

# ---- 2) Already merged or already proposed? -----------------------------------
Invoke-Git fetch --quiet --no-tags "https://github.com/$Upstream.git" "refs/tags/$Tag" | Out-Null
$upstreamCommit = Invoke-Git rev-parse 'FETCH_HEAD^{commit}'
Invoke-Git fetch --quiet --no-tags origin "+refs/heads/${Base}:refs/remotes/origin/$Base" | Out-Null
$baseCommit = Invoke-Git rev-parse "refs/remotes/origin/$Base"

& git merge-base --is-ancestor $upstreamCommit $baseCommit
if ($LASTEXITCODE -eq 0) {
    Write-Host "$Tag is already merged into $Base - nothing to do."
    Write-Result 'status' 'none'
    exit 0
}

$branch = "upstream/$Tag"
if (-not $NoPush) {
    $existing = & git ls-remote --heads origin $branch
    if ($LASTEXITCODE -ne 0) { throw 'Could not list remote branches.' }
    $pulls = & gh pr list --head $branch --state all --json number --jq 'length'
    if ($LASTEXITCODE -ne 0) { throw 'Could not list pull requests.' }
    if ($existing -or ([int]$pulls -gt 0)) {
        Write-Host "$Tag has already been proposed (branch or pull request '$branch' exists) - nothing to do."
        Write-Result 'status' 'none'
        exit 0
    }
}

# ---- 3) Merge on re-branded copies ---------------------------------------------
if (Invoke-Git status --porcelain) { throw 'The working tree is not clean.' }
Invoke-Git checkout --quiet -B $branch $baseCommit | Out-Null

$mergeBase = @(Invoke-Git merge-base $baseCommit $upstreamCommit)[0]
$workRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("examina-sync-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $workRoot | Out-Null
# Use one fixed copy of the script for both sides, taken from the branded branch.
$rebrandScript = Join-Path $workRoot 'Rebrand.ps1'
Copy-Item (Join-Path $repo 'branding\Rebrand.ps1') $rebrandScript
try {
    Write-Host "Re-branding merge base $($mergeBase.Substring(0, 9)) and release $($upstreamCommit.Substring(0, 9))..."
    $brandedBase    = New-BrandedCopy $mergeBase $rebrandScript $workRoot
    $brandedRelease = New-BrandedCopy $upstreamCommit $rebrandScript $workRoot
}
finally {
    Remove-Item $workRoot -Recurse -Force -ErrorAction SilentlyContinue
}

$merge = @(& git merge-tree --write-tree --name-only "--merge-base=$brandedBase" $baseCommit $brandedRelease)
$mergeExit = $LASTEXITCODE
if ($mergeExit -ne 0 -and $mergeExit -ne 1) { throw "git merge-tree failed with exit code $mergeExit" }
$tree = $merge[0]
$conflicts = @()
if ($mergeExit -eq 1) {
    foreach ($line in ($merge | Select-Object -Skip 1)) { if ($line -eq '') { break }; $conflicts += $line }
    $conflicts = @($conflicts | Sort-Object -Unique)
}

$subject = "Merge upstream release $Tag into $Base"
if ($conflicts.Count -gt 0) { $subject += " (unresolved conflicts)" }
$mergeCommit = Invoke-Git commit-tree $tree -p $baseCommit -p $upstreamCommit -m $subject
Invoke-Git reset --quiet --hard $mergeCommit | Out-Null

# ---- 4) Re-apply branding and gate on -Check -------------------------------------
if ((Invoke-Rebrand $repo) -ne 0) { throw 'Rebrand.ps1 failed on the merged tree.' }
if (Invoke-Git status --porcelain) {
    Invoke-Git add -A | Out-Null
    Invoke-Git commit --quiet -m "Re-apply Examina branding after merging $Tag" | Out-Null
}
if ((Invoke-Rebrand $repo -Check) -ne 0) {
    Write-Host "::error::Rebrand.ps1 -Check is not clean after merging $Tag. Nothing was pushed."
    Write-Result 'status' 'gate-failed'
    exit 1
}
Write-Host 'Rebrand check is clean.'

# ---- 5) Publish for review ----------------------------------------------------------
Write-Result 'tag' $Tag
Write-Result 'branch' $branch
Write-Result 'conflicts' $conflicts.Count

$body = @()
$body += "Upstream release **$Tag**: $($release.html_url)"
$body += ''
$body += "Merged into ``$Base`` on a work branch. Branding was re-applied and ``Rebrand.ps1 -Check`` is clean."
$body += ''
if ($conflicts.Count -gt 0) {
    $body += "## $($conflicts.Count) file(s) need a manual merge"
    $body += ''
    $body += 'These are real code conflicts, not branding. They are committed **with conflict markers**, so this branch does not build yet. Check out the branch, resolve them, then run:'
    $body += ''
    $body += '```powershell'
    $body += 'pwsh ./branding/Rebrand.ps1'
    $body += 'pwsh ./branding/Rebrand.ps1 -Check'
    $body += '```'
    $body += ''
    $body += ($conflicts | ForEach-Object { "- ``$_``" })
}
else {
    $body += 'No conflicts. Build and test before merging.'
}

if ($NoPush) {
    Write-Host ''
    Write-Host "-NoPush: branch '$branch' is ready locally; nothing was pushed and no pull request was opened."
    Write-Host ($body -join "`n")
    Write-Result 'status' $(if ($conflicts.Count -gt 0) { 'conflicts' } else { 'clean' })
    exit 0
}

# Only ever the work branch - never the branded branch.
Invoke-Git push --quiet origin "refs/heads/${branch}:refs/heads/$branch" | Out-Null

$bodyFile = [System.IO.Path]::GetTempFileName()
[System.IO.File]::WriteAllText($bodyFile, ($body -join "`n"), (New-Object System.Text.UTF8Encoding($false)))
$prArgs = @('pr', 'create', '--base', $Base, '--head', $branch, '--title', $subject, '--body-file', $bodyFile)
if ($conflicts.Count -gt 0) { $prArgs += '--draft' }
$url = & gh @prArgs
$created = $LASTEXITCODE
Remove-Item $bodyFile -Force
if ($created -ne 0) {
    throw "Branch '$branch' was pushed, but the pull request could not be opened. Check that Actions may create pull requests (Settings > Actions > General)."
}
Write-Host "Opened $url"

if ($Reviewer) {
    & gh pr edit $branch --add-reviewer $Reviewer | Out-Null
    if ($LASTEXITCODE -ne 0) { Write-Host "::warning::Could not request a review from $Reviewer." }
}

if ($conflicts.Count -gt 0) {
    Write-Host "::warning::$Tag was merged with $($conflicts.Count) conflicted file(s); see the draft pull request."
    Write-Result 'status' 'conflicts'
}
else {
    Write-Result 'status' 'clean'
}
exit 0
