# deckOS setup and testing guide

Installs DeckHost (Mac) and DeckRemote (iPad), connects them to Claude Code and Mixr, then tries each
feature in order. Format details: [config.md](config.md), [protocol.md](protocol.md); security
rules: [security.md](security.md); signing and notarization: [release.md](release.md).

The names I use are the same as the text in the Mac panel, the Settings window and on the iPad. If a step does not give
the "Expected" result, note the step number and a screenshot, then move on to the next step (the steps do not break each other).

## 1. Setup

### 1.0 One command (recommended)

After the one-time requirements in 1.1:

```sh
git clone https://github.com/efegunay/deckOS.git ~/deckOS && ~/deckOS/scripts/setup.sh
~/deckOS/scripts/setup.sh --dry-run   # preview: prints every step, changes nothing
~/deckOS/scripts/setup.sh --update    # later: update everything, keep pages and permissions
```

`scripts/setup.sh` runs sections 1.2 to 1.4, 1.6 and the Dashboard layout in order. Each step
checks first, so a second run only updates what changed (and lays out the pages again without
`--update`):

1. Pulls the clone to the latest `main` (the tree must be clean) and runs the pulled script.
2. DeckHost: `install-host.sh`. If the installed copy is signed another way, it asks before running
   again with `--new-identity` (the iPad then pairs once again).
3. On a first install (or with `--reset-permissions`) resets DeckHost's macOS permissions
   (`tccutil reset All com.efegunay.deckos.host`), so stale switches of older Xcode builds do not
   stay. Updates keep the permissions.
4. Mixr: downloads and runs Mixr's `install.sh` (installs or updates).
5. `--restore-config FILE` puts your own `config.json` backup back (the current file is kept as
   `config.json.backup-<time>`). Otherwise `scripts/pano-layout.py` lays out the Dashboard pages
   (not with `--update` or `--restore-config`, unless `--layout`; a new install already
   has them and an update adds new layouts itself, docs/config.md "Layouts after an update"; the
   run then leaves the pages as they are, after writing its backup). DeckHost is then restarted to
   load the file (as **Reload**).
6. Claude Code: `DeckHost --install-claude-bridge` writes the three bridge scripts (as **Set Up…**
   does), then `scripts/claude-settings.py` shows the change to `~/.claude/settings.json` as a diff
   and asks. It adds only the deckOS entries: a `statusLine` command of your own is kept and run by
   the bridge, `env` keys you set to another value are left alone (and reported), deckOS hooks
   replace older deckOS hooks, your own hooks stay. A backup `settings.json.deckos-backup-<time>`
   is written first. Then, again after asking, it registers the `deckos` channel (`claude mcp add`)
   and adds the `claude-deck` alias to `~/.zshrc` ("Allow Replies to Claude").
7. iPad: `install-remote.sh` only on the iPad in `DECKOS_DEVICE`, or on the only iPad on a cable.
   iPads that are only on Wi-Fi (for example the family's) are listed but never chosen. To pin
   yours: `export DECKOS_DEVICE=<identifier>` in `~/.zshrc` (the identifier is in the list it prints).
8. Prints what only a person can do: macOS permission dialogs, **Allow Access** in Mixr, pairing
   (1.5; after a new signature first **Forget This Mac** on the iPad), the per-iPad Claude switches
   (1.6 step 4) and restarting Claude Code.

Other options: `--yes` (no questions; changes are still printed), `--no-mixr`, `--no-ipad`,
`--no-claude`, `--skip-notarize`, `--new-identity`; `--help` lists them. The sections below are the
same steps by hand.

### 1.1 Requirements

- A Mac with macOS 14.2+, Xcode 16+ (App Store; open it once so it finishes installing), XcodeGen
  (`brew install xcodegen`).
- The paid team's Apple account in Xcode > Settings > Accounts. The Mac needs a Developer ID Application
  certificate and a `notarytool` profile; one-time setup is in [release.md](release.md) 1.
- An iPad with iPadOS 17+, Developer Mode on (Settings > Privacy & Security), cable or the same Wi-Fi.
- Mac and iPad on the same local network. Outside the home, use Tailscale (1.7).

### 1.2 Mac: DeckHost

```sh
git clone https://github.com/efegunay/deckOS.git ~/deckOS
~/deckOS/scripts/install-host.sh            # build, sign with Developer ID, notarize, install, open
~/deckOS/scripts/install-host.sh --update   # later: pull main, rebuild and install
```

- The script installs `/Applications/DeckHost.app` and opens it; the deckOS icon appears in the menu bar.
  On the first launch with no paired device the **Set Up deckOS** window opens: Permissions
  (Accessibility, Automation, Calendars, each with its live state and an **Allow…** button), Claude Code
  (1.6), Pair iPad (1.5) and Open at Login. Every step can be skipped; open the window again with
  Settings → **General** → Setup Assistant → **Open…**.
- Migrating from an old Apple Development install (`--new-identity`, pair again once):
  [release.md](release.md) 2. Check: `spctl --assess -vv /Applications/DeckHost.app` →
  `source=Notarized Developer ID`.
- An update keeps the pairing and permissions. The tree must be clean; to try a different branch, check
  out the branch and run `install-host.sh` without `--update` (the script warns "not main").
- So old Xcode builds do not show up as a second copy in Spotlight, do Xcode > Product >
  Clean Build Folder once.

### 1.3 iPad: DeckRemote

Connect the iPad and unlock it:

```sh
~/deckOS/scripts/install-remote.sh            # first install
~/deckOS/scripts/install-remote.sh --update   # later
```

- It signs with the team, checks the profile expiry (1 year on a paid account), installs and opens the app.
- If the install is rejected as "installed with another team", delete deckOS on the iPad and run the script again
  ([release.md](release.md) 4). If there is more than one iPad: `DECKOS_DEVICE=<id> ~/deckOS/scripts/install-remote.sh`.
- On first launch the iPad asks for **Local Network** (and **Camera** when pairing) permission: **Allow**.
- Without a cable: TestFlight. Once: the app record and a tester group in App Store Connect and the
  TestFlight app on the iPad ([release.md](release.md) 5). Then on the Mac
  `~/deckOS/scripts/testflight.sh --update`; 5 to 15 minutes later the iPad gets the update in TestFlight.
  The pairing stays when a TestFlight build replaces the cable install.

iPhone: the same app. Connect the iPhone by cable, unlock it, then
`~/deckOS/scripts/install-remote.sh --iphone` (only iPhones are looked for; with more than one,
`DECKOS_DEVICE=<id>`). Pair it like the iPad (1.5); the Mac lists it as one more device.

### 1.4 Mixr (per-app audio)

Mixr is a separate app ([efegunay/mixr](https://github.com/efegunay/mixr)): it is the sole owner of audio.
DeckHost sends it commands over a local socket. The audio page, faders and Mixr keys work while
Mixr is running; everything else works without Mixr.

```sh
curl -fsSL https://raw.githubusercontent.com/efegunay/mixr/main/scripts/install.sh | bash
```

- It builds Mixr from source, puts it in `/Applications/Mixr.app` and opens it. The same command updates it.
  (Homebrew option: in Mixr's README.)
- Mixr icon in the menu bar > **Allow Access** > grant macOS's audio recording permission. After an
  update, macOS may ask for the permission again.
- Check (with Mixr running): the line from `ls -l ~/Library/Application\ Support/Mixr/control.sock`
  starts with `srw-------`. If it is missing, Mixr is off or an old version; run the install command again.

### 1.5 Pair

1. On the Mac, the setup window's **Pair iPad** step, or deckOS icon > **Pair Device…**: a QR code
   (2 minutes, single use).
2. On the iPad, an unpaired deckOS opens the camera by itself (once per launch; later **Scan Code**). Scan the QR.
3. The same 6-digit code appears on both screens. If they match, **Add** on the Mac.
4. Expected: on the Mac "“iPad name” paired.", a green dot at the top of the panel and "1 device connected"; on the iPad
   the page name at the top, a green dot and the Mac's name, and the keys of the "Home" page below.

If macOS says "DeckHost wants to use the key" on first launch, choose **Always Allow**. The Accessibility,
Automation and Calendar permissions are asked in the setup window, or the first time the related key is
used (section 2 says where).

### 1.6 Connect Claude Code

The Claude tiles on the Dashboard (limits, tokens, sessions, permission card) connect in a single step:

1. In the setup window's **Claude Code** step (or **Set Up…** on the **Claude Code Bridge** row in Settings → **Claude**,
   which opens that step) the change to `~/.claude/settings.json` is shown as a diff: the bridge as
   `statusLine` (your own status line command is kept as its argument), the missing `env` keys and the
   deckOS hooks. Your other settings and hooks stay.
2. Press **Add to settings.json**. DeckHost writes three scripts under
   `~/Library/Application Support/deckOS/bin/` (`deckos-claude-bridge`, `deckos-claude-hook`,
   `deckos-claude-permission`, all `-rwx------`), backs the file up to
   `~/.claude/settings.json.deckos-backup-<date>` and writes it. Expected: "Claude Code is connected"; the
   Settings row says "Connected". The rules are the same as `scripts/setup.sh` (`scripts/claude-settings.py`).
   - To edit the file yourself instead: **Copy Settings Instead** writes the scripts and copies the settings;
     paste them inside the outermost `{ }` (add to an existing `env` or `hooks` block, never a second one).
3. Restart Claude Code (`env` applies only to new sessions). If the scripts change (after an update), the
   step says "Not connected yet" and **Install Scripts** writes them again.
4. For the permission card (optional, off by default): in Settings → **Claude**, turn on the iPad under **Can Reply to Claude** and turn on the
   **Send Claude Permission Prompts to Devices** switch. The hook asks the iPad only in the `default` and `acceptEdits` permission modes.

### 1.7 Remote access (VPN, optional)

1. Install Tailscale on the Mac and the iPad and sign in with the same account on both.
2. In Settings → **Devices**, turn on **Allow Access over VPN**. Below it, "Remote address: 100.x.y.z"
   should appear ("No Tailscale address found" = Tailscale is not connected).
3. On the iPad, gear > **Remote Access** > enter this address (or the MagicDNS name) > **Save**.
   If you paired while the address was on, the QR already carries it.

Test: section 2.16.

### 1.8 Test pages

These test pages are not in the default configuration. For the tests, open `config.json` with Settings → **General** → config.json → **Open…**
(back it up: `cp config.json config.backup.json`; turn off smart quotes in TextEdit),
add these five pages at the end of the `"pages"` list (a comma after the previous one's `}`), save, then **Reload**
(⌘R) in the panel. Expected: no error in the panel or in Settings; five more page dots appear on the iPad.

```json
{ "pageID": "pano", "title": "Dashboard", "controls": [
  { "controlID": "claude5", "kind": "key", "col": 0, "row": 0, "colSpan": 2, "show": "claude.fiveHour" },
  { "controlID": "claudeWeek", "kind": "key", "col": 2, "row": 0, "show": "claude.sevenDay" },
  { "controlID": "claudeSessions", "kind": "key", "col": 3, "row": 0, "colSpan": 2, "show": "claude.sessions" },
  { "controlID": "claudeTokens", "kind": "key", "col": 0, "row": 1, "colSpan": 2, "show": "claude.tokenRate" },
  { "controlID": "claudeList", "kind": "key", "col": 2, "row": 1, "colSpan": 2, "rowSpan": 2,
    "show": "claude.sessionList" },
  { "controlID": "baglanti", "kind": "key", "col": 4, "row": 1, "show": "deckos.connection" } ] },
{ "pageID": "durum", "title": "Status", "controls": [
  { "controlID": "cpu", "kind": "key", "col": 0, "row": 0, "colSpan": 2, "show": "mac.cpu" },
  { "controlID": "gpu", "kind": "key", "col": 2, "row": 0, "colSpan": 2, "show": "mac.gpu" },
  { "controlID": "bellek", "kind": "key", "col": 0, "row": 1, "colSpan": 2, "show": "mac.memory" },
  { "controlID": "ag", "kind": "key", "col": 2, "row": 1, "colSpan": 2, "show": "mac.network" },
  { "controlID": "enCok", "kind": "key", "col": 4, "row": 0, "rowSpan": 3, "show": "mac.topApps" } ] },
{ "pageID": "kartlar", "title": "Cards", "controls": [
  { "controlID": "hava", "kind": "key", "col": 0, "row": 0, "colSpan": 2, "rowSpan": 3, "show": "weather" },
  { "controlID": "takvim", "kind": "key", "col": 2, "row": 0, "colSpan": 3, "rowSpan": 2,
    "show": "calendar.next" } ] },
{ "pageID": "saat", "title": "Clock", "controls": [
  { "controlID": "saat", "kind": "key", "col": 0, "row": 0, "colSpan": 3, "rowSpan": 2, "show": "clock" },
  { "controlID": "yMuzik", "kind": "key", "col": 3, "row": 0, "colSpan": 2, "rowSpan": 2, "stack": "sag",
    "show": "media.nowPlaying" },
  { "controlID": "yOturum", "kind": "key", "col": 3, "row": 0, "colSpan": 2, "rowSpan": 2, "stack": "sag",
    "show": "claude.sessionList" },
  { "controlID": "yHava", "kind": "key", "col": 3, "row": 0, "colSpan": 2, "rowSpan": 2, "stack": "sag",
    "show": "weather" } ] },
{ "pageID": "muzik", "title": "Music", "controls": [
  { "controlID": "oynatici", "kind": "key", "col": 0, "row": 0, "colSpan": 5, "rowSpan": 3,
    "show": "media.nowPlaying" } ] }
```

For section 2.14 you will also add the following (inside the outermost `{ }`, after `"pages"`); do not add it
yet, because if the iPad switches pages on its own, the other tests get mixed up:

```json
"autoPages": [
  { "when": "claude.waiting", "page": "pano" },
  { "when": "app.front", "app": "com.apple.Safari", "page": "durum" },
  { "when": "media.playing", "page": "muzik" }
],
"settings": { "idleHomeMinutes": 1 }
```

(If `settings` already exists, write `idleHomeMinutes` inside it.) When the tests are done,
`cp config.backup.json config.json` and **Reload**.

## 2. Test list

### 2.1 Pairing and connection

1. On the Mac, **Pair Device…**, take a photo of the QR; wait 2 minutes (the Mac hides the QR) and scan the photo. Expected: the iPad says "Pairing is off
   on the Mac or the code has expired." When the codes appear, **Deny** on the Mac: the iPad says "Pairing was denied."
2. In Settings → **Devices**, **Remove…** on the iPad row > **Cancel**. Expected: the dialog says "Remove “…”?", nothing is deleted.
3. Send the iPad to the home screen. Expected: in the panel a time such as "1 min ago" instead of "Connected", the menu bar icon is
   an empty grid. Come back: it reconnects in a few seconds. On the Mac, **Quit deckOS**, then reopen it:
   the iPad says "Can't connect to Mac"/"Looking for Mac…", and when the Mac opens the green dot returns.
4. (Destructive, last) On the iPad **Forget This Mac** > **Forget**, or on the Mac **Remove…** > **Remove**. Expected: the iPad says "The Mac does not
   recognize this iPad. Pair again."; pair again.

### 2.2 iPad appearance, settings, sounds

1. Home page. Expected: at the top "Home" · green dot · the Mac's name, the gear on the right; the tab bar above (on the iPhone: icons at the bottom).
   App keys show the app's colored icon and name; the others show a round colored button and a white
   symbol (media pink, page blue, lock gray, sleep indigo, shut down red, restart orange).
2. Press and hold a key. Expected: the key shrinks and darkens, a click sound plays (the iPad has no
   haptic motor, so the sound stands in for it); on release the action runs once, even if the finger slides off the key.
3. Gear. Expected: Settings: Mac name and status, **Remote Access**, **Appearance**, **Sounds**, red
   **Forget This Mac**. Type `http://x` in Remote Access > **Save**: a red warning. Type the old value back.
4. **Appearance** > **Light**. Expected: light wallpaper, white cards; the audio faders, Now Playing and
   Weather cards stay dark. **Automatic** follows the iPad's mode; **Dark** is the default.
5. Turn **Sounds** off: no sound on key press; turn it on: it returns. When the iPad is silent, sounds do not play.
6. Rotate the iPad: the grid fills the screen. Accessibility: Larger Text enlarges the text but does not
   overflow it; Reduce Motion does not shrink the key, it only darkens it; VoiceOver reads the page name as "heading" and a page
   key as "Media, page", and double-tap presses it.

### 2.3 Basic actions

macOS asks for the Accessibility and Automation permissions on first use. If "Accessibility Permission
Needed" appears in the panel, open DeckHost in System Settings with **Allow…**.

1. Safari, Finder, Notes, Music, Calculator. Expected: the app opens or comes to the front.
2. Spotlight and Screenshot. Expected: Spotlight (⌘Space) and the screenshot tool (⇧⌘4) open.
3. Turn off the Accessibility permission. Expected: within 1-2 s the Spotlight, Screenshot, Lock Screen and media keys
   fade, an orange "Permission needed" appears under them, and they cannot be pressed; the row in the panel and
   the menu bar icon (⚠) warn. When you turn the permission on, they return on their own. (If the keys
   still say "Permission needed" while the permission is granted: remove DeckHost with **–** in System Settings > Accessibility,
   then **Allow…**.)
4. **Lock Screen**. Expected: the Mac locks. **Sleep** last: the Mac sleeps.
5. Confirmation window: add an irreversible action to `config.json`, e.g. `{ "controlID": "shutdown",
   "kind": "key", "col": 4, "row": 1, "title": "Shut Down", "action": { "type": "system",
   "action": "shutDown" } }`, **Reload**, press the key. Expected: a "Run …?" window on the Mac,
   the default button **Cancel**; Cancel or waiting 30 s does nothing. After the test,
   delete the key.
6. Apple Shortcuts (if you have it): a `{ "type": "shortcuts.run", "name": "Shortcut name" }` key.
   Expected: the shortcut runs; if it fails, "Action did not run on the Mac" appears on the iPad.

### 2.4 Pages, swiping, general look

1. **Media ›**. Expected: the "Media" page, the dot advances. **‹ Back**: returns to "Home".
2. Swipe left from an empty cell. Expected: the next page; on the last page the swipe does nothing
   (no wrap to the start). Swipe right: the previous one; on the first page nothing happens. A short or very vertical gesture does not
   change the page.
3. A swipe that starts on a key does not change the page. Neither does dragging a fader on the audio page.
4. Tap a dot at the bottom. Expected: it goes to that page. The current page's dot does nothing.
5. Press and hold the dots for half a second. Expected: over frosted glass, "Tap a page to go there"
   and **Done**; a small preview of each page with its name, a blue frame on the current page. Menu pages
   (the apps and audio menus) are not in the list. Tap a preview: that page opens. **Done**: the page
   does not change.
6. Reload the configuration. Expected: the iPad stays on the same page. While in a menu (2.7), swiping is ignored.

### 2.5 Media keys

While a song plays in Music, on the **Media** page:

1. **Play/Pause**, **Next**, **Previous**. Expected: playback pauses/resumes, the track changes.
2. **Volume +**, **Volume −**, **Mute**. Expected: the system volume changes, the macOS volume indicator appears on screen.
   If the permission is missing, "Permission needed" (2.3).

### 2.6 Mixr

Mixr is running (1.4), a song is playing in Music. Add a new `mixr` page to `config.json`, and put the Music mute key, the Music fader and the system volume
knob from the "Mixr actions" example in [config.md](config.md) there (do not put them on the Home page: the cells
would collide with the keys there, and the configuration does not reject that), add a key that goes
to the page, **Reload**.

1. Drag the fader. Expected: only Music's volume changes; the slider in the Mixr menu moves too;
   on release the value does not jump back.
2. Change Music's volume from the Mixr menu. Expected: the fader on the iPad moves to the same value.
3. Mute key. Expected: Music goes silent, the key says "Mute"; press again and it comes back.
4. Turn the knob. Expected: the system volume rises/falls step by step.
5. Stop Music. Expected: the Music controls say "Not playing" and cannot be pressed.
6. Quit Mixr. Expected: the controls say "Mixr off"; when you open Mixr they return within 5 s at most.

### 2.7 Dynamic pages: Apps and Audio

**Apps ›** (at most 14 apps, **More ›** for the rest):

1. Open the page. Expected: every app open in the Dock is a key with its own icon. Open/close an app on the Mac:
   its key appears/disappears within 1 s, the others do not move.
2. Press an app (such as Chrome). Expected: a menu: the app in the title, **Bring to Front**, **Close**,
   and **→ display name** for each connected display (the Mac's own display is "→ Mac Display"; hidden when the lid is closed).
3. Press **→ display name**, then another one. Expected: the windows go to that display, the app comes to the front,
   **the iPad stays in the menu**. (A full-screen window is not moved. If the permission is missing, "Permission needed", 2.3.)
   Frozen app: in Terminal `kill -STOP <pid>` (pid: `pgrep -x TextEdit`), move that app
   to another display from the iPad, and immediately press other keys. Expected: the other keys work without delay,
   the move fails within ~2 s. Then `kill -CONT <pid>`.
4. **Bring to Front**. Expected: the app comes to the front, the menu stays open. **‹ Back**: returns to the list.
5. Type something in TextEdit (do not save), **Close** from the iPad. Expected: the app asks
   "save?" (it does not force-quit); an app with nothing to save closes and the iPad returns to the list.
   **Close** is dimmed on Finder.
6. With the menu open, quit the app on the Mac with ⌘Q. Expected: "Closed" in the title, the menu keys are dimmed,
   pressing does nothing; **‹ Back** works.
7. Add `"display": "LG"` (or `"builtin"`) to an `app.open` key ([config.md](config.md)). Expected: the
   app opens and its window goes to that display; if the display is not connected it only opens, no error.

**Audio ›** (Mixr running; play a song in Music, a video in the browser):

1. Open the page. Expected: every app that is playing audio is a column (at most 4, **More ›**): app icon,
   fader, **Mute**, output device key; at the far right the system output fader (two cells tall) and **More ›**; the page has no **‹ Back** (leave with the page dots or a swipe). The fader is like Control Center,
   filled from the bottom as much as the volume; the percentage and name are readable.
2. Drag a fader. Expected: the fill follows the finger, only that app's volume changes.
3. **Mute**. Expected: the app goes silent, the key becomes **Unmute**, the fader says "Muted".
4. Pause the video. Expected: the column stays in place, says "Not playing", dimmed; when you close the browser
   the column goes away.
5. The bottom (output) key of the Music column. Expected: a menu: **Play/Pause** ("Playing" badge), **Mute**,
   **System Output** and the connected devices ("Selected" on the selected one). Choose a device: the audio moves there,
   **the menu stays open**, "Selected" moves. **Play/Pause** and **Mute** also leave you in the menu. The first
   time, macOS says "wants to control Music": **Allow**.

### 2.8 Dashboard: Claude Code

Finish 1.6 first. The **Dashboard** page on the iPad.

**Limits, sessions, tokens:**

1. With no data. Expected: the limit tiles say "Waiting for data", sessions "No active sessions", tokens
   "Waiting for data", the connection tile "Local network" and "N paired devices". Tapping the tiles does nothing.
2. Try the bridge without Claude Code (5-hour 42%, weekly 61%):

   ```sh
   now=$(date +%s); printf '{"session_id":"deneme-1","cwd":"/gizli/yol","model":{"display_name":"Opus 5.5"},"cost":{"total_cost_usd":3.12},"context_window":{"used_percentage":38},"rate_limits":{"five_hour":{"used_percentage":42,"resets_at":%d},"seven_day":{"used_percentage":61,"resets_at":%d}}}' $((now+8400)) $((now+259200)) | ~/Library/Application\ Support/deckOS/bin/deckos-claude-bridge
   ```

   Expected (2-3 s): 5-hour "42%" and "Resets …", weekly "61%", sessions "1 active · Opus 5.5" and
   "Context 38% · $3.12". "/gizli/yol" or "deneme-1" appears nowhere.
   `ls -la ~/Library/Application\ Support/deckOS/claude/`: the folder is `drwx------`, the file `-rw-------`.
   Clean up: `rm ~/Library/Application\ Support/deckOS/claude/deneme-1.json`.
3. Real Claude: `cd ~/deckOS && claude`, ask a short question. Expected: within 2-3 s the session tile
   shows "1 active · model" and context/cost; on Pro/Max the limit tiles show the same percentage as
   claude.ai > Settings > Usage. The status line in the terminal looks as before. A second `claude`: "2 active".
   When the sessions close the limits stay; after 10 min "No active sessions".
4. Pace notch (5-hour and weekly). Expected: a thin white notch above the gauge (the elapsed
   part of the window), below it "At this pace, it lasts" (gray) or "At this pace, full around HH:MM" (red; red if the gauge has
   passed the notch). If the window has just started (the first 5%: 15 min on the 5-hour, ~8 hours on the weekly) or usage is under 1%, there is no notch.
5. Tokens/min: `lsof -nP -iTCP:4318 -sTCP:LISTEN` must show only `127.0.0.1:4318` (not `*:4318`).
   Ask Claude a few questions. Expected: within ~15 s a big number (e.g. "13.8K"), below it "output … ·
   cache …", the chart rises; after a minute idle the number drops to 0. External requests are rejected:
   `curl -s -o /dev/null -w '%{http_code}\n' -H 'Host: evil.example' -H 'Content-Type: application/json'
   -d '{}' http://127.0.0.1:4318/v1/metrics` → `421`; `Content-Type: text/plain` → `415`;
   `/v1/traces` → `404`; `:4318` on the Mac's LAN IP → cannot connect.

**Session list and detail:**

6. A new `claude` session. Expected: "1 idle", the folder name and duration on the row; while asking a question "working"
   (orange), idle (gray) when done. Ask for something that needs permission: "1 waiting", the row is red and at the top;
   when you grant permission it goes back to working. `/exit`: the row disappears. While DeckHost is off, Claude Code
   works normally, no error.
7. Tap a row. Expected: a sheet from the bottom: the title is the folder name; Status, Started, Last activity, Model,
   Context, Estimated cost, Tokens (Input / Cache / Output). A row for a value that has not arrived is absent. The tool name,
   command or path is **not shown**. **Done** closes it. Swiping sideways over a row does not open the sheet.

**Permission card** (1.6 step 4 on; start with `claude --permission-mode default`, and at each step say "Run this command
with Bash: …"):

8. Setup: `ls -l ~/Library/Application\ Support/deckOS/run/`: the folder is `drwx------`, `claude.sock` is
   `srw-------`; no "Claude permission prompts off: …" in Settings → Claude.
9. `touch /tmp/deckos-izin-1.txt`. Expected: on the iPad, whichever page you are on, a card in the middle: `folder · Bash`,
   a countdown from 60 s on the right, the command in monospaced text; an alert sound. **Approve** becomes active about half a second
   later; press it: the card closes, the command runs. `touch /tmp/deckos-izin-2.txt` + **Deny**:
   Claude says "Denied from iPad", no file.
10. The Write tool or `echo 'fix' > /tmp/x`. Expected: **no Approve**, only **Deny**;
    "File change: approve on the Mac" / "Special character: approve on the Mac". If you approve from the terminal, the card
    closes on its own. WebFetch `https://example.com/`: Approve is there; `https://user@example.com/`:
    "Address could not be verified: approve on the Mac".
11. Timeout and queue. Press nothing: at 60 s the card closes, the terminal asks the normal question (while the card is
    open the terminal may not show its question right away, security.md 5.5 open point; note what you see).
    Two questions in two sessions: the card shows "1/2"; answer the first, the second arrives, Approve again waits half a second.
12. With the card open, send the iPad to the home screen and open the app switcher. Expected: the card does not show in the preview;
    when you return, the card comes back with its remaining time. Turning off the device switch or the main switch in Settings → Claude closes the card
    immediately, the terminal asks. While DeckHost is off the terminal asks **immediately**. No card goes to an iPad on VPN.
    Cleanup: `rm -f /tmp/deckos-izin-*.txt`.

### 2.9 Now Playing

The card is in the "Clock" stack (the first tile) and on the "Music" page. Music (Apple Music), and Spotify if you have it.

1. With Music and Spotify closed. Expected: "Nothing playing", "Music or Spotify", the buttons dimmed; pressing **Play** does
   **not** open Music.
2. Play a song in Music (if macOS says "wants to control Music", **Allow**). Expected: cover, title,
   artist, app icon, progress bar and times, the blurred color of the cover in the background; the time matches Music
   on the Mac within ±1 s.
3. ⏸, ⏭, ⏮. Expected: it pauses/resumes; the new song arrives in 1-3 s; ⏮ goes to the start or the previous one.
   Seek/pause on the Mac: the card follows within 3 s at most. Switching to another page and back does not break the time.
4. Stop playback or quit Music, wait 30 s. Expected: "Nothing playing"; Music does not open on its own.
5. The "Music" page (a single 5×3 tile). Expected: a full-screen player: a large cover on the left, the title and
   "Artist — Album" on the right, progress, large ⏮ ⏸ ⏭.
6. System Settings > Privacy & Security > Automation > DeckHost > turn off Music: "Nothing playing"
   even while playing; turn it on: it returns within 15 s.
7. If Spotify plays while Music is paused, the card switches to Spotify and the buttons control it; when you play
   Music it goes back to Music.

### 2.10 Weather

The Mac must be online. The "Cards" page (2×3 large tile) and the "Clock" stack.

1. In a few seconds (first "Waiting for data") Istanbul arrives. Expected: on the large tile the city, temperature,
   condition, H/L, "Now" and a 5-hour strip, "Today" and a 6-day list (colored range bar); on the 3×2
   tile an hourly strip, no day list; on the small (2×1) tile a single line ("9° · Partly cloudy").
   The values match the phone's Weather within ±1-2°.
2. Settings → **Integrations** > **Weather**. Expected: in the **City** box "Istanbul", below it "From Open-Meteo, every 30
   minutes". Type `Ankara`, Return: the tiles say "Waiting for data", Ankara in a few seconds.
   `Asdfgh`: in Settings "City not found: Asdfgh". Empty the box: "Istanbul" is written back.

### 2.11 Calendar

Add 2-3 events in the next 48 hours to Calendar (one in 30 min, one tomorrow, one all day).

1. DeckHost shows "would like to access your calendar": **Allow**. Expected (wide tile): on the left the day name
   and a large day number, a red countdown ("in 25 min"); on the right at most 3 events, a bar in the
   calendar's color, the time ("22:25 – 22:55", "Tomorrow · 09:30 – 10:00", "All day"). If there are no events,
   "No upcoming events".
2. Change/delete an event, cancel it or decline the invitation. Expected: it updates within a few seconds; canceled and
   declined events are not shown; the countdown decreases every minute.
3. On an iPad connected over VPN (2.16) event titles become "Event"; the times and countdown stay, and an iPad
   on the local network still sees the titles.
4. System Settings > Privacy & Security > Calendars > turn off DeckHost, restart DeckHost.
   Expected: "Calendar permission needed". Turn it on.

### 2.12 System and Top CPU

The "Mac" page (pageID `durum`; "Status" before the Mac layout change).

1. In a few seconds the four tiles fill, each with a line chart (CPU and GPU green, memory blue, network orange;
   the last 2 minutes, sliding every 2 s). Compare with Activity Monitor: CPU "14%" and "User 9% ·
   System 5%"; memory "21.2 GB" / "of 64.0 GB" (Memory Used); network "↓ … KB/s" "↑ …";
   GPU roughly the same as Window > GPU History ("No data" means that Mac does not report a GPU value).
2. Apply load (a big download, 4K video). Expected: the network and GPU lines rise. If the VPN is on, the network speed
   must not be double Activity Monitor's.
3. **Top CPU** (right column). Expected: within ~10 s at most 5 apps: icon, name, a blue bar,
   a percentage (relative to the Mac's total processor, so it may look small). Run something heavy (video in
   Safari, a build): within a few cycles that app moves up. No background processes or apps not shown in the Dock.

### 2.13 Clock and Smart Stack

The "Clock" page: the clock tile on the left, the stack on the right (Music, Claude sessions, Weather).

1. Clock. Expected: no card, over the wallpaper the date ("THURSDAY, DECEMBER 11" style, in English) and a large clock
   (the same as the iPad's time, 24-hour). Ask Claude a question: within 1 min at most "· ✦ NN%" next to the date
   (the percentage in the 5-hour tile; orange if ahead of the pace). When music plays "· ♪ Song name"; it
   disappears when paused. If a question is waiting, a red "⚠ 1 session waiting" ("⚠ 1 permission waiting" if permission from the iPad is on).
   Items that do not fit are hidden from the end, the line does not wrap to two lines.
2. Stack. Expected: a single tile on the right (the first, Music), 3 vertical dots on the right edge. Swipe up: Claude
   sessions, then Weather; on the last tile nothing happens (no wrap); swiping down brings them back. Nothing happens
   on the Mac while swiping.
3. Tap **Pause** on the Music card: the music stops; tapping a place with no button does nothing.
   Swipe up starting on a button: the music does not stop, the stack rotates.
4. Auto-front: stop the music, turn the stack to Weather, don't touch for 15 s, start the music.
   Expected: the stack returns to Music in a few seconds. If you start it on Weather before 15 s are up, it returns 15 s
   after the last touch; if music is already playing it stays on Weather. A waiting Claude session also
   turns the stack to sessions.
5. Leave a single tile in the stack (delete Claude and Weather), **Reload**. Expected: in the panel "Stack
   does not follow the rules (clock page, sag)…"; the iPad continues with the old configuration. Restore from the backup.

### 2.14 Automatic Pages, idle Home, night clock

Add the `autoPages` and `idleHomeMinutes: 1` settings from 1.8, **Reload**. The iPad on the first page,
no touch for 15 s.

1. Switch to Safari on the Mac. Expected: within 1-2 s the iPad switches to the "Status" page (titled "Mac" after scripts/pano-layout.py) and a short "tink" plays.
   Switch to Finder: it returns to the previous page.
2. Touch the iPad, immediately switch to Safari. Expected: the iPad does not switch right away, it switches 15 s after the last touch.
   If you switch to another page yourself while Safari is in front, when you switch to Finder it stays on your page.
3. A page key or swipe you press yourself does not play the "tink" (only the click). It does not play either
   when you background and reopen the app.
4. Play music (while Safari is not in front). Expected: the iPad switches to the "Music" page; when you stop it, it returns.
5. When Claude waits for a permission/question it switches to "Dashboard".
6. Idle Home: switch to page 2, no touch for 1 min (Safari not in front, no music playing). Expected: it returns to the first
   page. (Default 5 min; `0` turns it off.)
7. Night clock (between 22:00-07:00): no touch for 2 min. Expected: on a black background a dim reddish date and
   a large clock; it drifts a few points. Tap the clock: the deck returns and the key where you tapped does **not run**.
   If a Claude permission card arrives, the clock goes away. While charging and connected the iPad screen does not dim; once
   off the charger the normal Auto-Lock works.

### 2.15 Mac panel, Settings, Open at Login, update

1. Menu bar icon. Expected: "deckOS" and "N device(s) connected" (otherwise "Listening"/"No paired devices");
   then a read-only Devices list (name and "Connected" or last seen); then **Pair Device…**,
   **Settings…** (⌘,), **Reload** (⌘R) and **Quit deckOS** (⌘Q). Warnings appear only when needed
   (config.json Not Loaded, Accessibility Permission Needed, Automation Permission).
2. **Settings…**. Expected: a standard window with the tabs **General**, **Devices**, **Pages**, **Claude**
   and **Integrations**.
   - **General**: Open at Login, **Check for Updates…**; Configuration (config.json with **Open…**,
     **Show in Finder**, **Reload**); Setup Assistant **Open…**; Permissions (Accessibility, Automation).
   - **Devices**: Paired Devices (each with **Remove…**), **Pair Device…**, Remote Access, Displays (names,
     the Mac Display "(builtin)"). When **Allow Access over VPN** is turned on, below it "Remote address:
     100.x.y.z" and "Scripts are off on remote connections."
   - **Pages**: the page editor (2.20); **Edit Rules…** opens the Automatic Pages rules.
   - **Claude**: Claude Code Bridge ("Connected" / "Not connected"), the permission prompt and reply
     switches, Can Reply to Claude.
   - **Integrations**: Weather, OBS, Pushed Values.
3. Break config.json (delete a comma), **Reload**. Expected: in the panel "config.json was not loaded" with
   **Edit…**, and in Settings → General "Not loaded: <reason>" in red; the iPad continues with the old configuration.
4. Settings → General → **Open at Login**. Expected: deckOS quits and reopens once (the menu bar icon disappears for
   1-2 s); DeckHost is in Login Items; when the Mac restarts
   deckOS opens, the iPad connects. If you turn it off by hand in Login Items, **Open Login Items…** appears.
   (Only on the copy in `/Applications`.)
   - Crash: in Terminal `pkill -KILL -x DeckHost`. Expected: within ~10 s deckOS opens on its own,
     the iPad reconnects.
   - **Quit deckOS ⌘Q**. Expected: it stays closed. When you open it from Finder it opens; then see again
     with `pkill -KILL -x DeckHost` that it reopens.
   - Turn the switch off. Expected: deckOS quits and reopens once; after `pkill -KILL -x DeckHost` it
     no longer reopens (open it from Finder).
5. `~/deckOS/scripts/install-host.sh --update`. Expected: it builds, signs, notarizes, quits DeckHost,
   installs and opens it; the iPad drops for a few seconds and reconnects on its own; the pairing and permissions stay.

### 2.15a Setup window (first run)

1. Show it as on a new Mac: `defaults delete com.efegunay.deckos.host setupAssistantShown`, remove the
   paired iPads in Settings → Devices, quit and open deckOS. Expected: **Set Up deckOS** opens by itself (only while
   nothing is paired and only the first time; Settings → General → Setup Assistant → **Open…** opens it any time).
2. **Permissions**: each row shows a green check or a button. Turn Accessibility on in System Settings while
   the window is open. Expected: its check turns green within a second. **Allow…** on Automation shows the
   macOS prompt once; denied, the row turns orange with **Open Settings…**.
3. **Claude Code**: with an existing `~/.claude/settings.json`, the diff shows only deckOS lines (and your
   status line command moved behind the bridge). **Add to settings.json**. Expected: "Done. Backup: …",
   the backup file exists, `python3 -m json.tool ~/.claude/settings.json` works, your other settings are
   unchanged. **Check Again**: "Claude Code is connected". Edit the file in between showing and pressing:
   "settings.json changed since it was shown" and nothing written.
4. **Pair iPad**: a QR right away; an unpaired iPad opens the camera by itself. Pair. Closing the window
   while the QR shows ends the code.
5. **Finish**: Open at Login on, **Done**. Expected: the window closes, deckOS restarts once, Login Items lists
   DeckHost.

### 2.16 Remote access (VPN)

1.7 is done, and on the Mac `lsof -nP -iTCP:48590 -sTCP:LISTEN` must show DeckHost.

1. Turn off Wi-Fi on the iPad (cellular), leave Tailscale on. Expected: "Looking for Mac…" → after ~2 s
   "Connecting…" → **Connected**. The app, media and page keys work; the Dashboard connection tile says "VPN".
2. Turn off the VPN switch on the Mac. Expected: the remote iPad drops immediately and cannot connect. Turn Tailscale off
   on the iPad: "Can't connect to Mac". Type the address of a wrong Tailscale device: it does not connect (certificate
   pinning).

### 2.17 Fixed reply to Claude (channels)

Once: in Settings → **Claude**, **Set Up…** on the **Allow Replies to Claude** row; run the two lines on the clipboard in Terminal
(`claude mcp add …` and `alias claude-deck=…`), and add the alias to `~/.zshrc` too. Turn on the switch,
turn on the iPad under **Can Reply to Claude**. Add to a page in `config.json`,
**Reload**:

```json
{ "controlID": "devam", "kind": "key", "col": 0, "row": 0, "title": "Continue",
  "action": { "type": "claude.reply", "text": "Continue" } },
{ "controlID": "hedef", "kind": "key", "col": 1, "row": 0, "title": "Session",
  "action": { "type": "claude.target" } }
```

1. `claude-deck` in a project folder. Expected: a development channels confirmation at startup; once you confirm,
   "1 session connected" in Settings → Claude; on the iPad `→ <folder name>` on the **Continue** key. The output of `ps -o ppid= -p $(pgrep -f
   'DeckHost --claude-channel')` must be the pid of the `claude` process (`ps -p <pid> -o comm=`).
2. While Claude is idle press **Continue**. Expected: `<channel source="deckos">Continue` appears in the terminal,
   and Claude continues immediately.
3. Press while Claude is doing long work. Expected: the message is read when the turn ends; a second
   press within 3 s does not go through.
4. Press while Claude has a permission question (or a multiple-choice question) open. Expected: the question stays open
   in the terminal and is not counted as an answer; once you answer the question, the message is read afterwards.
5. A second `claude-deck` in a second folder. Expected: the target is the new session; the **Session** key
   says "2 sessions", pressing it changes the target and **Continue** shows the new folder. Exit one session (`/exit`):
   Settings → Claude says "1 session connected", the target returns to the remaining session.
6. A session opened with plain `claude` is not a candidate. Turn the switch off: the keys say "Off on the Mac" and cannot be pressed.
   Uncheck the iPad: pressing gives an error. While connected over VPN: pressing gives an error.
7. Quit DeckHost, open it after 10 s. Expected: the sessions reconnect within ~5 s.

### 2.17a New Claude session from the iPad (security.md 5.18)

With 2.17's setup (switch on, iPad marked). After the update the Claude page has a **New Session** key if the
page was still the default; otherwise add one in the page editor (+, **New Claude Session**, **Choose…**).

1. Press **New Session** (no folder: home). Expected: a new Terminal window in `~` runs `claude --dangerously-load-development-channels
   server:deckos`; confirm the channel prompt on the Mac. Settings → Claude counts one more session and the reply keys show it.
   No `new-session-*.command` stays in `~/Library/Application Support/deckOS/run/`.
2. In the editor choose a project folder; the key says `in <folder>`. Press: the window opens in that folder. Type `/exit`:
   a shell stays in the folder.
3. Choose **iTerm** in the editor (if installed). Press: the session opens in iTerm. If iTerm does not run it, note it
   (the key reports an error; Terminal is the default).
4. Press twice within 5 s (or from two devices): only one window opens. Rename the folder in Finder and press: error, no window.
5. Turn the switch off: the key says "Off on the Mac". Uncheck the iPad: pressing gives an error. Over VPN: error.

### 2.18 iPhone

1. Install with `install-remote.sh --iphone` (1.3) and pair. Expected: the Mac lists the iPhone; the iPad
   stays connected.
2. Portrait, **Home**: the clock full width on top, the Smart Stack below on the left with four Dock keys
   beside it, the fifth Dock key under the stack. Nothing overlaps; all fits without scrolling.
3. Portrait, **Mac**: CPU and Memory side by side, Top CPU full width below, GPU and Network at the bottom.
   **Claude** and **Music** (card full width, volume fader below) also fit.
4. Press a key and hold a fader in portrait: the same action as the same control on the iPad.
5. Turn the iPhone sideways (desk mode). Expected: the iPad's 5 × 3 grid, smaller; swipe and the tab bar work.
6. Tab bar: upright, a glass capsule of icons under the deck; sideways, small icons in the title
   bar beside the "…" button. The current tab highlighted, no titles. A waiting Claude, Codex or Antigravity session puts a red number on the tab with the Needs You tile
   (Home in the default layout). Hold the bar: every page. Swipe right to left: the next tab's page
   comes in from the right, also from Codex or Antigravity to Audio.
7. A permission prompt: the card fits the width; Deny and Allow work.

### 2.19 Own layouts per screen

The page editor (2.20) writes these layouts; to test the remotes alone, add one by hand. In `config.json`, on the **Deck** page (any page with
at least three keys), add after `controls` (use your own control IDs):

```json
"layouts": {
  "phonePortrait": { "<key 1>": { "col": 3, "row": 0 }, "<key 2>": { "hidden": true } },
  "padPortrait": { "<key 1>": { "col": 0, "row": 0, "colSpan": 3, "rowSpan": 2 } },
  "phoneLandscape": { "<key 1>": { "col": 4, "row": 2 } }
}
```

1. **Reload**. Expected: no error in the panel. A wrong control ID or `"col": 4` under `phonePortrait`:
   "Invalid iPad portrait or iPhone layout on page …", the old configuration keeps running.
2. iPhone portrait, that page. Expected: a fixed 4 × 6 grid under the page title, no scrolling; key 1 in
   the top right corner, key 2 missing, the other keys from the top left in iPad order. Other pages still
   show the scrolling column.
3. Press key 1 and another key. Expected: the same action as on the iPad.
4. iPhone landscape. Expected: key 1 bottom right, the rest in free cells.
5. iPad portrait. Expected: a 3 × 5 grid, key 1 big (3 × 2) on top, the rest below. iPad landscape: as
   before. A narrow iPad window (Split View): the four-column reflow, as before.
6. Remove `layouts`, **Reload**. Expected: everything as before on every screen.

### 2.20 Page editor (Mac)

1. Menu bar → **Edit Pages…**. Expected: Settings opens on **Pages**: pages left, the first page in an
   iPad-shaped grid, "No key selected" right. `~/Library/Application Support/deckOS/backups/` has no new file yet.
2. Click **+** on an empty place. Expected: a "New Key" appears there and on the iPad at once; a backup
   `config-<date>-<time>.json` appears (one per DeckHost run).
3. Right side: title "Calculator", Action **Open App** > **Choose App…** > Calculator. Expected: the app's
   icon on the key; pressing it on the iPad opens Calculator.
4. Action **Keyboard Shortcut** > click the box > press ⌘N. Expected: "⌘N"; with Finder in front the iPad
   key opens a new Finder window. Escape while recording leaves the old shortcut. (Shortcuts macOS
   keeps for itself, such as ⇧⌘4, may not reach the box; type them in config.json.)
5. Drag the key onto another 1 × 1 key. Expected: they swap, on the iPad too. Drag onto a bigger key:
   "That place is taken."
6. **Undo** twice. Expected: the previous state, on the iPad too.
7. Layout **iPhone Portrait**: "Automatic…", the grid dimmed. Drag a key to another place. Expected:
   "Customized…", the iPhone shows a fixed grid with the key there (2.19); the iPad does not change.
   **Hide on iPhone Portrait** on another key: it moves to the "Hidden" row and disappears on the iPhone
   only. **Reset to Automatic**: the scrolling column again.
8. Action **System** > **Shut Down**: "Ask on the Mac before running" turns on by itself.
9. **+** page, rename it "Test" (Return), move it up, add a **Go to Page** key to it on another page, then
   **−** on "Test". Expected: "The key “…” goes to this page. Change it first."
10. Change a key title in config.json by hand, save, do not reload; move a key in the editor. Expected: "config.json was
    changed outside the editor. Reload first." and nothing written.

## 3. Troubleshooting

- **The iPad stays on "Looking for Mac…":** Is it the same Wi-Fi (guest networks isolate devices)? On the iPad, Settings >
  Privacy & Security > Local Network > is deckOS on? Does the panel say "Listening" or "N device(s) connected"?
- **"The identity of the Mac found does not match…":** The Mac's key changed (new signature, deleted key) or
  another device is posing as the Mac. If you installed a new version on the Mac, pair again (below)
- **"The Mac does not recognize this iPad":** The iPad was removed from the Mac: pair again (below)
- **"The Mac found is not the paired Mac":** There is another deckOS with the same name on the network; make sure the right Mac is
  on, and if needed forget and pair
- **Keys say "Permission needed":** In System Settings > Privacy & Security > Accessibility turn DeckHost on; if it still
  says so, remove it with **–**, then **Allow…** in Settings → General → Permissions. For shut down/restart/log out, the Automation permission
- **Keys are dim, with no badge:** No connection, or the action is not supported yet (`url.open`, `system.volume`,
  `system.mute`, scripts)
- **Mixr controls say "Mixr off":** Is Mixr running? Does `control.sock` exist (1.4)? If it is an old version, update with the install
  command
- **"Waiting for data" on the Dashboard:** Is the bridge setting in `~/.claude/settings.json` (1.6), and was `claude`
  restarted? Limits arrive only on Pro/Max and after a session's first response
- **"config.json was not loaded" in the panel:** The row gives the reason; fix it with **Edit…** on the row (or **Open…** in Settings → General), then **Reload**.
  The old configuration keeps working
- **"Claude permission prompts off: …" in Settings → Claude:** The socket could not be created (the `run/` folder or path length); the reason is
  on the row. The terminal asks the question as before
- **Remote stays on "Connecting…":** Is the VPN switch on in the Mac, is the address showing, is the address on the iPad
  correct, are both devices on Tailscale, does `lsof -nP -iTCP:48590 -sTCP:LISTEN` show DeckHost

Logs (in Console or in Terminal):

```sh
log stream --predicate 'subsystem == "com.efegunay.deckos.host"' --level info
```

For the Claude permission card, narrow the category: `AND category == "claude-permission"`. Re-pairing:
on the iPad Settings > **Forget This Mac** > **Forget**, scan the QR with **Pair Device…** on the Mac, then remove the old iPad
entry from Settings → Devices.
