# deckOS: signed installation

DeckHost is signed with Developer ID and notarized; DeckRemote is signed with the same paid
account and installed by cable (section 4) or from TestFlight (section 5), security.md 14. This
document covers the one-time setup and the migration. The daily update is a single command: `~/deckOS/scripts/install-host.sh --update`.

## 1. One-time setup (Mac)

1. The Developer ID certificate must be in the Keychain:
   `security find-identity -v -p codesigning` shows
   `Developer ID Application: … (6XMZB5TC3G)`. If it is missing, use Xcode > Settings > Accounts >
   team > Manage Certificates > + > Developer ID Application.
2. App-specific password: [account.apple.com](https://account.apple.com) > Sign-In and Security >
   App-Specific Passwords > new password (name: `deckos-notary`). Copy the password.
3. Save the notarytool profile (it asks for the password and writes it to the Keychain; nothing goes into the repo):

   ```sh
   xcrun notarytool store-credentials deckos-notary --apple-id <your Apple ID email> --team-id 6XMZB5TC3G
   ```

## 2. Migrating from the Apple Development copy (once)

The old install is signed with Apple Development and its host key is in the login Keychain. The
Developer ID copy keeps the key in the data protection Keychain, so it generates a new key once
(security.md 4.1 "Migration"). The cost: the iPad pairs again once, and macOS asks for permissions again once.

```sh
cd ~/deckOS && git switch main && git pull --ff-only
./scripts/install-host.sh --new-identity
```

(Pulling by hand first is necessary: the old script does not know `--new-identity`. From then on,
`--update` runs the script it pulled.)

The script builds, signs with Developer ID, creates `build/deckOS-<version>-<commit>.dmg`, notarizes
(a few minutes), staples, installs and opens the app. Then:

1. On the iPad, after a few attempts deckOS says "The identity of the Mac found does not match".
   Settings > **Forget This Mac**.
2. On the Mac, deckOS menu > **Pair Device…**, scan the QR on the iPad, confirm the code.
3. In the Mac menu, remove the old iPad entry from Devices.
4. When asked, grant the Accessibility, Calendar and Automation permissions again. If "Open at Login"
   looks off, turn it on again.

## 3. Verification

- `spctl --assess -vv /Applications/DeckHost.app` → `source=Notarized Developer ID`.
- One more update: `./scripts/install-host.sh --update`. The iPad pairing and the permissions stay;
  the script does not ask for `--new-identity`.

## 4. iPad (DeckRemote)

DeckRemote is signed with the paid team's development profile: it works for the life of the profile
(one year), not 7 days. Connect the iPad by cable or on the same Wi-Fi and unlock it (Developer Mode must be on):

```sh
cd ~/deckOS && ./scripts/install-remote.sh
```

The script finds the iPad, builds with the team's account, checks the profile's team and expiry date
(if it is under 30 days, it treats it as a free-account profile and stops), installs and opens the app.
Later updates: `./scripts/install-remote.sh --update`. Updates with the same team keep the pairing.

If deckOS on the iPad was installed earlier with a different team (a free account), the install is
rejected: delete deckOS on the iPad, run the script again and pair once more (steps 2 and 3 in section 2).
If more than one iPad is reachable, it picks the one connected by cable; otherwise it lists their names and IDs:
`DECKOS_DEVICE=<id> ./scripts/install-remote.sh` (a name works too, but the apostrophe in an iPad name
is often the ’ character).

## 5. iPad and iPhone via TestFlight (no cable)

`scripts/testflight.sh` archives DeckRemote, signs it with the team's Apple Distribution
certificate (Xcode makes it the first time) and uploads it to App Store Connect. The iPad installs
and updates deckOS from the TestFlight app: no cable, no Developer Mode, no profile that ends
after a year. Builds are marked for internal testing only by default, so they go only to members
of the team in App Store Connect and need no beta review (security.md 14). `--external` lifts that
mark for outside testers (section 5.1).

One-time setup (Apple account, on the web):

1. If the bundle ID is not offered in step 2 (earlier builds used the team's wildcard profile):
   [developer.apple.com](https://developer.apple.com/account/resources/identifiers/add/bundleId) >
   Identifiers > **+** > App IDs > App, Explicit `com.efegunay.deckos.remote`, no capabilities.
2. [App Store Connect](https://appstoreconnect.apple.com) > Apps > **+** > New App: platform iOS,
   name `deckOS` (any free name works; it is not published), language English, bundle ID
   `com.efegunay.deckos.remote`, SKU `deckos-remote`, access Full Access.
3. In the app, TestFlight > Internal Testing > **+**: a group (for example `Me`), add yourself,
   turn on automatic distribution so each new build goes to the group.
4. On the iPad: install **TestFlight** from the App Store and sign in with the same Apple account.
   The invite arrives by email; after the first build, the TestFlight app lists deckOS.

Upload (on the Mac, from the clone; signing uses the account in Xcode > Settings > Accounts):

```sh
cd ~/deckOS && ./scripts/testflight.sh --update
```

The build number is the UTC time (`yymmdd.HHMM`), so each upload is higher than the last. After
about 5 to 15 minutes of processing, TestFlight shows the build; with automatic updates on, the
iPad installs it by itself. `--no-upload` only signs and writes the `.ipa` to `build/testflight/`
(a check of the signing). The archive stays in Xcode > Organizer for crash logs.

Optional, an App Store Connect API key instead of the Xcode account (for example on another Mac):
Users and Access > Integrations > App Store Connect API > **+**, role Admin (Xcode's cloud
signing needs it); download the `.p8` once to `~/.appstoreconnect/private_keys/` (`chmod 600`), then

```sh
DECKOS_ASC_KEY_ID=<key ID> DECKOS_ASC_ISSUER_ID=<issuer ID> ./scripts/testflight.sh
```

The key stays on the Mac: it is not in the repo, not in CI secrets and not on the CI runner.

Pairing: the TestFlight build has the same bundle ID and team as the cable install, so it uses the
same Keychain items and the pairing stays when it replaces the cable install. Going back from
TestFlight to `install-remote.sh` works the same way. TestFlight builds expire after 90 days; a
new upload before then (any `--update`) resets that.

### 5.1 External testers (Public Beta)

By default a build is internal only and cannot be added to an external group. For outside testers
(the `Public Beta` group or its public link), upload with `--external`:

```sh
cd ~/deckOS && ./scripts/testflight.sh --update --external
```

(A clone from before 2026-12-12 does not know `--external` yet: `git pull --ff-only` once first.)

The build still goes to the internal group as before. Once per app, in App Store Connect > deckOS >
TestFlight > **Test Information** (left column), fill in:

| Field | Value |
| --- | --- |
| Beta App Description | deckOS turns an iPad or iPhone into a Stream Deck-like controller for your Mac: app launchers, media and volume keys, shortcuts, a live dashboard (Mac stats, weather, calendar, Now Playing, Claude Code usage) and Claude Code permission prompts. The free deckOS Mac app (github.com/efegunay/deckOS/releases) must run on a Mac on the same network. |
| Feedback Email | the address that should get tester feedback |
| Marketing URL | `https://github.com/efegunay/deckOS` |
| Privacy Policy URL | `https://github.com/efegunay/deckOS/blob/main/PRIVACY.md` |
| Beta App Review: sign-in required | off (deckOS has no accounts) |
| Beta App Review: contact | your name, phone and email |
| Beta App Review: notes | see below |

Review notes (paste as is):

> deckOS is a remote control for a Mac and has no account or server. To use it, install the free
> Mac app from https://github.com/efegunay/deckOS/releases/latest on a Mac on the same Wi-Fi,
> open it, choose Pair Device in its menu bar menu, and scan the QR code with the iPad camera,
> then confirm the code. Without a Mac the app shows the pairing screen; that is expected. The
> camera is used only for the pairing QR code; local network access is used only to find and
> connect to the paired Mac.

What to Test (per build, optional): a line about what changed, for example "New page swipe on the
iPhone; please try pairing and the Music page."

Then for each build:

1. After processing, TestFlight > the `Public Beta` group > **Builds** > **+** > pick the build.
   (Or turn on automatic distribution in the group to add each new external build by itself.)
2. The first build of each version goes to **Beta App Review** (usually under a day). Later builds
   of the same version usually skip it. Status shows in the group's Builds list.
3. After approval, testers you invited by email get it. For anyone else: the group > **Public
   Link** > Enable, optionally with a tester limit; share that link.

Builds uploaded without `--external` stay internal only and cannot be added to the group later;
upload again with `--external`. Export Compliance is answered in the app itself
(`ITSAppUsesNonExemptEncryption` is false), so no build waits on that question.

## Notes

- Xcode Run (Debug) is signed with the same team, so it finds the same key (access group,
  security.md 4.1). On the first Run, Xcode registers this Mac with the team and creates a development profile.
- `--skip-notarize`: when there is no network or for a quick test, it signs and installs but makes no .dmg. It
  works on this Mac; do not use it for a copy to give to someone else.
- The old "deckOS host identity" key in the login Keychain is not deleted. You can delete it by hand
  in Keychain Access if you like; the app does not delete it (security.md 4.1).

## CI runner (Mac, retired)

deckOS and Mixr are public (open source, MIT), so their macOS CI runs on GitHub's free hosted
runners. A self-hosted runner must not serve a public repo: a fork PR can change the workflow and
run its own code on that machine. Remove the old runner from the Mac once:

```sh
cd ~/deckOS && ./scripts/ci-runner.sh uninstall
```

`./scripts/ci-runner.sh status` should then show no runner. The script stays only for this removal.

## Releases and in-app updates

The easy install for any Mac: open the latest `deckOS-<version>.dmg` from
[Releases](https://github.com/efegunay/deckOS/releases/latest) and drag
deckOS to Applications. No Terminal, no Xcode. Installed copies update themselves: deckOS Settings > General >
**Check for Updates…** (Sparkle also checks once a day and asks before it installs). Pairings and
permissions stay (security.md 14.2).

To publish a new version (on the Mac, after the PRs are merged):

```sh
cd ~/deckOS && git switch main && git pull --ff-only
./scripts/release-host.sh          # or: ./scripts/release-host.sh 0.3.0
```

It builds and installs on this Mac like `install-host.sh`, then signs the .dmg and the feed and
creates the release. `--dry-run` does everything but publish.

First run, once:

1. `gh auth login` if gh is not signed in. The repo must be public (Sparkle downloads without a
   token); the script stops otherwise.
2. The script makes the Sparkle signing key in the login Keychain and prints how to back it up:
   `build/spm/artifacts/sparkle/Sparkle/bin/generate_keys -x ~/Desktop/sparkle-key.txt`. Put the
   file's text into your password manager, then delete the file. Without the key no later update
   reaches installed copies; to move to another Mac, import it there with `generate_keys -f <file>`.
3. Copies installed before the key existed have no public key and do not update themselves:
   install the first release's .dmg once by hand (or run `install-host.sh` again).
