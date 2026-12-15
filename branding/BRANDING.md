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
* **`SEB` (whole word only) → `Examina`**

Applied to display text in:

* `SafeExamBrowser.I18n/Data/*.xml` — runtime localization (`<Entry>` text)
* `SebWindowsConfig/SEBUIStrings*.resx` — config-tool dialog strings (`<value>` text)
* `SebWindowsConfig/SebWindowsConfigForm.Designer.cs` + `SebWindowsConfigForm.cs`
  — config-tool UI labels, tooltips, status bar (inside C# string literals only)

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

## Automatic upstream release pull requests

The workflow [`upstream-release.yml`](../.github/workflows/upstream-release.yml) runs
[`Sync-Upstream.ps1`](./Sync-Upstream.ps1) every day and on manual dispatch
(Actions → *Upstream Release* → *Run workflow*, optionally with a tag).

What it does:

1. Reads upstream's latest release that is neither a pre-release nor a draft. If it is
   already merged into `branding/examina`, or a branch / pull request `upstream/<tag>`
   already exists, it stops and changes nothing.
2. Creates `upstream/<tag>` from `branding/examina` and merges the release. Before merging
   it runs `Rebrand.ps1` on copies of the release and of the merge base, so branding text
   never causes a conflict and nothing from either side is thrown away.
3. Re-applies the rebrand and runs `Rebrand.ps1 -Check`. **If the check is not clean the
   run fails and nothing is pushed.**
4. Pushes `upstream/<tag>` and opens a pull request into `branding/examina`. It never
   pushes to `branding/examina`.

If real code conflicts remain, the files are committed with their conflict markers and
the pull request is opened as a **draft** that lists them. Check the branch out, resolve
them, re-run `Rebrand.ps1` and `Rebrand.ps1 -Check`, then mark it ready.

Expect conflicts on patch releases: upstream tags them on a release branch (for example
`3.10.x`) that carries back-ported fixes, while this fork follows upstream `master`, where
the same fixes exist as different commits.

Setup, once:

* The schedule only runs from the repository's default branch, so the workflow file must
  reach `master`. Manual dispatch has the same requirement.
* Settings → Actions → General → *Allow GitHub Actions to create and approve pull
  requests* must be on.
* If an upstream release changes files under `.github/workflows`, the default token may
  not push it. Add a personal access token with the `workflow` scope as the repository
  secret `UPSTREAM_SYNC_TOKEN`; the workflow uses it when present.

Try it locally without pushing anything (needs a clean working tree):

```powershell
powershell -File ./branding/Sync-Upstream.ps1 -NoPush
```

## Product decisions still pending (not auto-changed)

These encode choices only JTN can make, so the script leaves them alone:

* Default **Start URL** — currently upstream `https://www.safeexambrowser.org/start`
  (`SafeExamBrowser.Configuration/ConfigurationData/DataValues.cs`).
* **External links** in a few runtime strings: `safeexambrowser.org/download`,
  `github.com/safeexambrowser`, `safeexambrowser.org/alliance`.
* **Copyright / attribution** wording (keep MPL-2.0 notice, add JTN).
