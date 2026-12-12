<#
.SYNOPSIS
    Idempotent re-brand of upstream "Safe Exam Browser" -> "Elimusmart Examina" (JTN Africa).

.DESCRIPTION
    This is the CANONICAL rebrand. It only rewrites user-visible DISPLAY TEXT
    (localization entries, resx string values, assembly product/company metadata).
    It deliberately never touches code identifiers so the fork stays mergeable with
    upstream and keeps compiling:

      * The ".seb" file extension and "sebs"/"seb://" URI schemes   (protocol identity)
      * "SebClientSettings.seb" and other literal file names
      * The "SafeExamBrowser" namespace / assembly / class names    (code identity)
      * resx <data name="..."> KEYS                                 (lookup identity)

    "SEB" is replaced only as a whole word (case-sensitive), so none of the above
    (which use the "Seb"/"safeexambrowser"/".seb" spellings) are ever matched.

    The script is IDEMPOTENT: running it twice makes no further changes.

.PARAMETER Check
    Report what WOULD change and exit non-zero if anything is stale. Changes nothing.
    Use in CI to prove the branding is fully applied.

.EXAMPLE
    # Normal rebrand (e.g. after merging upstream):
    git fetch upstream; git merge upstream/master
    pwsh ./branding/Rebrand.ps1

.EXAMPLE
    # CI gate:
    pwsh ./branding/Rebrand.ps1 -Check
#>
param([switch]$Check)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot

# ---- Brand constants -------------------------------------------------------
$ProductName = 'Elimusmart Examina'
$Company     = 'JTN Africa'

# Ordered, case-sensitive display-text substitutions.
# Longest / most specific first.
$TextSubs = [ordered]@{
    'Safe Exam Browser' = $ProductName   # full product name
    '(?<![\w])SEB(?![\w])' = 'Examina'   # whole-word SEB only (never .seb / Seb* / safeexambrowser)
}

$script:changed = @()

function Invoke-Subs([string]$text) {
    foreach ($pat in $TextSubs.Keys) { $text = [regex]::Replace($text, $pat, $TextSubs[$pat]) }
    return $text
}

# Rewrite display text only inside the given XML block (<value>..</value>, <Entry..>..</Entry>).
# Rewrite display text only inside C# double-quoted string literals (never in code
# identifiers). Safe for WinForms designer files: control Names like "OpenSEBFiles"
# keep SEB embedded in word chars, so the whole-word pattern never matches them.
function Edit-CSharpStrings([string]$path) {
    if (-not (Test-Path $path)) { return }
    $orig = Get-Content -Raw -Encoding UTF8 $path
    $new  = [regex]::Replace($orig, '"(?:[^"\\]|\\.)*"', {
        param($m)
        $inner = $m.Value.Substring(1, $m.Value.Length - 2)
        $repl  = Invoke-Subs $inner
        if ($repl -eq $inner) { return $m.Value }
        return '"' + $repl + '"'
    })
    if ($new -ne $orig) {
        $script:changed += $path
        if (-not $Check) { Set-Content -NoNewline -Encoding UTF8 $path $new }
    }
}

# Rewrite display text only inside the given XML block (<value>..</value>, <Entry..>..</Entry>).
function Edit-Blocks([string]$path, [string]$blockRegex, [int]$innerGroup) {
    if (-not (Test-Path $path)) { return }
    $orig = Get-Content -Raw -Encoding UTF8 $path
    $new  = [regex]::Replace($orig, $blockRegex, {
        param($m)
        $inner = $m.Groups[$innerGroup].Value
        $repl  = Invoke-Subs $inner
        if ($repl -eq $inner) { return $m.Value }
        return $m.Value.Substring(0, $m.Groups[$innerGroup].Index - $m.Index) + $repl +
               $m.Value.Substring($m.Groups[$innerGroup].Index - $m.Index + $inner.Length)
    }, [System.Text.RegularExpressions.RegexOptions]::Singleline)

    if ($new -ne $orig) {
        $script:changed += $path
        if (-not $Check) { Set-Content -NoNewline -Encoding UTF8 $path $new }
    }
}

Write-Host "Rebrand -> '$ProductName' ($Company)  [mode: $(if($Check){'CHECK'}else{'APPLY'})]" -ForegroundColor Cyan

# 1) Localization: SafeExamBrowser.I18n\Data\*.xml  (<Entry ...>text</Entry>)
Get-ChildItem -Path (Join-Path $repo 'SafeExamBrowser.I18n\Data') -Filter *.xml -ErrorAction SilentlyContinue | ForEach-Object {
    Edit-Blocks $_.FullName '(?s)(<Entry\b[^>]*>)(.*?)(</Entry>)' 2
}

# 2) Legacy config tool resx string values  (<value>text</value>)
Get-ChildItem -Path (Join-Path $repo 'SebWindowsConfig') -Filter 'SEBUIStrings*.resx' -ErrorAction SilentlyContinue | ForEach-Object {
    Edit-Blocks $_.FullName '(?s)<value>(.*?)</value>' 1
}

# 3) Legacy config tool WinForms UI (control labels, tooltips, status bar) - string literals only.
Edit-CSharpStrings (Join-Path $repo 'SebWindowsConfig\SebWindowsConfigForm.Designer.cs')
Edit-CSharpStrings (Join-Path $repo 'SebWindowsConfig\SebWindowsConfigForm.cs')

# NOTE: Assembly identity (AssemblyTitle/Product = "SafeExamBrowser.*") and the
# AssemblyCompany = "JTN Africa" line are left to the committed source on purpose
# - they are code/module identity + MPL attribution, not user-visible display text.

# ---- Report ----------------------------------------------------------------
if ($script:changed.Count -eq 0) {
    Write-Host "Already fully branded - no changes." -ForegroundColor Green
    exit 0
}
$verb = if ($Check) { 'STALE (would change)' } else { 'Updated' }
Write-Host "$verb $($script:changed.Count) file(s):" -ForegroundColor Yellow
$script:changed | Sort-Object -Unique | ForEach-Object { Write-Host "  $($_.Substring($repo.Length+1))" }
if ($Check) { exit 1 } else { exit 0 }
