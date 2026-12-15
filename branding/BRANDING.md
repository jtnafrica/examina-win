# Branding & upstream-merge guide

This repo is a **rebrand** of [Safe Exam Browser for Windows](https://github.com/SafeExamBrowser/seb-win-refactoring)
("SEB") as **Elimusmart Examina** by **JTN Africa**.

The #1 rule: **stay mergeable with upstream.** We only change user-visible
*display text* and branding assets. We never rename code identities, because
those must stay byte-identical to upstream or every merge conflicts and the
build breaks.

## What is NEVER changed (code / protocol / lookup identity)

| Thing | Example | Why |
|-------|---------|-----|
| Namespaces / assemblies / classes | `SafeExamBrowser.Runtime` | Code identity |
| File extension | `.seb` | Config file format compatibility |
| URI schemes | `seb://`, `sebs://` | OS protocol registration |
| Literal file names | `SebClientSettings.seb` | Loaded by name at runtime |
| resx `<data name="...">` keys | `confirmQuitting` | Looked up in code |
| WinForms control names | `checkBoxAllowQuit` | Referenced by the designer |
| Log markers / config keys / registry | `"SEB"`, `"Inside SEB"`, `"---SEB---"` | Must match stored data / upstream |

Note the spellings above (`Seb…`, `.seb`, `safeexambrowser…`) are deliberately
**not** the whole word `SEB`, so the rebrand's whole-word pattern never touches them.

## What IS rebranded

* **`Safe Exam Browser` → `Elimusmart Examina`**
* **`SEB` (whole word only) → `Examina`** — the word boundary is ASCII-only, so `SEB`
  directly next to Japanese / Chinese characters is rebranded too
* **Upstream links** — `safeexambrowser.org/download` → our GitHub releases; every other
  `safeexambrowser.org/...` page (alliance, faq) and
  `github.com/SafeExamBrowser[/seb-win-refactoring]` → `github.com/jtnafrica/examina-win`

Applied to display text in:

* `SafeExamBrowser.I18n/Data/*.xml` — runtime localization (`<Entry>` text)
* `SebWindowsConfig/SEBUIStrings*.resx` — config-tool dialog strings (`<value>` text)
* every other `SebWindowsConfig/**/*.resx` — plain string `<data>` values only (typed /
  base64 entries are skipped)
* config-tool UI labels, tooltips, list entries (inside C# string literals only):
  `SebWindowsConfigForm.Designer.cs`, `SebWindowsConfigForm.cs`,
  `SebWindowsConfigGUIManagement.cs`, `Controls/AdditionalResources[.Designer].cs`,
  and the log text in `Utilities/Logger.cs`, `Utilities/SEBConfigFileManager.cs`,
  `Utilities/SEBProtectionController.cs`
* hard-coded user-facing text in the application (C# string literals only):
  `SafeExamBrowser.Client/App.cs`, `SafeExamBrowser.Runtime/App.cs`,
  `SafeExamBrowser.Runtime/CompositionRoot.cs`,
  `SafeExamBrowser.Runtime/Operations/Session/{VersionRestriction,RemoteSession,VirtualMachine}Operation.cs`,
  `SafeExamBrowser.Server/Parser.cs`,
  `SafeExamBrowser.ResetUtility/Procedure/*.cs`,
  plus `SafeExamBrowser.Runtime.UnitTests/…/VersionRestrictionOperationTests.cs`, whose
  assertions quote that text
* installer display attributes (`Description`, `Value`, `Title`, `Name`, `DisplayName`)
  in `Setup/*.wxs`, `Setup/Components/*.xslt`, `SetupBundle/*.wxs`

The C# lists are explicit on purpose. Files outside them hold protocol strings that must
stay as upstream has them (`"SEB/<version>"` user agent, `"SEB-LMS-USER-ID"`,
`"---SEB---"`). Add a file to the list in `Rebrand.ps1` only after checking every string
literal in it is display text.

## Default start page

A bare launch (no exam, fresh profile) opens the ElimuSmart lobby,
`https://elimusmart.com/examina`, instead of upstream's start page.

**Owner: `Rebrand.ps1`** (`$StartUrl` at the top of the script), not hand-edited source.
Upstream owns the two files that hold the default, so a hand edit would conflict or be
lost on a merge; the script re-applies it and `-Check` guards it. It is set in:

* `SafeExamBrowser.Configuration/ConfigurationData/DataValues.cs` — the application default
* `SebWindowsConfig/SEBSettings.cs` — the config tool's default for new settings files

To move the lobby, change `$StartUrl` and run the script. If upstream changes its own
default so the script can no longer find it, the script exits with an error instead of
reporting a clean result.

An exam's settings file always carries its own start URL, so this default never affects
a running exam or its Config Key.

## Brand assets (committed, not scripted)

| Asset | Where | Notes |
|-------|-------|-------|
| App / file / shortcut icons | every `*.ico` (13 identical copies) | ElimuSmart lightbulb mark, frames 16/24/32/48/64/128/256 |
| Splash image | `SafeExamBrowser.UserInterface.{Desktop,Mobile}/Images/SplashScreen.png` | 550×300, caption in Montserrat Bold, navy `#152c89`. Mark on the left, wordmark and caption top right: the area right of x=305 and below y=125 must stay empty, the app draws version and copyright text there |
| Splash border | `…/Windows/SplashScreen.xaml` (`BorderBrush`) | navy `#152c89` — an attribute value only, layout untouched |
| Installer art | `Setup/Resources/{Banner,Dialog}.bmp`, `SetupBundle/Resources/Logo.png` | lightbulb mark |

Only the lightbulb mark is used. Palette: navy `#152c89`, Smart-orange, Elimu-green.
Montserrat is used inside the artwork only; the application keeps upstream's system
fonts so the window layout stays byte-compatible with upstream.

Assembly `AssemblyCompany` is set to `JTN Africa` in the committed source.
`AssemblyTitle`/`AssemblyProduct` keep upstream's per-assembly identity
(`SafeExamBrowser.<Module>`) and `AssemblyCopyright` keeps the ETH Zürich notice
as required by the Mozilla Public License 2.0 (add JTN attribution, don't remove it).

## The rebrand is a re-runnable script

[`Rebrand.ps1`](./Rebrand.ps1) is **idempotent** — running it twice changes nothing.
It is the single source of truth for display-text branding.

```powershell
pwsh ./branding/Rebrand.ps1          # apply branding
pwsh ./branding/Rebrand.ps1 -Check   # CI gate: non-zero exit if anything is stale
```

## Merging a new upstream release (the whole point)

```powershell
git fetch upstream
git merge upstream/master            # or the tag you want, e.g. v3.x.y
```

Resolve any **real code** conflicts normally. For the branding text files above,
the easiest resolution is to **take upstream's version, then re-apply branding**:

```powershell
# for each branding text file left in conflict:
git checkout --theirs SafeExamBrowser.I18n/Data/en.xml   # ...etc
git add <those files>
git commit                                               # finish the merge

pwsh ./branding/Rebrand.ps1                              # re-apply Examina branding
pwsh ./branding/Rebrand.ps1 -Check                       # confirm clean (exit 0)
```

Because branding is re-derived by the script rather than hand-maintained, new
upstream strings get branded automatically and you never hand-merge branding again.

## Product decisions still pending (not auto-changed)

These encode choices only JTN can make, so the script leaves them alone:

* **Draft e-mail sender** — `no-reply@safeexambrowser.org` in
  `SafeExamBrowser.SystemComponents/MailClient.cs`; needs a real JTN mailbox.
* **"Alliance" wording** — the Zoom-proctoring message still speaks of "Examina Alliance
  members" (only its link was repointed); JTN has no such programme.
* **Repository docs** — `README.md` and the `.github` templates are still upstream's.

* **Installer licence** — `Setup/Resources/License.rtf` names Safe Exam Browser and
  ETH Zürich and links to `safeexambrowser.org`. It is the MPL-2.0 notice, so it was left
  as is; say if the link line should go.

## Releases

`branding/Build-Release.ps1` builds, signs and checks the three installers for a version,
and with `-Publish` creates a draft GitHub Release. Steps for installing and releasing are in
[signing/INSTALL-AND-RELEASE.md](./signing/INSTALL-AND-RELEASE.md); the certificate is described in
[signing/SIGNING.md](./signing/SIGNING.md). The version is stamped for the build only, so
`AssemblyInfo.cs` files keep following upstream.
