# Code signing — Elimusmart Examina

Signing is **parameterized and merge-safe**: there is no hardcoded certificate. The
thumbprint is supplied at build time, and if none is supplied, signing is skipped
(unsigned builds still succeed).

## How it's wired

| Where | Signs | Reads |
|-------|-------|-------|
| `Setup/Sign.ps1` | every `.exe`/`.dll` in the app output dirs | env `SIGNING_THUMBPRINT` (+ `SIGN_MACHINE_STORE=1` → `/sm`) |
| `Setup/Setup.wixproj` (`SignCabs`, `SignMsi`) | the MSI + cabs | MSBuild `-p:SigningThumbprint=…` (+ `-p:SignMachineStore=true` → `/sm`) |
| `SetupBundle/SetupBundle.wixproj` (`SignBundleEngine`, `SignBundle`) | burn engine + `SetupBundle.exe` | same MSBuild property |

All use SHA-256 + DigiCert timestamping, so signatures stay valid after the cert expires.

## Option A — self-signed cert (free; for JTN-managed / exam machines)

Publicly-trusted signing costs money. For machines **JTN or partner schools control**,
a self-signed cert deployed to the fleet is trusted and free.

### 1. Generate the cert (once, on a secure machine — keep the .pfx safe)
```powershell
$cert = New-SelfSignedCertificate -Type CodeSigningCert `
  -Subject "CN=JTN Africa, O=JTN Africa, C=KE" `
  -CertStoreLocation Cert:\CurrentUser\My -KeyAlgorithm RSA -KeyLength 3072 `
  -HashAlgorithm SHA256 -KeyExportPolicy Exportable -NotAfter (Get-Date).AddYears(5)
$cert.Thumbprint          # use this when building

Export-Certificate -Cert $cert -FilePath JTNAfrica-CodeSigning.cer          # public — for deployment
$pw = ConvertTo-SecureString "<strong-password>" -AsPlainText -Force
Export-PfxCertificate -Cert $cert -FilePath JTNAfrica-CodeSigning.pfx -Password $pw  # PRIVATE — never commit
```

> Releases from 1.0.1 are signed with the self-signed cert whose **public** half is
> [`JTNAfrica-CodeSigning.cer`](./JTNAfrica-CodeSigning.cer) (SHA-1 thumbprint
> `792E8FC9691631CEA610197E6534CCE8C98DB363`, valid to December 2031). It replaces the
> earlier pilot cert `2120D06F…`, whose private key was not available; PCs that trusted
> the old `.cer` must import this one. The private key is on the release build PC only:
> export a password-protected `.pfx` backup and keep it out of the repo.

### 2. Build signed
Use [`branding/Build-Release.ps1`](../Build-Release.ps1), which runs the sequence below in
the right order and verifies every signature; see
[INSTALL-AND-RELEASE.md](./INSTALL-AND-RELEASE.md). The manual equivalent:

`signtool` must be on PATH (Windows SDK, or the `Microsoft.Windows.SDK.BuildTools` NuGet).
Build the **whole solution per platform** (so the app compiles before signing), then the
installers, e.g.:
```powershell
$env:SIGNING_THUMBPRINT = "<thumbprint>"
# x64 MSI, x86 MSI, then the bundle — see the repo's build notes for the exact sequence.
msbuild SafeExamBrowser.sln -t:Setup       -p:Configuration=Release -p:Platform=x64 -p:SigningThumbprint=$env:SIGNING_THUMBPRINT
msbuild SafeExamBrowser.sln -t:Setup       -p:Configuration=Release -p:Platform=x86 -p:SigningThumbprint=$env:SIGNING_THUMBPRINT
msbuild SafeExamBrowser.sln -t:SetupBundle -p:Configuration=Release -p:Platform=x86 -p:SigningThumbprint=$env:SIGNING_THUMBPRINT
```
Add `-p:SignMachineStore=true` (and `SIGN_MACHINE_STORE=1`) if the cert lives in the
LocalMachine store (e.g. a production HSM/token).

### 3. Deploy the cert so the fleet trusts it (removes "unknown publisher")
Distribute `JTNAfrica-CodeSigning.cer` to the target machines' **Trusted Root
Certification Authorities** *and* **Trusted Publishers** stores.

**Group Policy (domain):** Computer Configuration → Policies → Windows Settings →
Security Settings → Public Key Policies → import the `.cer` into both *Trusted Root
Certification Authorities* and *Trusted Publishers*.

**Intune (MDM):** create two **Trusted certificate** configuration profiles pointing at
`JTNAfrica-CodeSigning.cer` — one targeting the Root store, one the Trusted Publishers
store — and assign to the device group.

**Single machine (test):**
```powershell
Import-Certificate -FilePath JTNAfrica-CodeSigning.cer -CertStoreLocation Cert:\LocalMachine\Root
Import-Certificate -FilePath JTNAfrica-CodeSigning.cer -CertStoreLocation Cert:\LocalMachine\TrustedPublisher
```

After deployment, signed Examina installs/runs on those machines with **no SmartScreen /
unknown-publisher prompts**. On un-managed PCs, a self-signed cert is still untrusted —
use a purchased **EV** cert or **Azure Trusted Signing** for public distribution.

## Production options (paid, publicly trusted)
- **OV or EV code-signing cert** (roughly $250–500/yr, HSM/token). Prices and SmartScreen
  behaviour change; confirm both with the issuer before buying.
- **Azure Trusted Signing** (~$10/mo, cloud; check that it is offered to organisations
  registered in Kenya) — change the signtool commands to
  `/dlib <AzureCodeSigning.dll> /dmdf <metadata.json>` instead of `/sha1 <thumbprint>`.
- For CI, use a **cloud HSM** (DigiCert KeyLocker, SSL.com eSigner, Azure Trusted Signing) —
  a USB token can't be used in cloud build agents.
