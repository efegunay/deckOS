# deckOS

Stream Deck-like controller: Mac host (DeckHost) and iPad remote (DeckRemote).

Setup, pairing and a test checklist for every feature (Turkish): [docs/setup-and-testing.md](docs/setup-and-testing.md).

## Install DeckHost on the Mac (no Xcode needed to run it)

Needs macOS 14.2+, Xcode 16+ signed in to the team's paid Apple account (Xcode > Settings >
Accounts), the Developer ID Application certificate, a `notarytool` profile and XcodeGen
(`brew install xcodegen`). One-time setup and the move from an Apple Development build:
[docs/release.md](docs/release.md).

```sh
git clone https://github.com/efegunay/deckOS.git ~/deckOS
~/deckOS/scripts/install-host.sh            # build, sign (Developer ID), notarize, install, open
~/deckOS/scripts/install-host.sh --update   # later: pull main, rebuild, reinstall
```

The host key lives in the data protection Keychain under the team's access group, so updates
keep it and the paired iPad keeps working. To start DeckHost at login, turn on **Girişte aç**
in its menu. Delete old Xcode builds (Xcode > Product > Clean Build Folder)
so Spotlight does not open a stale copy.

## Install DeckRemote on the iPad

With the iPad connected (cable or same Wi-Fi) and unlocked: `~/deckOS/scripts/install-remote.sh`
(later `--update`). It signs with the team's paid account, so the app runs for a year, not 7 days.
