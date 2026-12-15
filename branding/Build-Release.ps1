<#
.SYNOPSIS
    Build the signed Examina installers for one version and, optionally, publish them as a
    GitHub Release.

.DESCRIPTION
    1. Checks the working tree is clean and that the rebrand is fully applied.
    2. Stamps the version into every AssemblyInfo.cs for the duration of the build only
       (the files are restored afterwards, so nothing version-related is committed and
       upstream merges stay clean).
    3. Builds Release x64 and x86: the applications first, then each MSI, then the bundle.
    4. Signs every binary, the MSIs and the bundle with the certificate whose thumbprint is
       given (see branding/signing/SIGNING.md). Without a thumbprint the build is unsigned
       and is refused unless -AllowUnsigned is passed.
    5. Copies the three installers to release\<version>\ under the names used on the
       release page, writes SHA256SUMS.txt and checks each signature.
    6. With -Publish, creates the GitHub Release v<version> as a DRAFT pre-release and
       uploads the files. A person publishes the draft.

.PARAMETER Version
    Three-part version, e.g. 1.0.1.

.PARAMETER Thumbprint
    Thumbprint of the code-signing certificate. Default: $env:SIGNING_THUMBPRINT.

.PARAMETER WixRoot
    Folder that contains WiX 3's bin\ directory. Default: $env:WIX, else
    %LOCALAPPDATA%\ExaminaBuildTools\wix.

.EXAMPLE
    powershell -File ./branding/Build-Release.ps1 -Version 1.0.1 -Thumbprint 792E8F...
#>
param(
    [Parameter(Mandatory = $true)][ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version,
    [string]$Thumbprint = $env:SIGNING_THUMBPRINT,
    [string]$WixRoot,
    [switch]$MachineStore,
    [switch]$AllowUnsigned,
    [switch]$Publish
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
Set-Location $repo

function Step([string]$text) { Write-Host "`n== $text" -ForegroundColor Cyan }

# ---- Tools -------------------------------------------------------------------
$tools = Join-Path $env:LOCALAPPDATA 'ExaminaBuildTools'
if (-not $WixRoot) { $WixRoot = if ($env:WIX) { $env:WIX } else { Join-Path $tools 'wix' } }
$WixRoot = $WixRoot.TrimEnd('\') + '\'
$wixBin = Join-Path $WixRoot 'bin\'
foreach ($tool in 'candle.exe', 'light.exe', 'heat.exe', 'x86\burn.exe') {
    if (-not (Test-Path (Join-Path $wixBin $tool))) { throw "WiX Toolset 3 is incomplete: '$tool' not found under '$wixBin'. See branding/signing/INSTALL-AND-RELEASE.md." }
}

$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$msbuild = if (Test-Path $vswhere) { & $vswhere -latest -prerelease -requires Microsoft.Component.MSBuild -find 'MSBuild\**\Bin\MSBuild.exe' | Select-Object -First 1 }
if (-not $msbuild) { $msbuild = (Get-Command msbuild.exe -ErrorAction SilentlyContinue).Source }
if (-not $msbuild) { throw 'MSBuild not found. Install Visual Studio or the Build Tools.' }

$Thumbprint = ("$Thumbprint" -replace '\s', '').ToUpperInvariant()
if ($Thumbprint) {
    $store = if ($MachineStore) { 'Cert:\LocalMachine\My' } else { 'Cert:\CurrentUser\My' }
    $cert = Get-ChildItem $store | Where-Object { $_.Thumbprint -eq $Thumbprint }
    if (-not $cert -or -not $cert.HasPrivateKey) { throw "No certificate with a private key and thumbprint $Thumbprint in $store." }
    if (-not (Get-Command signtool.exe -ErrorAction SilentlyContinue)) {
        $signtool = Get-ChildItem (Join-Path $tools 'sdk'), (Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin') -Recurse -Filter signtool.exe -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -match '\\x64\\' } | Sort-Object FullName -Descending | Select-Object -First 1
        if (-not $signtool) { throw 'signtool.exe not found. See branding/signing/INSTALL-AND-RELEASE.md.' }
        $env:PATH = $signtool.DirectoryName + ';' + $env:PATH
    }
    Write-Host "Signing with: $($cert.Subject)  [$Thumbprint]"
}
elseif (-not $AllowUnsigned) {
    throw 'No signing thumbprint given (-Thumbprint or SIGNING_THUMBPRINT). Pass -AllowUnsigned for a test build.'
}

# ---- Preconditions -----------------------------------------------------------
Step 'Checking the working tree and the branding'
if (& git status --porcelain) { throw 'The working tree is not clean. Commit or stash first.' }
& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repo 'branding\Rebrand.ps1') -Check | Out-Host
if ($LASTEXITCODE -ne 0) { throw 'Rebrand.ps1 -Check is not clean. Run Rebrand.ps1 and commit before releasing.' }
$commit = (& git rev-parse --short HEAD)
$commitFull = (& git rev-parse HEAD)
if ($Publish -and -not (& git branch -r --contains $commitFull)) { throw 'This commit is not pushed. Push it before publishing a release from it.' }

# release\ ignores itself, so build output never shows up as a change.
$releaseRoot = Join-Path $repo 'release'
if (-not (Test-Path $releaseRoot)) { New-Item -ItemType Directory -Path $releaseRoot | Out-Null }
[System.IO.File]::WriteAllText((Join-Path $releaseRoot '.gitignore'), "*`n")
$out = Join-Path $releaseRoot $Version
if (Test-Path $out) { Remove-Item (Join-Path $out '*') -Force -ErrorAction SilentlyContinue } else { New-Item -ItemType Directory -Path $out | Out-Null }

$assemblyInfos = @(& git ls-files '*AssemblyInfo.cs') | ForEach-Object { Join-Path $repo $_ }
$utf8Bom = New-Object System.Text.UTF8Encoding($true)

function Set-Version([string]$platform) {
    foreach ($file in $assemblyInfos) {
        $bytes = [System.IO.File]::ReadAllBytes($file)
        $hasBom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
        $text = [System.IO.File]::ReadAllText($file)
        $text = [regex]::Replace($text, '(?m)^(\[assembly:\s*AssemblyVersion\(")[^"]*("\)\])', "`${1}$Version.0`${2}")
        $text = [regex]::Replace($text, '(?m)^(\[assembly:\s*AssemblyFileVersion\(")[^"]*("\)\])', "`${1}$Version.0`${2}")
        $text = [regex]::Replace($text, '(?m)^(\[assembly:\s*AssemblyInformationalVersion\(")[^"]*("\)\])', "`${1}$Version ($platform)`${2}")
        [System.IO.File]::WriteAllText($file, $text, $(if ($hasBom) { $utf8Bom } else { New-Object System.Text.UTF8Encoding($false) }))
    }
}

# A release build only treats its own windows as its own when the running programs are
# signed with one fixed certificate, written into the source as upstream's thumbprint.
# With any other certificate the exam client closes its own windows and stops with
# "An unrecoverable error has occurred". The thumbprint used for signing is therefore
# written in for the build only, like the version.
$selfCheckFile = Join-Path $repo 'SafeExamBrowser.Monitoring\Applications\ApplicationMonitor.cs'
$upstreamThumbprint = 'ecac9df025f5d208f6190fc4d6f9d329576598c7'

function Set-SelfCheckThumbprint {
    $bytes = [System.IO.File]::ReadAllBytes($selfCheckFile)
    $hasBom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
    $text = [System.IO.File]::ReadAllText($selfCheckFile)
    $found = [regex]::Matches($text, [regex]::Escape("process.Signature == `"$upstreamThumbprint`"")).Count
    if ($found -ne 2) { throw "Expected the upstream signing thumbprint twice in ApplicationMonitor.cs, found it $found time(s). Upstream changed its self-check: update Build-Release.ps1 before releasing." }
    $text = $text.Replace($upstreamThumbprint, $Thumbprint.ToLowerInvariant())
    [System.IO.File]::WriteAllText($selfCheckFile, $text, $(if ($hasBom) { $utf8Bom } else { New-Object System.Text.UTF8Encoding($false) }))
}

function Invoke-MSBuild([string]$platform, [string]$project, [string]$targets, [switch]$Restore) {
    $arguments = @(
        $project, '-nologo', '-v:minimal', '-m',
        "-t:$targets", '-p:Configuration=Release', "-p:Platform=$platform",
        "-p:WixTargetsPath=$($wixBin)wix.targets", "-p:WixTasksPath=$($wixBin)WixTasks.dll",
        "-p:WixToolPath=$wixBin", "-p:WixExtDir=$wixBin"
    )
    if ($Restore) { $arguments += @('-restore', '-p:RestorePackagesConfig=true') }
    # Installer projects are built on their own, without rebuilding what they reference:
    # a rebuild at that point would replace the signed programs with unsigned ones.
    else { $arguments += @("-p:SolutionDir=$repo\", '-p:BuildProjectReferences=false') }
    if ($Thumbprint) { $arguments += "-p:SigningThumbprint=$Thumbprint" }
    if ($MachineStore) { $arguments += '-p:SignMachineStore=true' }
    & $msbuild @arguments | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "MSBuild failed: $project $targets ($platform)" }
}

function Clear-Output([string]$project, [string]$platform) {
    foreach ($folder in 'bin', 'obj') {
        $path = Join-Path $repo "$project\$folder\$platform\Release"
        if (Test-Path $path) { Remove-Item $path -Recurse -Force }
    }
}

# Unpacks an MSI (no installation) and checks what a PC would actually receive.
function Test-MsiContent([string]$msi, [string]$platform) {
    $target = Join-Path ([System.IO.Path]::GetTempPath()) ("examina-verify-" + [guid]::NewGuid().ToString('N'))
    try {
        $process = Start-Process msiexec.exe -ArgumentList "/a `"$msi`" /qn TARGETDIR=`"$target`"" -Wait -PassThru
        if ($process.ExitCode -ne 0) { throw "Could not unpack $msi (msiexec exit $($process.ExitCode))." }
        $app = Join-Path $target 'Examina'
        foreach ($required in $requiredFiles) {
            if (-not (Test-Path (Join-Path $app $required))) { throw "The $platform installer does not contain $required." }
        }
        $binaries = @(Get-ChildItem $app -Recurse -File | Where-Object { $_.Extension -in '.exe', '.dll' })
        $own = @($binaries | Where-Object { $_.Name -like 'SafeExamBrowser*' -or $_.Name -like 'SEBConfigTool*' })
        foreach ($file in $own) {
            $fileVersion = $file.VersionInfo.FileVersion
            if ($fileVersion -ne "$Version.0") { throw "$($file.Name) in the $platform installer has version '$fileVersion', expected $Version.0." }
        }
        if ($Thumbprint) {
            # Strings in a .NET library are stored as UTF-16: search for the characters with a zero byte between them.
            $monitoring = [System.Text.Encoding]::GetEncoding(28591).GetString([System.IO.File]::ReadAllBytes((Join-Path $app 'Application\SafeExamBrowser.Monitoring.dll')))
            $expected = $Thumbprint.ToLowerInvariant().ToCharArray() -join "`0"
            $original = $upstreamThumbprint.ToCharArray() -join "`0"
            if (-not $monitoring.Contains($expected) -or $monitoring.Contains($original)) { throw "The $platform exam client would not recognise its own signature and would stop at start." }
            foreach ($file in $binaries) {
                $signature = Get-AuthenticodeSignature $file.FullName
                if (-not $signature.SignerCertificate -or $signature.Status -eq 'HashMismatch') { throw "$($file.Name) inside the $platform installer is not signed." }
                if (($own -contains $file) -and $signature.SignerCertificate.Thumbprint -ne $Thumbprint) { throw "$($file.Name) inside the $platform installer is signed with another certificate." }
                if (($own -contains $file) -and -not $signature.TimeStamperCertificate) { throw "$($file.Name) inside the $platform installer has no timestamp." }
            }
        }
        Write-Host ("  {0} installer contents: {1} files, {2} programs and libraries checked" -f $platform, @(Get-ChildItem $app -Recurse -File).Count, $binaries.Count)
    }
    finally {
        if (Test-Path $target) { Remove-Item $target -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

# Solution target names: dots in project names become underscores. The client comes last
# in its own call: its build copies the browser engine into the runtime's folder.
$applications = 'SafeExamBrowser_Runtime:Rebuild;SafeExamBrowser_ResetUtility:Rebuild;SafeExamBrowser_Service:Rebuild;SebWindowsConfig:Rebuild'
$requiredFiles = @(
    'Application\SafeExamBrowser.exe', 'Application\SafeExamBrowser.Client.exe', 'Application\libcef.dll',
    'Application\CefSharp.BrowserSubprocess.exe', 'Configuration\SEBConfigTool.exe',
    'Reset\SafeExamBrowser.ResetUtility.exe', 'Service\SafeExamBrowser.Service.exe'
)

$env:WIX = $WixRoot
$env:SIGNING_THUMBPRINT = $Thumbprint
$env:SIGN_MACHINE_STORE = if ($MachineStore) { '1' } else { '' }

try {
    if ($Thumbprint) { Set-SelfCheckThumbprint }
    else { Write-Warning 'Unsigned build: the installers are for inspection only. An unsigned release build of Examina stops at start, because it cannot recognise its own windows.' }
    foreach ($platform in 'x64', 'x86') {
        Step "Building $Version ($platform)"
        Set-Version $platform
        # Applications first, complete, and only then the installer: its pre-build step
        # signs and lists whatever is in their output folders at that moment.
        Invoke-MSBuild $platform 'SafeExamBrowser.sln' $applications -Restore
        Invoke-MSBuild $platform 'SafeExamBrowser.sln' 'SafeExamBrowser_Client:Rebuild' -Restore
        Clear-Output 'Setup' $platform
        Invoke-MSBuild $platform 'Setup\Setup.wixproj' 'Build'
        Test-MsiContent (Join-Path $repo "Setup\bin\$platform\Release\Setup.msi") $platform
    }
    Step 'Building the combined installer (bundle)'
    Clear-Output 'SetupBundle' 'x86'
    Invoke-MSBuild 'x86' 'SetupBundle\SetupBundle.wixproj' 'Build'
}
finally {
    # Never leave the stamped versions or the generated component lists behind.
    & git checkout -- $assemblyInfos 2>$null
    & git checkout -- $selfCheckFile 2>$null
    & git checkout -- 'Setup/Components' 2>$null
}

# ---- Collect, hash, verify ---------------------------------------------------------
Step 'Collecting the installers'
$files = [ordered]@{
    "Examina_${Version}_x64_Setup.msi"   = 'Setup\bin\x64\Release\Setup.msi'
    "Examina_${Version}_x86_Setup.msi"   = 'Setup\bin\x86\Release\Setup.msi'
    "Examina_${Version}_SetupBundle.exe" = 'SetupBundle\bin\x86\Release\SetupBundle.exe'
}
$sums = @()
foreach ($name in $files.Keys) {
    $source = Join-Path $repo $files[$name]
    if (-not (Test-Path $source)) { throw "Expected build output is missing: $($files[$name])" }
    $target = Join-Path $out $name
    Copy-Item $source $target -Force
    $hash = (Get-FileHash $target -Algorithm SHA256).Hash.ToLowerInvariant()
    $sums += "$hash  $name"
    $signature = Get-AuthenticodeSignature $target
    if ($Thumbprint) {
        if (-not $signature.SignerCertificate -or $signature.SignerCertificate.Thumbprint -ne $Thumbprint) { throw "$name is not signed with the expected certificate." }
        if ($signature.Status -eq 'HashMismatch') { throw "$name has a broken signature." }
        if (-not $signature.TimeStamperCertificate) { throw "$name has no timestamp; the signature would expire with the certificate." }
    }
    $state = if (-not $signature.SignerCertificate) { 'UNSIGNED' } elseif ($signature.Status -eq 'Valid') { 'signed, trusted on this PC' } else { 'signed, certificate not trusted on this PC' }
    Write-Host ("  {0,-34} {1,7:N0} MB  {2}" -f $name, ((Get-Item $target).Length / 1MB), $state)
}
[System.IO.File]::WriteAllLines((Join-Path $out 'SHA256SUMS.txt'), $sums, (New-Object System.Text.UTF8Encoding($false)))
Write-Host "Built from commit $commit into release\$Version\"

# ---- Publish (draft) ----------------------------------------------------------------
if ($Publish) {
    Step "Creating the draft GitHub Release v$Version"
    $notes = @(
        "# Elimusmart Examina $Version"
        ''
        'Secure, locked-down exam browser for Windows, by JTN Africa.'
        ''
        '| File | Use |'
        '|------|-----|'
        "| **Examina_${Version}_SetupBundle.exe** | **Recommended.** Installs the right build for the PC and the required runtimes. |"
        "| Examina_${Version}_x64_Setup.msi | MSI for 64-bit Windows, for managed deployment. |"
        "| Examina_${Version}_x86_Setup.msi | MSI for 32-bit Windows. |"
        ''
        'Windows 10 version 1803 or newer.'
        ''
        'This pilot build is signed with JTN Africa''s own certificate, which Windows does not know yet. Windows SmartScreen will show "Windows protected your PC": choose **More info**, then **Run anyway**. Details and the option to trust the certificate on school PCs: [INSTALL-AND-RELEASE.md](https://github.com/jtnafrica/examina-win/blob/branding/examina/branding/signing/INSTALL-AND-RELEASE.md).'
        ''
        'Checksums are in `SHA256SUMS.txt`.'
    ) -join "`n"
    $notesFile = [System.IO.Path]::GetTempFileName()
    [System.IO.File]::WriteAllText($notesFile, $notes, (New-Object System.Text.UTF8Encoding($false)))
    $assets = @(Get-ChildItem $out -File | ForEach-Object { $_.FullName })
    & gh release create "v$Version" @assets --draft --prerelease --target $commitFull --title "Elimusmart Examina $Version" --notes-file $notesFile
    $created = $LASTEXITCODE
    Remove-Item $notesFile -Force
    if ($created -ne 0) { throw 'gh release create failed.' }
    Write-Host 'Draft release created. Review it on GitHub and publish it there.'
}
