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
# Page a bare launch (no exam, fresh profile) opens: the ElimuSmart lobby.
$StartUrl    = 'https://elimusmart.com/examina'

# Ordered, case-sensitive display-text substitutions.
# Longest / most specific first.
$TextSubs = [ordered]@{
    'Safe Exam Browser' = $ProductName   # full product name
    # Whole-word SEB only (never .seb / Seb* / safeexambrowser). The boundary is ASCII-only on
    # purpose: .NET's \w also matches CJK letters, so "SEBが" (ja) would otherwise be skipped.
    '(?<![A-Za-z0-9_])SEB(?![A-Za-z0-9_])' = 'Examina'
    '(?i:safeexambrowser\.org/download)' = 'github.com/jtnafrica/examina-win/releases'  # point users at JTN releases
    # any other upstream page (alliance, faq, ...) has no JTN counterpart: point at our repository
    '(?i:(?:www\.)?safeexambrowser\.org(?:/[\w/-]+(?:\.[\w/-]+)*)?)' = 'github.com/jtnafrica/examina-win'
    '(?i:github\.com/safeexambrowser)(?:/seb-win-refactoring)?(?![\w-])' = 'github.com/jtnafrica/examina-win'  # JTN repository
}

$script:changed = @()
$script:missing = @()

function Invoke-Subs([string]$text) {
    foreach ($pat in $TextSubs.Keys) { $text = [regex]::Replace($text, $pat, $TextSubs[$pat]) }
    return $text
}

# Read / write UTF-8 text while keeping each file's BOM exactly as upstream has it, so the
# script produces the same bytes under Windows PowerShell 5.1 and PowerShell 7.
function Read-Text([string]$path) {
    return [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)
}

function Save-Text([string]$path, [string]$text) {
    $bytes  = [System.IO.File]::ReadAllBytes($path)
    $hasBom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
    [System.IO.File]::WriteAllText($path, $text, (New-Object System.Text.UTF8Encoding($hasBom)))
}

# Rewrite display text only inside C# double-quoted string literals (never in code
# identifiers). Safe for WinForms designer files: control Names like "OpenSEBFiles"
# keep SEB embedded in word chars, so the whole-word pattern never matches them.
function Edit-CSharpStrings([string]$path) {
    if (-not (Test-Path $path)) { return }
    $orig = Read-Text $path
    # Tokenise so that quotes are paired correctly: comments and char literals are matched
    # (and left alone) so a quote inside them cannot start a string, and verbatim strings
    # such as @"\" end at their real closing quote.
    $token = '//[^\r\n]*' +                              # line comment
             '|/\*[\s\S]*?\*/' +                         # block comment
             '|(?<verbatim>(?:\$@|@\$|@)"(?:[^"]|"")*")' + # @"..." / $@"..." (quote escaped as "")
             '|(?<regular>\$?"(?:[^"\\\r\n]|\\.)*")' +    # "..." / $"..."
             "|'(?:[^'\\\r\n]|\\.)+'"                    # char literal
    $new  = [regex]::Replace($orig, $token, {
        param($m)
        if (-not ($m.Groups['verbatim'].Success -or $m.Groups['regular'].Success)) { return $m.Value }
        $open  = $m.Value.IndexOf('"') + 1
        $inner = $m.Value.Substring($open, $m.Value.Length - $open - 1)
        $repl  = Invoke-Subs $inner
        if ($repl -eq $inner) { return $m.Value }
        return $m.Value.Substring(0, $open) + $repl + '"'
    })
    if ($new -ne $orig) {
        $script:changed += $path
        if (-not $Check) { Save-Text $path $new }
    }
}

# Rewrite display text only inside the given XML block (<value>..</value>, <Entry..>..</Entry>).
function Edit-Blocks([string]$path, [string]$blockRegex, [int]$innerGroup) {
    if (-not (Test-Path $path)) { return }
    $orig = Read-Text $path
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
        if (-not $Check) { Save-Text $path $new }
    }
}

# Rewrite display text only inside the listed XML attributes (installer sources). Identity
# attributes such as the service Name="SafeExamBrowser" contain no whole-word match.
function Edit-Attributes([string]$path, [string[]]$attributes) {
    if (-not (Test-Path $path)) { return }
    $orig = Read-Text $path
    $names = ($attributes | ForEach-Object { [regex]::Escape($_) }) -join '|'
    $new  = [regex]::Replace($orig, "(?<=\s(?:$names)=`")[^`"]*(?=`")", {
        param($m)
        return Invoke-Subs $m.Value
    })
    if ($new -ne $orig) {
        $script:changed += $path
        if (-not $Check) { Save-Text $path $new }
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

# 2b) Legacy config tool form resources: plain string <data> values only. Entries that carry
#     a type= / mimetype= attribute (sizes, points, base64 images) are never touched.
Get-ChildItem -Path (Join-Path $repo 'SebWindowsConfig') -Recurse -Filter '*.resx' -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -notlike 'SEBUIStrings*.resx' -and $_.FullName -notmatch '\\(bin|obj|Properties)\\' } | ForEach-Object {
        Edit-Blocks $_.FullName '(?s)(<data\s+name="[^"]*"(?:\s+xml:space="preserve")?\s*>\s*<value>)(.*?)(</value>)' 2
    }

# 3) Legacy config tool WinForms UI (control labels, tooltips, status bar) - string literals only.
#    Deliberately an explicit list: other files hold protocol constants such as "---SEB---".
@(
    'SebWindowsConfig\SebWindowsConfigForm.Designer.cs'
    'SebWindowsConfig\SebWindowsConfigForm.cs'
    'SebWindowsConfig\SebWindowsConfigGUIManagement.cs'
    'SebWindowsConfig\Controls\AdditionalResources.Designer.cs'
    'SebWindowsConfig\Controls\AdditionalResources.cs'
    'SebWindowsConfig\Utilities\Logger.cs'                    # log text only
    'SebWindowsConfig\Utilities\SEBConfigFileManager.cs'      # log text only
    'SebWindowsConfig\Utilities\SEBProtectionController.cs'   # log text only
) | ForEach-Object { Edit-CSharpStrings (Join-Path $repo $_) }

# 3b) Hard-coded user-facing text in the application itself (single-instance message box,
#     required-version list, log header, Reset Utility console). Explicit list again, so
#     protocol strings elsewhere ("SEB/<version>" user agent, "SEB-LMS-USER-ID") stay intact.
@(
    'SafeExamBrowser.Client\App.cs'
    'SafeExamBrowser.Runtime\App.cs'
    'SafeExamBrowser.Runtime\CompositionRoot.cs'
    'SafeExamBrowser.Runtime\Operations\Session\VersionRestrictionOperation.cs'
    'SafeExamBrowser.Runtime\Operations\Session\RemoteSessionOperation.cs'      # log text only
    'SafeExamBrowser.Runtime\Operations\Session\VirtualMachineOperation.cs'     # log text only
    'SafeExamBrowser.Server\Parser.cs'                                           # log text only
    # its unit test asserts on the required-version text shown to the user, so it follows along
    'SafeExamBrowser.Runtime.UnitTests\Operations\Session\VersionRestrictionOperationTests.cs'
) | ForEach-Object { Edit-CSharpStrings (Join-Path $repo $_) }
Get-ChildItem -Path (Join-Path $repo 'SafeExamBrowser.ResetUtility\Procedure') -Filter '*.cs' -ErrorAction SilentlyContinue | ForEach-Object {
    Edit-CSharpStrings $_.FullName
}

# 3c) Installer display text: exit-dialog note, file-type description, shortcut and feature names.
Get-ChildItem -Path (Join-Path $repo 'Setup'), (Join-Path $repo 'Setup\Components'), (Join-Path $repo 'SetupBundle') -File -ErrorAction SilentlyContinue |
    Where-Object { $_.Extension -in '.wxs', '.xslt' } | ForEach-Object {
        Edit-Attributes $_.FullName @('Description', 'Value', 'Title', 'Name', 'DisplayName')
    }

# 4) Assembly copyright: keep the upstream ETH Zürich attribution (MPL requirement) and
#    append JTN Africa. Idempotent - only appends when JTN isn't already present, and
#    preserves whatever year/text upstream carries so merges don't fight over it.
Get-ChildItem -Path $repo -Recurse -Filter 'AssemblyInfo.cs' -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -notmatch '\\(bin|obj|packages|\.vs)\\' } | ForEach-Object {
        $p = $_.FullName
        $orig = Read-Text $p
        $new = [regex]::Replace($orig, '(?m)^(\[assembly:\s*AssemblyCopyright\(")(.*?)("\)\])', {
            param($m)
            if ($m.Groups[2].Value -match 'JTN Africa') { return $m.Value }
            return $m.Groups[1].Value + $m.Groups[2].Value + ('; ' + [char]0x00A9 + ' JTN Africa') + $m.Groups[3].Value
        })
        if ($new -ne $orig) {
            $script:changed += $p
            if (-not $Check) { Save-Text $p $new }
        }
    }

# 5) Default start page: upstream's start page -> the ElimuSmart lobby, in the application
#    defaults and in the config tool's defaults. Only the exact upstream literal is
#    replaced. If upstream ever changes that literal the lobby URL would silently be lost,
#    so each file must contain the lobby URL afterwards or the run fails.
@(
    'SafeExamBrowser.Configuration\ConfigurationData\DataValues.cs'
    'SebWindowsConfig\SEBSettings.cs'
) | ForEach-Object {
    $p = Join-Path $repo $_
    if (Test-Path $p) {
        $orig = Read-Text $p
        $new  = [regex]::Replace($orig, '"https?://(?:www\.)?safeexambrowser\.org/start/?"', { param($m) '"' + $StartUrl + '"' })
        if ($new -ne $orig) {
            $script:changed += $p
            if (-not $Check) { Save-Text $p $new }
        }
        if (-not $new.Contains('"' + $StartUrl + '"')) { $script:missing += "$_ (default start page is not $StartUrl)" }
    }
}

# NOTE: Assembly identity (AssemblyTitle/Product = "SafeExamBrowser.*") is left to the
# committed source on purpose - it's code/module identity, not user-visible display text.

# ---- Report ----------------------------------------------------------------
if ($script:missing.Count -gt 0) {
    Write-Host "Branding could not be applied - fix Rebrand.ps1:" -ForegroundColor Red
    $script:missing | ForEach-Object { Write-Host "  $_" }
    exit 2
}
if ($script:changed.Count -eq 0) {
    Write-Host "Already fully branded - no changes." -ForegroundColor Green
    exit 0
}
$verb = if ($Check) { 'STALE (would change)' } else { 'Updated' }
Write-Host "$verb $($script:changed.Count) file(s):" -ForegroundColor Yellow
$script:changed | Sort-Object -Unique | ForEach-Object { Write-Host "  $($_.Substring($repo.Length+1))" }
if ($Check) { exit 1 } else { exit 0 }
