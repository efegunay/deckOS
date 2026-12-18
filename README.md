# deckOS

A Stream Deck-like controller built from an iPad or iPhone and a Mac. **DeckHost** runs in the Mac
menu bar and does the work; **DeckRemote** turns the iPad or iPhone into a grid of keys, faders and
live tiles that control the Mac over your local network (or over a VPN when you are away). Every
page has its own layout for iPad and iPhone, portrait and landscape, and the pages sit in five tabs:
**Home**, **AI**, **App**, **Audio** and **Deck**.

![Home page on iPhone and iPad, portrait and landscape](docs/images/home.webp)

> Screenshots in this README are design previews of the interface, not captures of the app, so
> some details differ. Labels in this README use the English UI names.

## Contents

- [Features](#features)
- [Mac app: Settings and page editor](#mac-app-settings-and-page-editor)
- [Requirements](#requirements)
- [Install](#install)
- [Usage](#usage)
- [Troubleshooting](#troubleshooting)
- [Documentation](#documentation)
- [Repository layout](#repository-layout)

## Features

### Five tabs

| Tab | What it holds |
|---|---|
| **Home** | Live status: a **Needs You** list (Claude Code, Codex and Antigravity sessions waiting for you), activity rings, Now Playing, Mac stats, calendar and weather |
| **AI** | Claude Code, Codex and Antigravity: usage rings, sessions, permission prompts, replies and new sessions (Antigravity: usage rings and sessions only). With two or more on the Mac a switch flips between them; each keeps its own colours |
| **App** | A page for the app in front on the Mac: FL Studio or Ableton Live mixer, or meeting keys while a call runs. Hidden when there is nothing to show; **Stay on This Page** pins it |
| **Audio** | Per-app volume, mute and output through Mixr, and the Music card (Mixer is hidden without Mixr) |
| **Deck** | Your keys: apps, shortcuts, Apple Shortcuts, system and media keys, and the Apps page |

On the iPad the tabs are at the top; on the iPhone they are an icon tab bar at the bottom (in landscape
in the title bar). An earlier default moves to these tabs by itself; a config you edited moves with Settings →
**General** → **Layout** → **Use New Layout…** (backup first; your own keys move to Deck; [docs/config.md](docs/config.md),
"Use New Layout").

### Deck keys

![Deck page: app keys, media keys and system keys](docs/images/deck.webp)

A grid of keys, faders and rotaries per page, in four layouts: iPad landscape (5 × 3), iPad portrait
(3 × 5), iPhone portrait (4 × 6) and iPhone landscape (5 × 3). Pages are edited in the Mac's visual
page editor or in `config.json` ([docs/config.md](docs/config.md)):

- **Apps:** open or switch to an app (real app icons), optionally on a chosen display.
- **Keyboard shortcuts**, sent to the app in front or to an app you choose, and **Apple Shortcuts** (including home automation through Shortcuts).
- **System actions:** lock screen, sleep, quit all apps, log out, restart, shut down. The
  irreversible ones ask for confirmation on the Mac first.
- **Media keys:** previous, play/pause, next.
- **Pages:** go to a page, back, next, previous; swipe between pages (the tab bar also switches
  pages: at the top on the iPad, icons at the bottom on the iPhone); the **…** menu stays on this page, shows all pages or opens settings.
- **Dynamic pages:** host-generated **Apps** (open apps, quit, move windows between displays) and
  **Audio** (per-app volume, mute and output device through Mixr) pages.
- **Auto pages:** switch page automatically when Claude Code is waiting for you, when an app comes
  to the front or when music starts; return to the home page after idle time.

![Apps page: open apps, quit and move windows](docs/images/apps.webp)

### Dashboard tiles

A key with a `show` field becomes a live tile that shows data from the Mac. Tiles can span several
cells, and several tiles can share one cell as a **smart stack** (swipe to flip, like iPadOS).

| Tile | Shows |
|---|---|
| `home.needsYou` | Claude Code and Codex sessions waiting for you, then turns that just ended |
| `clock` | Lock Screen-style clock with a short status line (Claude usage, waiting prompts, music) |
| `media.nowPlaying` | Now Playing card for Music or Spotify, with cover, progress and controls |
| `weather` | Temperature, hourly strip and 7-day forecast (Open-Meteo) |
| `calendar.next` | Today and the next events with a countdown |
| `mac.cpu`, `mac.gpu`, `mac.memory`, `mac.network` | Usage with a two-minute chart |
| `mac.topApps` | The apps using the most CPU in the last minute |
| `push` | A value that your own script, Shortcut or cron job pushes to the Mac |

![Mac stats and top CPU apps (a stack on Home)](docs/images/status.webp)

![Music page: Now Playing card](docs/images/music.webp)

### Claude Code and Codex

![Claude page: usage rings and sessions](docs/images/claude.webp)

- **Activity rings:** the 5-hour limit, the weekly limit and the active session's context as three
  nested rings, like the Fitness app.
- **Usage limits:** Claude's 5-hour and weekly limits as single rings with a pace notch (when you
  will run out at this rate), plus an estimate of usage outside this Mac.
- **Codex limits:** the same rings for Codex (needs the Codex CLI signed in with ChatGPT).
- **Sessions:** running Claude Code sessions with model, context fill and estimated cost; a list
  that marks which session is waiting for you, with a detail sheet per session.
- **Token rate:** tokens per minute across the Mac's sessions (a tile you can add; not on the
  default pages).
- **Codex page:** Codex's rings, sessions and today's tokens, added by itself when the Codex CLI or
  app is on the Mac (sessions need the Codex hooks: Settings → **Integrations** → Codex → **Set Up…**).
- **Antigravity page:** usage limit rings from the `agy` CLI, sessions and today's tokens and turns.
  DeckHost adds the page once automatically when it detects Antigravity on the Mac at launch or
  Reload, unless a dedicated page already exists or you have removed it.
  Sessions and today's totals need the Antigravity hooks installed through Settings → **Integrations** →
  Antigravity → **Set Up…**.
- **Permission prompts (opt-in):** answer Claude Code's permission questions from the iPad or iPhone.
- **Fixed replies:** send a fixed reply into a Claude Code session over channels.
- **Write to Claude (opt-in):** type or dictate a message to a Claude Code session, after Face ID or the
  passcode, in a sheet that shows the session's chat like the terminal.
- **New Session:** start `claude-deck` in a new Terminal or iTerm window on the Mac, in a chosen folder.

![Permission prompt on the iPad and iPhone](docs/images/approve.webp)

Limits, tokens, sessions and the permission card are connected with one **Set Up…** step in
Settings → **Claude** (see [Install](#install)); permission prompts also need a switch and a per-iPad switch in Settings → **Claude**.
Fixed replies have their own setup on the **Allow Replies to Claude** row in Settings → **Claude**
([docs/setup-and-testing.md](docs/setup-and-testing.md), 2.17). Codex needs no setup in deckOS.

### Mac app: Settings and page editor

![Page editor in DeckHost Settings](docs/images/page-editor.webp)

DeckHost has a Settings window (menu bar → **Settings…**) with **General**, **Devices**, **Pages**,
**Claude** and **Integrations**. **Pages** is a visual page editor: add, reorder and rename pages,
drag keys on a preview of the iPad or iPhone, record keyboard shortcuts, pick apps and set
per-layout positions. Changes are saved to `config.json` at once (with a backup) and every
connected device updates immediately. Details: [docs/config.md](docs/config.md), "Page Editor".

![Settings: General](docs/images/settings.webp)

### App tab: music apps and meetings

Each integration is a ready-made page in the page editor (grid button) and shows in the App tab while its app is in
front (meetings: while a call runs). Design rules: [docs/integrations-design.md](docs/integrations-design.md).

- **FL Studio mixer:** Master and tracks 1-32, eight at a time, with FL Studio's own names, colours
  and levels; volume, mute, solo, record arm, a transport bar and a detail window per track (pan,
  stereo width, effects, sends). Two-way MIDI through a script deckOS installs.
- **Ableton Live mixer:** the Main track and up to 64 tracks with Live's names, colours and levels;
  activator, solo, arm, transport with tempo and position, a **Clips** grid (session view, scenes,
  stop keys) and a detail window (pan, sends, devices on/off). Two-way through a Remote Script deckOS
  installs (Live 11 or later).
- **Meetings:** Zoom, Microsoft Teams, Google Meet (and Zoom/Teams on the web) and Discord voice: Mic,
  Camera, Raise Hand (Discord: Deafen), Stop Sharing and Leave, each with the call's live state, read
  through Accessibility. There is no start-share key.

Setup steps and MIDI tables: [docs/config.md](docs/config.md), "FL Studio Mixer", "Ableton Live
Mixer" and "Meetings".

### Mixr, studio and home tools

![Audio page: per-app volume through Mixr](docs/images/audio.webp)

- **Mixr:** per-app volume and mute, and output volume, through the separate
  [Mixr](https://github.com/efegunay/mixr) app, which owns all audio on the Mac.
- **OBS Studio:** switch scenes, start/stop recording and streaming, virtual camera, mute inputs
  (obs-websocket on `127.0.0.1`; the password stays in the Keychain).
- **MIDI:** DeckHost opens a "deckOS" MIDI source for your DAW: notes, CC from keys and faders,
  program changes.
- **OSC:** send OSC messages to this Mac or to devices on your home network.
- **HomeKit:** lights, brightness and scenes (in progress; see [docs/config.md](docs/config.md)).

### Remote access and security

- Pairing with a one-time QR code and a 6-digit code shown on both screens; the Mac's key is
  pinned on the iPad and lives in the Keychain.
- Local network by default. Optional access over **Tailscale** (VPN) on a fixed port. Over VPN,
  calendar titles are hidden, Claude permission prompts and fixed replies are off, and push tiles
  can be hidden.
- Actions are defined only on the Mac; the iPad only says which control was pressed, and the Mac
  checks every input. Rules:
  [docs/security.md](docs/security.md).

## Requirements

| | |
|---|---|
| Mac | macOS 14.2 or later. To build from source: Xcode 16+ signed in to a paid Apple Developer team, XcodeGen (`brew install xcodegen`), a Developer ID Application certificate and a `notarytool` profile |
| iPad / iPhone | iPadOS or iOS 17 or later; for a cable install Developer Mode on, or the TestFlight app instead |
| Network | Mac and iPad on the same local network; Tailscale on both for remote access |
| Optional | [Mixr](https://github.com/efegunay/mixr) for audio, Claude Code CLI, Codex CLI, Google Antigravity app or `agy` CLI, OBS Studio |

One-time signing setup: [docs/release.md](docs/release.md).

## Install

**Easiest (Mac):** download the latest `deckOS-<version>.dmg` from the
[Releases](https://github.com/efegunay/deckOS/releases) page, drag DeckHost to Applications and open
it. It updates itself through Sparkle (Settings → **General** → **Check for Updates…**; pairings and permissions
are kept). The iPad or iPhone app comes from TestFlight or the cable install below
([docs/release.md](docs/release.md)).

**From source:** one command sets up everything on the Mac: it pulls the latest main, builds, signs, notarizes and
installs DeckHost, installs or updates Mixr, lays out the Dashboard pages (older configs only), connects Claude Code
(after showing the change to `~/.claude/settings.json` and asking) and installs DeckRemote on the
iPad on the cable.

```sh
git clone https://github.com/efegunay/deckOS.git ~/deckOS && ~/deckOS/scripts/setup.sh
~/deckOS/scripts/setup.sh --dry-run   # show what it would do, change nothing
~/deckOS/scripts/setup.sh --update    # later: update everything, keep pages and permissions
```

Running it again is safe: each step checks first and updates what changed (without `--update` it
also lays out the Dashboard pages again, unless the config is already on the five-tab layout). With more than one iPad in reach it installs
only on the one on the cable, or the one in `DECKOS_DEVICE=<identifier>`. When it finishes it lists
what only you can do: allow the macOS permission dialogs, allow audio capture in Mixr, pair the iPad
(on the Mac **Pair Device…**, on the iPad **Scan Code**, check the 6 digits, **Add**) and restart
Claude Code. Options (`--restore-config FILE`, `--no-ipad`, `--yes`, …): `scripts/setup.sh --help`.
The full guide is [docs/setup-and-testing.md](docs/setup-and-testing.md), section 1.

The steps it runs can also be run one by one:

1. **Mac:** `~/deckOS/scripts/install-host.sh [--update]` builds, signs with Developer ID,
   notarizes, installs `/Applications/DeckHost.app` and opens it in the menu bar. Turn on
   **Open at Login** in Settings → **General** to start DeckHost with the Mac. Updates keep the pairing and
   the macOS permissions.
2. **iPad or iPhone:** connect and unlock the device, then `~/deckOS/scripts/install-remote.sh [--update] [--iphone]`.
   It signs with the paid team (the app runs for a year), installs and opens DeckRemote. Allow
   **Local Network** (and **Camera** for pairing) when asked. Without a cable:
   `~/deckOS/scripts/testflight.sh --update` uploads a build to TestFlight and the iPad installs
   and updates deckOS from the TestFlight app (one-time setup: [docs/release.md](docs/release.md) 5).
3. **Mixr (optional):** `curl -fsSL https://raw.githubusercontent.com/efegunay/mixr/main/scripts/install.sh | bash`,
   then allow audio capture in its menu.
4. **Pair:** on the Mac, **Pair Device…** shows a QR code. On the iPad, **Scan Code**, check that
   both screens show the same 6 digits, then **Add** on the Mac.
5. **Claude Code (optional):** the setup window's **Claude Code** step (also **Set Up…** on the
   **Claude Code Bridge** row in Settings → **Claude**) shows the change to `~/.claude/settings.json` as a diff and
   writes it, with a backup, when you press **Add to settings.json** (`setup.sh` does the same with
   `scripts/claude-settings.py` after asking). Then restart Claude Code. Permission
   prompts on the iPad are a separate switch, off by default.
6. **Dashboard pages:** a new install starts with the five tabs (Home, AI, Audio, Deck; App appears
   by itself) and their iPad/iPhone layouts, and updates add new layouts by themselves (backup first;
   docs/config.md "Layouts after an update"); an earlier default you never edited moves by itself.
   A config you edited moves to the five tabs with Settings → **General** → **Layout** →
   **Use New Layout…**: your own keys move to Deck, other pages stay.
7. **Remote access (optional, not in setup.sh):** install Tailscale on both devices, turn on
   **Allow Access over VPN** in Settings → **Devices** and enter the shown address on the iPad under
   **Remote Access**.

## Usage

- **Edit pages:** menu bar → **Edit Pages…** opens the visual page editor (Settings → **Pages**).
  For anything it does not write, Settings → **General** → config.json → **Open…** opens
  `~/Library/Application Support/deckOS/config.json`. Save, then **Reload** (⌘R). If the file is
  invalid, the panel and Settings say why and the last good configuration keeps running. Format and every
  action type: [docs/config.md](docs/config.md); a full example:
  [docs/examples/phonebox-config.json](docs/examples/phonebox-config.json).
- **Pages:** swipe left and right; on the iPad use the tab bar at the top, on the iPhone the icon tab bar at the bottom.
- **Smart stacks:** swipe up or down on a stacked tile.
- **Push values to a tile** from a script on the Mac:

  ```sh
  curl -s -X POST http://127.0.0.1:4318/v1/push/build \
    -H @"$HOME/Library/Application Support/deckOS/push-auth" \
    -H 'Content-Type: application/json' \
    -d '{"text":"Passed","detail":"main · 2 min","tint":"green","ttl":3600}'
  ```

- **Logs:**

  ```sh
  log stream --predicate 'subsystem == "com.efegunay.deckos.host"' --level info
  ```

## Troubleshooting

The full list is in [docs/setup-and-testing.md](docs/setup-and-testing.md), section 3. The most
common cases:

- **iPad or iPhone stays on "Looking for Mac…":** same Wi-Fi (guest networks isolate devices)? Local Network
  permission on for deckOS in iPad Settings? Does the Mac panel say it is listening?
- **"The Mac's identity does not match":** the Mac's key changed (new signing identity or deleted
  key). Pair again: on the iPad **Forget This Mac**, then **Pair Device…** on the Mac.
- **Keys say "Permission needed":** turn on DeckHost under System Settings > Privacy & Security >
  Accessibility (Automation for restart, shut down and log out).
- **Mixr controls say "Mixr off":** open Mixr; check that
  `~/Library/Application Support/Mixr/control.sock` exists.
- **Claude tiles say "Waiting for data":** is the bridge block in `~/.claude/settings.json` and was
  Claude Code restarted? Limits only appear on Pro, Max or Ultra plans after a session's first reply.
- **Remote access stuck on "Connecting…":** VPN switch on and address shown on the Mac, both
  devices on Tailscale, and `lsof -nP -iTCP:48590 -sTCP:LISTEN` shows DeckHost.

## Documentation

| Document | Contents |
|---|---|
| [docs/setup-and-testing.md](docs/setup-and-testing.md) | Install, pairing, Claude Code setup and a test list for every feature (Turkish) |
| [docs/config.md](docs/config.md) | `config.json` format: pages, actions, tiles, auto pages |
| [docs/protocol.md](docs/protocol.md) | Wire protocol between iPad and Mac |
| [docs/security.md](docs/security.md) | Threat model and security rules |
| [docs/release.md](docs/release.md) | Signing, notarization and the install scripts |
| [docs/integrations-design.md](docs/integrations-design.md) | How App tab integrations (FL Studio, Ableton, meetings) are designed |

## Repository layout

| Path | What |
|---|---|
| `Packages/DeckCore/` | Swift package: protocol messages, input validation, config and action models (builds and tests on Linux) |
| `Apps/DeckHost/` | Mac menu bar app |
| `Apps/DeckRemote/` | iPad and iPhone app |
| `scripts/` | Install and release scripts, `pano-layout.py` |
| `project.yml` | XcodeGen spec (the `.xcodeproj` is generated) |

Build and test DeckCore: `swift test --package-path Packages/DeckCore`. Build the apps on macOS:
`xcodegen generate`, then build the `DeckHost` or `DeckRemote` scheme. Contributor notes:
[CLAUDE.md](CLAUDE.md) and [AGENTS.md](AGENTS.md).

## License

[MIT](LICENSE). Security issues: please report them privately (GitHub → Security → Report a
vulnerability) rather than in a public issue.
