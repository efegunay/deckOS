# deckOS

Stream Deck-like controller: Mac host (DeckHost) and iPad remote (DeckRemote).

## Install DeckHost on the Mac (no Xcode needed to run it)

Needs macOS 14.2+, Xcode 16+ signed in to the team's Apple account (Xcode > Settings >
Accounts) and XcodeGen (`brew install xcodegen`). Xcode is only used to build; it can stay
closed.

```sh
git clone https://github.com/efegunay/deckOS.git ~/deckOS
~/deckOS/scripts/install-host.sh            # build, install to /Applications, open
~/deckOS/scripts/install-host.sh --update   # later: pull main, rebuild, reinstall
```

The script signs with the same team and identity as an Xcode Run, so the installed copy keeps
the host key (the paired iPad keeps working) and macOS permissions. To start DeckHost at login,
turn on **Girişte aç** in its menu. Delete old Xcode builds (Xcode > Product > Clean Build Folder)
so Spotlight does not open a stale copy.
