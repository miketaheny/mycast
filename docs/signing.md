# Signing

## Mycast Apple development signing

The personal Mycast fork uses **AppleDevelopment** for a provisioned local build. Debug and Release
retain the upstream signing settings described below. AppleDevelopment keeps `com.mycast.app.dev`,
so its data remains in the same development channel; changing the signing identity can require renewed
macOS privacy grants.

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project Tinycast.xcodeproj -scheme Tinycast -configuration AppleDevelopment \
  -derivedDataPath build/DerivedData build
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  node Scripts/check-apple-intelligence.mjs \
  build/DerivedData/Build/Products/AppleDevelopment/Mycast.app --mode signing
```

The main app target selects `Mycast Dev Development` through `MYCAST_DEVELOPMENT_PROFILE` and uses
the existing Apple Development certificate for team `8HN43DU2A9`. The profile setting belongs only to
the main app target, never to embedded helpers. Keep private keys, downloaded profiles, and signing
metadata outside the repository.

### Private Cloud Compute prerequisite

PCC requires the `com.apple.developer.private-cloud-compute` managed entitlement in **both** the app's
signature and its matching provisioning profile. An ad-hoc signature, SDK symbol availability, or a
profile issued for another application does not grant access. Confirm the account still meets
[Apple's eligibility requirements](https://developer.apple.com/private-cloud-compute/).

As verified on November 4, 2026, Mycast Dev is registered and has a Mac development profile, but that
profile **does not grant PCC**. Apple's public App Store Connect API rejects enabling
`PRIVATE_CLOUD_COMPUTE`, although it returns that capability for existing approved apps. The Apple
Developer portal sign-in returned HTTP 503 during setup. Enable the managed capability for
`com.mycast.app.dev` in the portal when available, then regenerate and install its development profile.
Do not set the PCC entitlement on a build using the current ordinary development profile.

After a matching profile grants PCC, build AppleDevelopment with
`MYCAST_APP_ENTITLEMENTS=Tinycast/Tinycast-PCC.entitlements` and, if its name changes,
`MYCAST_DEVELOPMENT_PROFILE="<the regenerated profile name>"`. Verify the resulting artifact:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  node Scripts/check-apple-intelligence.mjs \
  build/DerivedData/Build/Products/AppleDevelopment/Mycast.app --mode pcc
```

This checks the bundle, certificate, profile, device, SDK, runtime, and entitlement. It does not make a
model request. Complete the app's synthetic PCC verification before enabling user-content processing.

### Siri AI developer preview prerequisite

The custom-tool preview requires the macOS 27.3 SDK, a physical Mac running macOS 27.3 or later, and
a development-signed build. Build the preview annotations with `SIRI_AI_PREVIEW` only when that SDK
is selected. The installed Xcode 27.1/macOS 27.0.1 combination can build the base integration, but cannot
validate the new preview's compiler metadata or runtime behavior. Xcode 27.3 beta can run on macOS
26.6 or later; installing the compiler alone does not upgrade the running operating system.

```sh
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer \
  node Scripts/check-apple-intelligence.mjs \
  build/DerivedData/Build/Products/AppleDevelopment/Mycast.app --mode siri
```

The preview does not need a separate Siri entitlement. Test signed physical-device actions and Siri
Evaluations separately; passing this prerequisite check is not functional acceptance. See
[Apple's preview requirements](https://developer.apple.com/documentation/appintents/siri-ai-developer-preview)
and [Xcode 27.3 requirements](https://developer.apple.com/documentation/xcode-release-notes/xcode-27_3-release-notes).

## Upstream Tinycast signing

Tinycast is signed with a **stable self-signed identity** called `Tinycast Self-Signed`. Keeping the
_same_ identity on every build is what makes macOS remember the Accessibility permission across
rebuilds and updates — ad-hoc signing changes every build and macOS forgets the grant.

An Apple Developer ID certificate now exists, but nothing is signed with it yet. Why that switch is
staged rather than immediate is [below](#the-developer-id-migration).

You create this identity **once**. The same identity is used for:

- **local dev builds** — so Accessibility persists while you develop (the Xcode project signs with it), and
- **CI releases** — exported into two GitHub secrets the release workflow imports.

## 1. Create the `Tinycast Self-Signed` identity (once)

Run these in a terminal. They generate a self-signed code-signing certificate and import it into your
login keychain:

```sh
# Generate a self-signed code-signing cert (10-year, codeSigning use).
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -keyout /tmp/tc-key.pem -out /tmp/tc-cert.pem \
  -subj "/CN=Tinycast Self-Signed" \
  -addext "basicConstraints=critical,CA:false" \
  -addext "keyUsage=critical,digitalSignature" \
  -addext "extendedKeyUsage=critical,codeSigning"

# Bundle it as a .p12 (the non-empty password keeps `security import` happy).
openssl pkcs12 -export -inkey /tmp/tc-key.pem -in /tmp/tc-cert.pem \
  -name "Tinycast Self-Signed" -out /tmp/tc.p12 -passout pass:tinycast

# Import into the login keychain so codesign can use it without prompting.
security import /tmp/tc.p12 -k ~/Library/Keychains/login.keychain-db \
  -P tinycast -A -T /usr/bin/codesign

rm -f /tmp/tc-key.pem /tmp/tc-cert.pem /tmp/tc.p12
```

Verify it's there:

```sh
security find-identity -p codesigning | grep "Tinycast Self-Signed"
```

Now local builds (Xcode, VS Code F5, `xcodebuild`) sign with it, and you grant Accessibility once.

## 2. Generate the CI secrets

The release workflow needs the same identity as two repo secrets. Export it, base64-encode it, and
pick a password:

```sh
# Pick a random password for the exported bundle.
P12_PASSWORD="$(openssl rand -base64 24)"; echo "password: $P12_PASSWORD"

# Export the identity (approve the keychain dialog if asked) and base64-encode it.
security export -t identities -f pkcs12 \
  -k ~/Library/Keychains/login.keychain-db \
  -P "$P12_PASSWORD" -o /tmp/signing.p12
base64 -i /tmp/signing.p12 | tr -d '\n' > /tmp/signing.p12.base64
rm -f /tmp/signing.p12
```

Then set the two secrets on the repo (via `gh`, authed as the repo owner, or paste them in the GitHub
UI under **Settings → Secrets and variables → Actions**):

```sh
gh secret set SIGNING_P12_BASE64   --repo abue-ammar/tinycast < /tmp/signing.p12.base64
gh secret set SIGNING_P12_PASSWORD --repo abue-ammar/tinycast --body "$P12_PASSWORD"
rm -f /tmp/signing.p12.base64   # holds your private key — delete it
```

If you ever lose the secrets, just re-run this section — as long as the `Tinycast Self-Signed`
identity is still in your keychain, the exported identity is the same, so users are unaffected. If you
lose the identity entirely, recreate it (step 1) and re-do this; existing users will re-grant
Accessibility once on their next update, then it's stable again.

## Hardened runtime

**Release only**, on both targets: `ENABLE_HARDENED_RUNTIME: YES`, which notarization requires. Debug
must stay without it — hardened runtime turns on library validation, and Xcode's
`Tinycast Dev.debug.dylib` is refused at launch because a self-signed identity carries no Team ID for
the loader to match. The flag is not part of the designated requirement, so turning it on costs no
Accessibility grant. Each entitlement in `Tinycast/Tinycast.entitlements` earns its place:

| Entitlement | Without it |
| --- | --- |
| `com.apple.security.cs.allow-jit` | JavaScriptCore cannot JIT, and every extension command runs on the interpreter |
| `com.apple.security.automation.apple-events` | Every Apple event is refused with `-1743` and no prompt — Get Info, the Finder selection an extension reads, and the System Events–driven system actions all die silently |
| `com.apple.security.device.camera` | The camera prompt never appears and access resolves as denied |
| `com.apple.security.personal-information.calendars` | `requestFullAccessToEvents()` returns `false` in milliseconds with no dialog, and Tinycast never appears under System Settings › Calendars |

**A usage string is not enough under the hardened runtime.** `tccd` checks the matching entitlement
*before* it prompts, and without it logs "requires entitlement … but it is missing" and denies on the
spot — no dialog, no error, status still `.notDetermined`. A grant saved before the hardened runtime
arrived keeps working, since `tccd` does not re-check it, which is why this surfaces only on fresh
installs. Adding a protected resource therefore means adding its usage string *and* its entitlement.

`RESOURCE_ENTITLEMENTS` in `Scripts/verify-signature.sh` maps every protected resource's usage string
to its entitlement, including resources Tinycast does not use. That grants nothing — only
`Tinycast.entitlements` does, and a row whose usage string `Info.plist` doesn't declare is skipped. It
is there so a future feature that adds the usage string but forgets the entitlement fails the release
instead of shipping a prompt that can never appear.

Nothing else is needed: the only `dlopen` is Apple's own IOBluetooth, so library validation is left
on, and `node`, `ray` and shell commands are separate processes it never reaches. Bluetooth has no
hardened-runtime entitlement.

`./Scripts/verify-signature.sh <path-to-.app>` asserts all of this — the runtime flag on the app *and*
on `Contents/Helpers/ClipboardTextHelper`, an intact nested seal, no `get-task-allow`, and an
entitlement for every usage string `Info.plist` declares. Both release jobs run it before packaging:
a nested binary missing the runtime flag is the most common notarization rejection, and a usage string
missing its entitlement ships a permission that can never be granted.

## The Developer ID migration

`BundleSignature` already accepts a bundle signed by the Tinycast team under Apple's Developer ID
chain, even though releases are still signed with `Tinycast Self-Signed`. That is deliberate and
staged: the updater compares signatures before it installs, so the code that trusts the new identity
has to reach users *before* the first build carrying it. Until the switch it also accepts the running
app's own leaf, which is the only thing a copy installed earlier knows how to check.

The requirement pins the team rather than the certificate, so a Developer ID renewal strands nobody.
It deliberately omits the `notarized` keyword — that resolves a ticket through `syspolicyd` or the
network, and the updater verifies in a cache directory Gatekeeper has never assessed, so an offline
Mac would refuse a bundle the chain already proves is ours.

**The Developer ID identity stays a CI-only fact.** When the switch happens it is named on the
release workflow's `xcodebuild` line and nowhere else: `project.yml` keeps signing with
`Tinycast Self-Signed`, so a contributor keeps building with the one they created in §1 — same name,
their own key, never shared. Nothing about local development changes.

**Keep `Tinycast Self-Signed` in the login keychain after the switch.** It is the only way to ship a
build that a copy predating the migration could still install.

## Quarantine (separate from signing)

macOS quarantines anything downloaded from the internet, and Gatekeeper blocks even a correctly
self-signed app with an "unverified developer" warning. The Homebrew cask runs
`xattr -dr com.apple.quarantine` in `postflight`, so **brew users never touch it**. People who
download the DMG directly clear it once by hand.
