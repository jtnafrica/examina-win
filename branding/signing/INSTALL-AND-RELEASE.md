# Installing Examina, and building a release

Two audiences: the first part is for whoever installs Examina on a school PC, the second
for whoever builds and publishes a release.

## Part 1 — Installing Examina (pilot build)

### What you need

* A Windows 10 (version 1803 or newer) or Windows 11 PC. Not a virtual machine: exams refuse to start in one.
* An administrator account on that PC.
* The installer from the releases page: <https://github.com/jtnafrica/examina-win/releases>

| File | Use |
|------|-----|
| `Examina_<version>_SetupBundle.exe` | **Recommended.** Picks the right build for the PC and installs the runtimes Examina needs. |
| `Examina_<version>_x64_Setup.msi` | 64-bit Windows, for managed deployment (Group Policy, Intune). Install .NET Framework 4.8 and the Visual C++ 2015-2022 runtime yourself. |
| `Examina_<version>_x86_Setup.msi` | 32-bit Windows, same conditions. |

### The "Windows protected your PC" screen

The pilot build is signed with JTN Africa's own certificate. Windows does not know that
certificate yet, so SmartScreen stops the installer with a blue screen that says
**Windows protected your PC**. This is expected for the pilot.

1. Click **More info**.
2. Check that the publisher line reads **JTN Africa**.
3. Click **Run anyway**.
4. Accept the administrator prompt and follow the installer.

If there is no **More info** link, the PC is managed and blocks unknown publishers: use
the next section instead.

Your browser may also warn that the file "is not commonly downloaded". Choose **Keep**.

### Removing the warning on school PCs

Install the public certificate [`JTNAfrica-CodeSigning.cer`](./JTNAfrica-CodeSigning.cer)
once per PC, before installing Examina. In an administrator PowerShell:

```powershell
Import-Certificate -FilePath JTNAfrica-CodeSigning.cer -CertStoreLocation Cert:\LocalMachine\Root
Import-Certificate -FilePath JTNAfrica-CodeSigning.cer -CertStoreLocation Cert:\LocalMachine\TrustedPublisher
```

For many PCs, push the same file with Group Policy or Intune; [SIGNING.md](./SIGNING.md)
has the steps. Only do this on PCs the school or JTN manages.

### Check the download (optional)

Each release has a `SHA256SUMS.txt`. Compare:

```powershell
Get-FileHash .\Examina_<version>_SetupBundle.exe -Algorithm SHA256
```

### After installing

* Start menu: **Elimusmart Examina**, and in the **Examina** folder **Examina Configuration Tool** and **Examina Reset Utility**.
* Exams are opened from the ElimuSmart **/examina** page with **Open in Examina**. The
  installer registers the `seb://` and `sebs://` links that button uses.
* To remove it: Settings → Apps → **Elimusmart Examina** → Uninstall. An MSI install is listed as **Elimusmart Examina (x64)** or **(x86)**.

## Part 2 — Building and publishing a release

### One-time setup on the build PC

* Visual Studio (or Build Tools) with .NET Framework 4.8 development.
* **WiX Toolset 3.14.** Either install it (needs administrator rights and the .NET 3.5
  feature), or unpack the `WiX` 3.14.1 NuGet package so that its `tools` folder becomes
  `%LOCALAPPDATA%\ExaminaBuildTools\wix\bin`, keeping its `x86` subfolder (`bin\x86\burn.exe`
  is needed for the bundle). The build script looks in `$env:WIX` first, then there.
* **signtool.exe**, from the Windows SDK or from the `Microsoft.Windows.SDK.BuildTools`
  NuGet package unpacked to `%LOCALAPPDATA%\ExaminaBuildTools\sdk`.
* The code-signing certificate **with its private key** in the current user's certificate
  store. [SIGNING.md](./SIGNING.md) explains how to create or import it.

### Build

From a clean working tree on the commit to release:

```powershell
powershell -File ./branding/Build-Release.ps1 -Version 1.0.1 -Thumbprint <thumbprint>
```

The script checks the branding, stamps the version for the build only, builds x64, x86
and the bundle, signs everything, and writes the three installers and `SHA256SUMS.txt`
to `release\1.0.1\`. It stops if a file is unsigned, signed with another certificate, or
has no timestamp.

### Test before publishing

On a PC that is not the build PC if possible:

1. Install with `Examina_<version>_SetupBundle.exe`, going through the SmartScreen step above.
2. File → Properties → Digital Signatures shows **JTN Africa**.
3. The Start menu entries exist, and a `.seb` file shows the Examina icon.
4. Open a test exam from the lobby, finish it, and close Examina.
5. Uninstall and confirm the Start menu entries are gone.

### Publish

```powershell
powershell -File ./branding/Build-Release.ps1 -Version 1.0.1 -Thumbprint <thumbprint> -Publish
```

This creates the GitHub Release `v1.0.1` as a **draft pre-release** with the files
attached. Review it on GitHub and publish it there. Then set `EXAMINA_INSTALLER_URL` on
the ElimuSmart server to the bundle's download address so the lobby links to it.

## Before wide rollout: an OV code-signing certificate

**Status: not bought. Required before Examina is offered to schools JTN does not manage.**
Not required for the pilot.

A self-signed certificate is only trusted on PCs where it was installed by hand or by
policy. Everyone else gets the SmartScreen warning, and on locked-down PCs cannot install
at all.

* Buy an **OV (organisation validation) code-signing certificate** in the name of JTN
  Africa. The issuer checks the company's registration, which takes days, so start early.
* Since 2023 the key must live on a hardware token or in a cloud signing service. A USB
  token cannot be used from GitHub Actions; a cloud service can.
* SmartScreen may still warn for a while after the switch, until the certificate has built
  up reputation through downloads. Ask the issuer what to expect before buying a dearer
  EV certificate for that reason alone.
* When it arrives: put its thumbprint in the build command. Nothing else changes.

Options and rough prices are in [SIGNING.md](./SIGNING.md), "Production options".
