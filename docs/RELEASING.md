# Releasing sMarkdown Editor

Releases are built by the **Release** GitHub Actions workflow
(`.github/workflows/release.yml`). Start it by hand (Actions → Release → Run
workflow) with a version such as `1.0.0`. It builds the universal app, signs it
with your Developer ID certificate, has Apple notarize it, builds a DMG, and
creates a **draft** GitHub release. Publishing the draft runs the **Appcast**
workflow (`.github/workflows/appcast.yml`), which signs the DMG with the Sparkle
key and attaches `appcast.xml` — the feed installed copies read to update
themselves.

Requires a paid Apple Developer Program membership (an individual account issues
Developer ID). The repository is public, so the macOS runner minutes are free.

## One-time setup

### 1. Developer ID Application certificate

Create it on [developer.apple.com](https://developer.apple.com/account/resources/certificates/list),
then in Keychain Access → My Certificates → Control-click it → **Export** → save
as `DeveloperID.p12` with a strong password. Delete the file once the secrets are
set; the certificate stays in your keychain.

### 2. App-specific password for notarization

[account.apple.com](https://account.apple.com) → Sign-In and Security →
App-Specific Passwords → **+** (label it e.g. "sMarkdown notarization").

### 3. Repository secrets

In the repository folder, with the [GitHub CLI](https://cli.github.com).
`gh secret set NAME` with no value prompts, so nothing lands in your shell
history:

```sh
base64 -i DeveloperID.p12 | gh secret set DEVELOPER_ID_P12_BASE64
gh secret set DEVELOPER_ID_P12_PASSWORD
gh secret set NOTARY_APPLE_ID     # your Apple ID e-mail
gh secret set NOTARY_PASSWORD     # the app-specific password from step 2
```

The workflow reads the Apple team id out of the imported certificate, so it is
never stored in the repository. The Quick Look extension needs no provisioning
profile (it is a sandboxed app extension, not a system extension).

### 4. Sparkle update-signing key (EdDSA)

Installed copies install an update only when its EdDSA signature matches the
public key built into the app (`SUPublicEDKey` in `Resources/Info.plist`).
Generate the key pair once, in the repository folder after a build (SwiftPM
downloads Sparkle's tools):

```sh
swift build   # fetches .build/artifacts/sparkle/Sparkle/bin/generate_keys
.build/artifacts/sparkle/Sparkle/bin/generate_keys --account smarkdown
```

It saves the private key in your login keychain (keep it — a lost key means
installed copies cannot update) and prints the public key. Put the printed value
in `Resources/Info.plist` as `SUPublicEDKey` and commit it; the public key is not
secret. Then give the **same** key to the Appcast workflow:

```sh
.build/artifacts/sparkle/Sparkle/bin/generate_keys --account smarkdown -x sparkle-private.key
gh secret set SPARKLE_PRIVATE_KEY < sparkle-private.key
rm sparkle-private.key
```

Use the same `--account` in both commands, or you export a different key. Until
`SUPublicEDKey` is set, the Release workflow stops at "Check the signatures" with
a clear message.

## Making a release

1. Get `main` to the commit you want to ship (the release notes list the commits
   since the last release).
2. Actions → **Release** → Run workflow → enter the version, e.g. `1.0.0` (the
   tag `v1.0.0` is created by the run).
3. When it finishes, a **draft** release appears with
   `sMarkdown-Editor-<version>.dmg`. Review the notes and **publish** it.
   Publishing triggers **Appcast**, which signs the DMG and attaches
   `appcast.xml`.

### Versioning and the update feed

- `CFBundleShortVersionString` is the version you enter; `CFBundleVersion` is
  stamped with the run number so it always increases and Sparkle sees a newer
  build.
- The app checks `<repo>/releases/latest/download/appcast.xml`, so only the
  latest **published** release (never a draft) is offered. The feed URL is
  assembled from the repository at build time, not hardcoded.
- Cadence and behaviour live in `Resources/Info.plist`
  (`SUEnableAutomaticChecks`, `SUScheduledCheckInterval`).

### Building locally (no release)

```sh
make run                  # build + open; the updater is disabled in Debug builds
./Scripts/make-app.sh     # the bundle CI builds, without version/feed stamping
```

Local builds are signed ad-hoc if no Developer ID is present and are not
notarized, so a copy downloaded elsewhere is refused by Gatekeeper.
