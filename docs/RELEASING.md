# Releasing Crux

The release workflow (`.github/workflows/release.yml`) builds the app on GitHub's Macs, signs it for the App Store and
uploads it to App Store Connect. The build then appears in TestFlight, which installs it on your iPhone or iPad.

No registered device is needed, nor a Mac of your own. `tools/release/asc.py` uses the App Store Connect API key to make
an Apple Distribution certificate and an App Store provisioning profile for each build, and removes them when the build
is uploaded. Builds already uploaded are not affected: Apple signs what it distributes with its own certificate.

This repository is public, and so are the workflow's logs: the account holder's name and the team ID are kept out of
them, GitHub hides the secrets, and nothing from the build is published.

## Once

1. **Bundle identifier.** Register one you own, such as `com.yourname.crux`: developer.apple.com › Certificates,
   Identifiers & Profiles › Identifiers › + › App IDs › App, with an explicit bundle ID and no extra capabilities.
2. **App record.** App Store Connect › Apps › + › New App: platform iOS, a name, English, that bundle ID, and any SKU
   (such as `crux`). The name must be unique on the App Store; if "Crux" is taken, use a longer one such as "Crux
   Footwork". The home screen still says Crux.
3. **API key.** App Store Connect › Users and Access › Integrations › App Store Connect API: a team key with the
   **Admin** role (making signing certificates and profiles needs it). Orion's key works for Crux too. Download the `.p8`
   file (it can be downloaded only once), and note its key ID and the issuer ID shown above the keys.
4. **Repository secrets.** github.com › the repository › Settings › Secrets and variables › Actions › New repository
   secret. Never paste the key anywhere else.

   | Secret | Value |
   | --- | --- |
   | `CRUX_BUNDLE_ID` | the bundle identifier |
   | `ASC_KEY_ID` | the key ID |
   | `ASC_ISSUER_ID` | the issuer ID |
   | `ASC_KEY_P8` | the whole contents of the `.p8` file, including the BEGIN and END lines |
   | `APPLE_TEAM_ID` | optional: your team ID; without it, the release reads it from the signing certificate |

5. **TestFlight.** App Store Connect › your app › TestFlight › Internal Testing › +: create a group, turn on automatic
   distribution, and add yourself. Internal testers get each build once Apple has processed it, without review.
6. **On a Mac.** Put the same bundle identifier and your team in `ios/Config/Local.xcconfig` (not committed), so builds
   from Xcode match: `CRUX_BUNDLE_ID = com.yourname.crux` and `CRUX_TEAM = YOURTEAMID`.

## Each build

- Commit with `[testflight]` in the message and push: once CI's checks pass (a few minutes), the build goes to TestFlight.
  With `[ios]` too, CI also runs the simulator tests first.
- Or run **Actions › Release to TestFlight › Run workflow**, which can also set the version shown on the App Store.
- Or push a tag such as `v1.0.0`.

The build number is when the build was made, in UTC (`20261201.2215`), so it always goes up; the version is
`CRUX_VERSION` in `ios/Config/Crux.xcconfig`. Settings in the app shows both. In TestFlight, each build's "What to Test"
says which commit it's from and the latest changes.

A build takes about ten minutes; then Apple processes it, often within half an hour, and emails you when it's ready. On
the iPhone or iPad, install **TestFlight** from the App Store, sign in with your Apple Account, accept the invitation, and
install Crux. TestFlight builds work for 90 days; each new build replaces the last.

## If it fails

The run's page shows the step that failed and its errors.

- *Missing repository secrets*: the first step lists which.
- *App Store Connect refused the API key (401)*: one of `ASC_KEY_ID`, `ASC_ISSUER_ID` or `ASC_KEY_P8` is wrong, or the
  key was revoked.
- *The API key isn't allowed to do this (403)*: the key needs the Admin role.
- *No app in App Store Connect has the bundle ID*: create the app record (step 2), with exactly the bundle ID in
  `CRUX_BUNDLE_ID`.
- *Apple didn't make a distribution certificate*: the team has as many as it may. Revoke one it no longer uses in
  Certificates, Identifiers & Profiles › Certificates, then run it again.
- After a run that stopped midway, a certificate and a profile named "Crux release …" may be left in your account; the
  last step removes them, and says so if it couldn't.
