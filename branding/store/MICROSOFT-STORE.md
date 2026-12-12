# Microsoft Store submission kit — Examina (JTN Africa)

Decisions locked for this submission:

- **Account type:** Company (publisher shows **JTN Africa**)
- **Package type:** **EXE/MSI (unpackaged / Win32)** — NOT MSIX.
  Examina installs a Windows service, runs as admin, terminates prohibited processes,
  and locks the desktop. MSIX sandboxing forbids all of that, so MSIX is not an option.
  The Store will host and deliver the existing WiX installer; the app installs with
  full privileges exactly as a direct download would.

---

## Phase 1 — Create the company developer account (you, in the portal)

Registration is **free** (company fee removed May 2026). I can't do this step — it
needs JTN's identity/business documents and signed agreements.

1. Go to **https://storedeveloper.microsoft.com** (use the NEW flow — the legacy
   Partner Center entry can still show a paid flow).
2. Sign in with the Microsoft/Entra account that should own the JTN Africa publisher.
3. Choose **Company** account.
4. **Publisher display name:** `JTN Africa`  ← this is what buyers see on the listing.
5. Complete **business verification**: legal business name, address, and a
   **D-U-N-S number** (free from Dun & Bradstreet; allow a few days if JTN doesn't
   have one yet) + domain/email verification.
6. Accept the App Developer Agreement.

> Timeline note: verification is the long pole (D-U-N-S + review can take days).
> Start this first; everything else can proceed in parallel.

## Phase 2 — The publisher page (your Store brand)

The "org page" on the Store is your **publisher profile**. Fill these in Partner Center
→ Account settings:

| Field | Value |
|-------|-------|
| Publisher display name | `JTN Africa` |
| Publisher website | <!-- TODO: https://jtnafrica.com --> |
| Support contact email | <!-- TODO: support@jtnafrica.com --> |
| Privacy policy URL | **Required** — see Phase 4 |

## Phase 3 — Reserve the app + listing content

1. Partner Center → **Apps and games → New product → EXE or MSI app**.
2. **Reserve the name:** `Examina` (fallbacks if taken: `ElimuSmart Examina`,
   `Examina Exam Browser`).
3. Listing content (draft — edit freely):

**Name:** Elimusmart Examina

**Short description (≤ ~100 chars):**
> Secure, locked-down browser for fair online exams.

**Description:**
> Elimusmart Examina is a secure exam browser that turns a Windows PC into a locked-down
> assessment workstation. During an exam it restricts the computer to the test, blocks
> prohibited applications and shortcuts, and helps examiners run fair, proctored online
> tests. Examina is built on the open-source Safe Exam Browser project and is maintained
> by JTN Africa as part of the ElimuSmart family of education products.

**Category:** Education (secondary: Productivity)

**Keywords/search terms:** exam browser, secure exam, lockdown browser, proctoring,
online exam, assessment, ElimuSmart, Examina

**Age rating:** complete the IARC questionnaire (Examina itself is a tool → expected
rating: all ages / 3+; confirm via the questionnaire).

**Screenshots (1366×768 or 1920×1080 PNG, ≥1 required):**
- [ ] Splash / start screen (brand visible)
- [ ] Config tool — General tab
- [ ] An exam in progress (locked-down browser)
- [ ] Lock/quit dialog

**Store logo:** 300×300 PNG (use the ElimuSmart mark).

## Phase 4 — Required legal pages (host these, then link them)

The Store will not certify without a reachable **privacy policy URL**.

- [ ] Publish a privacy policy (template: [`PRIVACY.md`](./PRIVACY.md)) at a public URL.
- [ ] Publish support/contact info.
- Note the **MPL-2.0** basis: Examina derives from Safe Exam Browser (© ETH Zürich).
  Keep that attribution in About/License screens (already present in-app).

## Phase 5 — Package & submit the installer

1. Build the release installer bundle (WiX) from the repo:
   - `Setup/` (MSI) and `SetupBundle/` (bootstrapper EXE) — see `appveyor-release.yml`
     for the exact release build steps.
2. **Code-sign** the EXE/MSI with an Authenticode certificate in **JTN Africa's** name
   (OV or EV). Unsigned installers that modify the system/install a service will be
   SmartScreen-flagged and will likely fail certification.
3. In the EXE/MSI submission, provide:
   - The signed installer URL/upload,
   - **Silent install / uninstall switches**, install-detection (product code / registry
     key the Store uses to confirm success),
   - App-install metadata (version, architecture = x86).
4. Submit for certification.

## ⚠️ Certification risk to plan for

Examina kills processes, installs a service, and locks the desktop — behavior that
overlaps with what Store policy scrutinizes (and what some AV/SmartScreen heuristics
flag). To de-risk:

- Sign everything (Phase 5.2).
- In the submission **notes to certification**, state plainly that this is a
  **proctored-exam lockdown browser**, these capabilities are the intended function,
  and it's based on the established open-source Safe Exam Browser.
- Be ready for a manual review / follow-up questions.

---

## What I can do next (just ask)

- Draft `PRIVACY.md` + a support page.
- Verify the WiX release installer actually builds here and produce the signed-package
  checklist (needs the signing cert — yours to provide).
- Capture the 4 listing screenshots from a running build.
- Swap the stale `SetupBundle/Resources/Logo.png` (still the old SEB globe/key) for the
  ElimuSmart mark.
