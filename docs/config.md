# deckOS configuration file

What the keys do on the Mac is defined only in this file (security.md K2). The iPad never sees this
file; the host sends it only the layout and the key states (protocol.md 7.1, security.md K1).

- Location: `~/Library/Application Support/deckOS/config.json` (file `0600`, folder `0700`,
  security.md 6).
- On first launch the default layout is written: the Home, Claude, Mixer, Music, Deck and Apps
  pages with their own layouts (`docs/examples/default-config.json`, written by
  `scripts/default-layout.py`); the remote shows them as the Home, AI, Audio and Deck tabs
  (protocol.md 7.3). Home has the Needs You tile, the Claude rings, a stack with Now Playing,
  weather and the calendar, and a stack with the Mac's CPU, memory, GPU, network and top apps;
  your app keys and shortcuts are on Deck. When DeckHost finds Codex it adds the Codex page next to
  Claude ("Codex page"). No script is needed. If the file is missing it is written
  again; deleting it brings the default back.
- Editing: in the menu bar, deckOS → **Settings…** (⌘,) → **General** → config.json → **Open…** (opens
  the file in the default JSON editor, or shows it in Finder if there is none; if you use TextEdit, turn off smart quotes,
  otherwise the JSON breaks). After saving,
  choose **Reload** (⌘R, in the panel or in Settings → General). A connected iPad receives the new layout immediately.
- If the file cannot be read (no permission, a folder instead of a file) or is invalid, the file is
  left untouched and the running configuration is kept (at launch the default layout is used in memory
  only). The panel warns, and Settings → General shows the reason ("Not loaded: …"). The default is written only when the file does not exist at all.
- Most of the file can be changed without editing it: see "Page Editor" below.

## Page Editor

Menu bar → **Edit Pages…** (or Settings → **Pages**) shows the pages on the left, the selected page in
the middle and the selected key on the right.

- **Pages:** **+** adds a page, **−** removes it (refused while a key of another page goes to it; its
  automatic page rules go with it), the arrows change the order, the title field renames it (Return).
  Apps, Audio, FL Mixer, Ableton Live and Logic Pro pages are made by deckOS and cannot be edited.
- **Ready-made pages:** the grid button next to **+** adds the "FL Studio Mixer", "Ableton Live Mixer" or "Logic Pro
  Mixer" page (see those sections below).
- **Layout:** iPad Landscape (the base, `col`/`row`), iPad Portrait, iPhone Portrait, iPhone Landscape
  (`layouts`, see "Layouts" below). Another layout is "Automatic" until you drag a key in it or press
  **Customize**; **Reset to Automatic** removes it.
- **Keys:** click **+** on an empty place of the iPad Landscape layout to add a key; drag a key to
  move it (onto a key of the same size: the two swap); click a key to change its title, action, "Ask on
  the Mac before running" (`confirmOnMac`, K8), size, or to delete it (a smart stack is deleted as a whole). In another layout, **Hide on …**
  leaves it out there only; drag it back from the "Hidden" row to show it.
- **Actions the editor writes:** Open App (chosen in Finder or from the running apps, optional display),
  Keyboard Shortcut (recorded by pressing the keys; Escape cancels), Run Shortcut, Open URL, Media
  Control, Mixr Audio (volume up/down, mute output, mute microphone, push to talk), Go to Page and
  System. Other actions (scripts, Claude replies, OBS, MIDI, OSC, per-app Mixr, Dashboard tiles) are
  shown and kept as they are, and are written in the file only (K4, security.md 5.16).
- Every change is checked like a hand edit, saved to the file at once and sent to connected devices;
  **Undo** takes back the editor's last changes. Before the editor's first save after DeckHost starts,
  the file is copied to `backups/config-<date>-<time>.json` next to it (the 10 newest are kept).
- Like the Settings switches, the editor rewrites the file in a tidy format (unknown fields are not
  kept). If the file was changed by hand and not reloaded, or does not load, nothing is written:
  **Reload** first. Undo is not available after a change made outside the editor.

## Format

```json
{
  "schemaVersion": 1,
  "pages": [ { "pageID": "main", "title": "Home", "controls": [
    { "controlID": "safari", "kind": "key", "col": 0, "row": 0, "title": "Safari",
      "action": { "type": "app.open", "bundleID": "com.apple.Safari" } }
  ] } ],
  "settings": { "allowScripts": false, "allowVPN": false }
}
```

| Field | Meaning |
|---|---|
| `controlID` | Unique ID (across the whole file, not just per page). |
| `kind` | `key`; also `fader` and `rotary` for Mixr audio actions (below). |
| `col`, `row` | The grid is 5 columns × 3 rows; `col` 0...4, `row` 0...2. `colSpan`/`rowSpan` are optional. |
| `title` | The text shown on the key. |
| `action` | One of the actions below. If missing, the key is empty and disabled. |
| `enabled` | Optional, default `true`. |
| `vpn` | Optional, only on a `push` tile: if `"hide"`, an iPad connected over VPN sees only the title and the text "Hidden" (security.md 5.11). |
| `confirmOnMac` | Optional. If `true`, the action runs when you choose "Run" on the Mac (K8). If omitted, it is `true` for system actions that cannot be undone and `false` for the others. `key` only: if it is `true` on a fader or rotary control, the configuration is invalid (no prompt is opened on the Mac for every value). |
| `layoutVersion` | Top level, optional. Written by DeckHost and `pano-layout.py`: the newest layout update already in the file ("Layouts after an update"). |

`pages` can hold several pages; the iPad shows the first page first. You move between pages with
page keys (below). Every page uses the same 5 × 3 grid.

### Settings (`settings`)

| Field | Default | Meaning |
|---|---|---|
| `allowScripts` | `false` | Allow shell and AppleScript actions (K4). Scripts do not run yet. |
| `allowVPN` | `false` | Allow access over VPN (security.md 9). The switch in Settings → Devices writes this field. |
| `allowScriptsOverVPN` | `false` | Run scripts on remote (VPN) connections (security.md 9). Can only be turned on in the file. |
| `claudeReplies` | `false` | Fixed reply from the iPad to Claude (`claude.reply`, security.md 5.16) and new sessions (`claude.newSession`, 5.18). The switch in Settings → Claude writes this field. |
| `claudeApprovals` | `false` | Send Claude Code permission prompts to the iPad (security.md 5.5). The switch in Settings → Claude writes this field. Which iPad may answer is chosen per device, under **Can Reply to Claude** in Settings → Claude. |
| `obsPort` | `4455` | OBS WebSocket port, 1024-65535 (`127.0.0.1` only, security.md 5.12). Kept on import. |
| `idleHomeMinutes` | `5` | An iPad left untouched for this many minutes returns to the first page. `0` turns it off, at most 240. It does not return while an automatic page rule is in effect. |

In an imported configuration, `allowScripts`, `allowVPN`, `allowScriptsOverVPN` and `claudeApprovals` always come in turned off (K4).

## Pages (Stage 5)

```json
{ "controlID": "medya", "kind": "key", "col": 0, "row": 2, "title": "Media ›",
  "action": { "type": "page", "pageID": "media" } },
{ "controlID": "geri", "kind": "key", "col": 0, "row": 0, "title": "‹ Back",
  "action": { "type": "page", "back": true } },
{ "controlID": "sonraki-sayfa", "kind": "key", "col": 4, "row": 0, "title": "›",
  "action": { "type": "page", "direction": "next" } }
```

| `action` | What it does |
|---|---|
| `{ "type": "page", "pageID": "…" }` | Goes to that page. The `pageID` must exist in the file. |
| `{ "type": "page", "back": true }` | Returns to the previous page; to the first page if there is no history. |
| `{ "type": "page", "direction": "next" }` / `"previous"` | The next / previous page in file order; wraps around to the start or end at the ends. |

- A page key changes only that iPad's view; nothing runs on the Mac (protocol.md 7.3,
  security.md 5). Two iPads can be on different pages.
- At the top the iPad shows the page name and a dot for each page. Swiping left/right on the iPad,
  or tapping a dot, moves to the next/previous page in file order or to that page (does not wrap at
  the ends; protocol.md 7.3). You cannot swipe to menu pages; while in a menu, swipes and dot taps
  are ignored (leave with "‹ Back").
- When the configuration is reloaded the iPad stays on the same page; if the page was deleted it
  returns to the first page.

### Layouts for iPad portrait and iPhone (`layouts`)

`col`, `row`, `colSpan` and `rowSpan` are the iPad landscape layout (5 × 3), the base. A page can
also give its own layout for three other screens; a screen it leaves out is drawn automatically, as
before (iPhone portrait: a Home Screen-like column in the base order; iPad portrait and iPhone
landscape: the base grid as it is).

| Layout | Grid |
|---|---|
| `padPortrait` | 3 columns × 5 rows |
| `phonePortrait` | 4 columns × 6 rows (like the Home Screen) |
| `phoneLandscape` | 5 columns × 3 rows |

```json
{ "pageID": "deck", "title": "Deck", "controls": [ … ],
  "layouts": {
    "phonePortrait": {
      "spotify": { "col": 0, "row": 0 },
      "playing": { "col": 0, "row": 2, "colSpan": 4, "rowSpan": 2 },
      "lock": { "hidden": true }
    }
  } }
```

- Each entry gives a control's place in that layout (`colSpan`/`rowSpan` default to 1), or
  `{ "hidden": true }` to leave it out of that layout only. The control stays on the page
  everywhere else. One exception: on the first page, a key of the bottom row (the Dock) hidden in
  `phonePortrait` while the other Dock keys are in that layout's bottom row is still drawn there,
  in the Dock row (protocol.md 7.1 "Dock row").
- A control the layout does not name (for example, a key added later) goes to the first free place
  in the base reading order (row, then column), with its base size cut to fit the grid. If there is
  no room, it is hidden in that layout.
- The configuration is invalid if an entry names a control that is not on the page, leaves the
  grid, or overlaps another control. It is also invalid if the members of a smart stack are not
  all at the same place (or all hidden, or all left out), if the layout name is unknown, or if
  `layouts` is on a dynamic page.
- Hiding only changes what is drawn. It is not a permission: the key works the same way
  (security.md K1).

#### Layouts after an update (`layoutVersion`)

New layouts for the Dashboard pages come with the app; you do not run a script after an update.
When DeckHost starts, or on **Reload**, and `config.json` has a `layoutVersion` lower than the
version this build ships (now `4`), DeckHost:

1. copies the file to `backups/config-<date>-<time>.json` (as the page editor does),
2. adds only the layouts these pages do not have yet: a layout you made (page editor or by hand) is
   never replaced, and no page, key or action is added, moved or removed,
3. writes the file with the new `layoutVersion` (in the tidy format, as the Settings switches do)
   and sends it to connected devices.

The versions: `1` adds the iPad portrait and iPhone portrait layouts of Home, Claude, Mac and Music
(as `scripts/pano-layout.py` writes them). `2` is for a file that is still the sample earlier
versions wrote at first launch (Home with apps, shortcuts and page keys, Media, Apps, Audio), with
not one page, key or title changed: its pages become the default above (the apps move to the Home
Dock, the shortcuts and system keys to Deck, Media and the page keys go, as the script does).
Settings and automatic page rules stay; a rule to the old Media page counts as an edit. A file you
changed in any way keeps its pages; run `scripts/pano-layout.py` for the Dashboard pages then.
`3` adds the **New Session** key (`claude.newSession`, "New Claude session" below) to a Claude page
that is still exactly version 2's default (same tiles, places, layouts and title): the page becomes
today's default, where the token and off-Mac tiles are narrower to make room. A Claude page you
changed keeps its tiles; add the key in the page editor (+, then **New Claude Session**).
`4` is for a file that is still version 2's or 3's default (`docs/examples/phonebox-config.json`,
with or without the Codex page DeckHost added) with not one page, key or title changed, and no
automatic page rule to the Mac page: its pages become today's default above (Needs You on Home, the
Mac page's tiles in a Home stack, no tokens-per-minute tiles, app keys on Deck). Any other file
keeps its pages; **Use New Layout…** below moves it on request.
With the Dashboard tiles the host starts what they read (security.md 5): macOS asks for Calendar
access, the weather tile asks Open-Meteo for the city in Settings (Istanbul until you set one), and
Now Playing reads Music/Spotify (macOS may ask for Automation). The Music page's volume fader
needs Mixr.

It runs once per version: a layout you reset to automatic afterwards stays automatic. A page is
skipped when it has the Dashboard's `pageID` but none of its tiles, or when the layout would not be
valid on it (for example a stack you changed). On Home in iPhone portrait the Dock keys go to the
bottom row, as with the script. If the backup or save fails, the menu shows "New Page Layouts Not
Saved" and the file runs as it is; the next start or Reload tries again. A file with none of these
pages (and not the untouched sample) is not touched. The rewrite drops unknown fields and invalid automatic page rules, as any
save from Settings does (the backup keeps them). The Claude page's layouts and Home's iPhone
portrait layout fill their grid, so a key you added to those pages is hidden there until you
place it in the page editor. Remove `layoutVersion` from the file to run it again.

### Automatic Pages (`autoPages`)

Rules that take the iPad to a page when something happens on the Mac. The rules exist only in this
file; the iPad can only request a page by swiping and with the page dots (protocol.md 7.3, K1).

You do not need to write the rules by hand: in the Mac app, **Settings → Pages → Edit Rules…**
adds rules, deletes them, changes their order and chooses `settings.idleHomeMinutes`. Every
change is written to the file immediately and takes effect without a reload. As with the Settings
switches, the file is rewritten in a tidy format: unknown fields and broken rules skipped while
reading are dropped; nothing is written to a file that failed to load or to rules that were changed
by hand and not reloaded (Reload first). The window rejects a second rule for the same condition
(only the first would run), a page that is not in the file, and an `app` that does not look like a
bundle ID. For `app.front` you choose from the running apps or type a bundle ID; only the bundle ID
goes into the file.

```json
"autoPages": [
  { "when": "claude.waiting", "page": "claude" },
  { "when": "app.front", "app": "us.zoom.xos", "page": "toplanti" },
  { "when": "media.playing", "page": "muzik" }
]
```

| `when` | When it applies |
|---|---|
| `claude.waiting` | A Claude Code session is waiting for you (session list hooks, Dashboard) or there is an open permission prompt |
| `media.playing` | Music or Spotify is playing (the data of the Now Playing card) |
| `app.front` | The app with the bundle ID in the `app` field is the frontmost app on the Mac |

- Order matters: if more than one rule applies at the same time, the first in the list wins. A rule
  that goes to a page not in the file, has an unknown `when`, or is `app.front` without an `app` is
  ignored; at most 16 rules are read.
- When a rule applies, every connected iPad goes to that page; an iPad touched in the last 15
  seconds is waited for, the page does not change under a finger. When the rule ends, if the iPad is
  still on that page it returns to its previous page; if you moved to another page it stays where it is.
- For `claude.waiting` and `media.playing` the relevant data source must be on (Claude Code Bridge
  set up, a Now Playing tile present).
- The iPad also shows a dimmed night clock between 22:00 and 07:00 after 2 minutes without a touch;
  a touch dismisses it. While charging and connected to the Mac, the iPad screen does not turn off.

## Dynamic Pages (Stage 6)

Pages whose controls deckOS generates from the Mac's current state. `controls` is not written:

```json
{ "pageID": "apps", "title": "Apps", "dynamic": "apps" },
{ "pageID": "audio", "title": "Audio", "dynamic": "audio" }
```

These pages are reached like any page: page dots, swipe, the page overview or a page key (e.g.
`{ "type": "page", "pageID": "apps" }`). They have no "‹ Back" key; their menus do.

**Apps (`apps`)**: Every open app visible in the Dock is a key (at most 14; "More ›" for the
rest). Pressing a key opens a menu:

| Key | What it does |
|---|---|
| Bring to Front | Brings the app to the front (shows it if hidden). |
| → display name | Moves the app's windows to that display and brings it to the front. A display that is not connected is not shown; the Mac's own display is labeled "Mac Display". Needs the Accessibility permission. |
| Quit | Normal quit: if the app has unsaved work it asks by itself. Disabled for Finder. |
| ‹ Back | Returns to the app list. |

The menu is bound to the app that was on the key at the moment it was pressed; even if the list
changes in the meantime it does not quit a different app (security.md 5.1).

**Audio (`audio`)**: Every app playing sound, as reported by Mixr, is a column (at most 4; "More ›"
for the rest). A column has a fader (app volume), a mute key and an output key. The output key
opens a menu: "System Output" or one of the connected audio devices is chosen (the selected one
carries a "Selected" badge). For Music and Spotify the menu also has "Play/Pause" (macOS asks for
Automation permission on first use). The column on the right is the system output volume (two cells tall) and "More ›".
Without Mixr on the Mac the remotes do not show this page or any Mixr key (no Audio tab or Mixer
switch); it comes back once Mixr is installed or opened. The page stays in the file.

- An app that stops playing stays in place as "Not playing" as long as it remains open on the Mac.
  Music and Spotify are shown while open even if they are not playing (for the play key).
- There is no play/pause for browsers and GeForce NOW (there is no reliable general way); use
  volume and mute.
- When Mixr is off the columns say "Mixr off".

## Dashboard Tiles

If a `key` gets `show`, the key becomes a tile that shows data from the Mac (protocol.md 7.6).
With `colSpan: 2` it can be two cells wide. If `title` is not written, the default title is used.
`action` is optional; without it the tile only displays.

```json
{ "pageID": "pano", "title": "Dashboard", "controls": [
  { "controlID": "claude5", "kind": "key", "col": 0, "row": 0, "colSpan": 2, "show": "claude.fiveHour" },
  { "controlID": "claudeWeek", "kind": "key", "col": 2, "row": 0, "show": "claude.sevenDay" },
  { "controlID": "claudeSessions", "kind": "key", "col": 3, "row": 0, "colSpan": 2, "show": "claude.sessions" },
  { "controlID": "deckos", "kind": "key", "col": 4, "row": 2, "show": "deckos.connection" },
  { "controlID": "panoGeri", "kind": "key", "col": 0, "row": 2, "title": "‹ Back", "action": { "type": "page", "back": true } }
] }
```

| `show` | Shows |
|---|---|
| `claude.fiveHour` | What percentage of the Claude 5-hour usage limit has been used, when it resets; when it will fill at this pace (pace notch, protocol.md 7.6) |
| `claude.sevenDay` | The weekly limit, in the same format. While these two tiles (or `claude.offMac`) are present, DeckHost runs `claude -p /usage` every 10 minutes, so it stays current even when there is no session on the Mac (security.md 5.17) |
| `claude.rings` | The 5-hour limit, the weekly limit and the active session's context as three nested rings, like the Fitness app's Activity rings; best at 2 × 2 or larger. Runs `claude -p /usage` like the two limit tiles |
| `claude.offMac` | Estimate of Claude usage off the Mac (cloud sessions, claude.ai): how many dollars and tokens today, what percentage of the 5-hour limit. It is calibrated by the spend per percent of the sessions on the Mac; until the first Mac session it shows only the percentage |
| `codex.fiveHour`, `codex.sevenDay` | Codex's 5-hour and weekly usage limits, in the same format as Claude's (including pace). Codex CLI must be installed on the Mac and signed in with ChatGPT; DeckHost runs `codex app-server` only while this tile exists (security.md 5.15) |
| `codex.rings` | Codex's two usage limits as nested rings like `claude.rings`, and a third ring for the context of the newest request when Codex reports the model's context window. Runs `codex app-server` like the two limit tiles |
| `codex.sessionList` | Codex sessions on the Mac like `claude.sessionList` (waiting for approval, running, idle; folder name and duration). Needs the Codex hooks: deckOS Settings → **Integrations** → Codex → Set Up… (security.md 5.15) |
| `codex.tokenRate` | Tokens of Codex model requests in the last 60 seconds and a graph of the last 10 minutes, like `claude.tokenRate`. Needs the Codex hooks |
| `codex.today` | Codex tokens (input including cached input, and output, of every model request) and prompts since midnight. Kept in memory: after DeckHost restarts it counts from zero. Needs the Codex hooks |
| `home.needsYou` | Home's "Needs You" list: Claude Code and Codex sessions that wait for you (a permission prompt or a question), then turns that ended in the last 15 minutes, each with its AI's mark; "Nothing waiting" otherwise. Uses the same hooks as `claude.sessionList` and `codex.sessionList` (folder name and state only) |
| `claude.sessions` | The number of Claude Code sessions that ran on the Mac in the last 10 minutes, model, context fullness, estimated cost (at list price, not the real bill) |
| `deckos.connection` | This iPad's connection (local network or VPN) and the number of paired devices |
| `claude.sessionList` | Claude Code sessions: which one is waiting for you (red), which is running, which is idle; project folder name and duration. If the tile is 2 rows tall (`rowSpan`) or wide, more rows fit |
| `media.nowPlaying` | The Now Playing card: the song playing in Music or Spotify, cover, progress; the back, play/pause and forward buttons control that app (security.md 5.6). `colSpan: 2`, `rowSpan: 2` is recommended for the card; no `action` needed |
| `weather` | Weather: temperature, condition, high/low; if the tile is at least 2 cells wide and 2 rows tall, an hourly strip, and with 3 rows a 7-day list too. The city is chosen in Settings → **Integrations** with "Weather → City" or with `settings.weatherCity` (default Istanbul). Data comes from Open-Meteo (security.md 5.7) |
| `mac.cpu`, `mac.gpu`, `mac.memory`, `mac.network` | This Mac's processor, graphics processor, memory and network usage; a stock-chart-style graph of the last 2 minutes. Temperature and power are not shown (no public API, security.md 5.8). `colSpan: 2` is recommended |
| `calendar.next` | Calendar: today's date, the next 3 events at most (within 48 hours) and a countdown to the first. On first launch macOS asks for calendar permission. While connected over VPN, event titles are hidden (security.md 5.9). `colSpan: 2` is recommended |
| `clock` | Lock screen clock: date, large time (the iPad's own clock) and, next to the date, a short status summary: Claude 5-hour usage, a pending permission prompt or session, the song playing (protocol.md 7.6). `colSpan: 2`, `rowSpan: 2` is recommended |
| `mac.topApps` | The 5 apps at most that used the most processor in the last 1 minute, with their icons and percentages (like Screen Time). Only apps visible in the Dock are counted, not background processes (security.md 5.8). `rowSpan: 2` is recommended |
| `claude.tokenRate` | The tokens spent by Claude Code sessions on the Mac in the last 60 seconds (total; output and cache reads separately) and a small graph of the last 10 minutes |
| `push` | A value pushed by a script on the Mac to `127.0.0.1:4318`; the name is in the `"push": "<name>"` field (below, Home and Studio Tools) |

**Smart Stack:** to put several tiles in the same cell, give them the same `stack` name and write the
same `col`, `row`, `colSpan`, `rowSpan` on all of them. The iPad shows one of them; swiping up /
down moves to the next one (like the iPadOS Smart Stack). If the stack contains `claude.sessionList`
or `media.nowPlaying`, the stack automatically rotates to that tile when a Claude session is waiting
or a song starts playing (15 s after the last touch). Rules: 2-6 tiles in a stack, all of them
`key` (no faders or rotaries), all in the same cell; no other control can enter the stack's area,
even partially. The name is valid within the page. A configuration that does not follow these rules
is not loaded, and Settings → General shows the error. Overlap among controls that do not carry `stack` is
still not checked, as before.

```json
{ "controlID": "yiginMuzik", "kind": "key", "col": 3, "row": 0, "colSpan": 2, "rowSpan": 2,
  "stack": "sag", "show": "media.nowPlaying" },
{ "controlID": "yiginClaude", "kind": "key", "col": 3, "row": 0, "colSpan": 2, "rowSpan": 2,
  "stack": "sag", "show": "claude.sessionList" },
{ "controlID": "yiginHava", "kind": "key", "col": 3, "row": 0, "colSpan": 2, "rowSpan": 2,
  "stack": "sag", "show": "weather" }
```

**Claude Code connection:** in DeckHost, Settings → **Claude**, press **Set Up…** on the **Claude Code Bridge** row.
These lines are copied to the clipboard; add them inside the outermost `{ }` in `~/.claude/settings.json`
(if you already have an `env` block, add its lines to it; do not write a second `env`):

```json
"statusLine": { "type": "command", "command": "'/Users/<you>/Library/Application Support/deckOS/bin/deckos-claude-bridge'" },
"env": {
    "CLAUDE_CODE_ENABLE_TELEMETRY": "1",
    "OTEL_METRICS_EXPORTER": "otlp",
    "OTEL_EXPORTER_OTLP_METRICS_PROTOCOL": "http/json",
    "OTEL_EXPORTER_OTLP_METRICS_ENDPOINT": "http://127.0.0.1:4318/v1/metrics",
    "OTEL_METRIC_EXPORT_INTERVAL": "10000"
},
"hooks": {
    "SessionStart": [{ "hooks": [{ "type": "command", "command": "'/Users/<you>/Library/Application Support/deckOS/bin/deckos-claude-hook'", "timeout": 3 }] }],
    "UserPromptSubmit": [ …same… ],
    "PreToolUse": [{ "hooks": [{ "type": "command", "command": "'/Users/<you>/Library/Application Support/deckOS/bin/deckos-claude-hook'", "async": true }] }],
    "PostToolUse": [ …same as PreToolUse (async)… ],
    "Notification": [ …same… ],
    "Stop": [ …same… ],
    "SessionEnd": [ …same… ]
}
```

`statusLine` feeds the limit and session tiles, `env` the tokens/min tile, `hooks` the session list
(Settings copies the full text; if you already have a `hooks` block, add the events to it). An `env`
change takes effect in newly started Claude Code sessions. Token data goes to DeckHost's
`127.0.0.1:4318` address, which is reachable only from this Mac (security.md 5.3); if another
OpenTelemetry collector of yours already uses this port, the panel says "in use".

Because `PreToolUse` and `PostToolUse` run on every tool call, they run in the background with
`"async": true` and Claude Code does not wait for them (security.md 5.4). If you copied the block
with a version from before this line, change these two lines or copy the block again with "Set Up…".

If you already have a `statusLine` command, do not lose it: pass it as a quoted argument after the
bridge, and the terminal display stays the same, e.g.
`"command": "'…/deckos-claude-bridge' '~/.claude/statusline.sh'"`.

- Limit percentages come only with a Claude Pro, Max or Ultra subscription and after a session's
  first response; the value belongs to the whole account (including sessions running in the
  cloud), but it is refreshed only when a Claude Code session on the Mac makes a request.
- The status line is a feature of Claude Code's terminal (CLI).

#### Use New Layout

Settings → **General** → Layout → **Use New Layout…** moves an edited file to today's default
pages (DeckCore `NewLayout.swift`). After you confirm, DeckHost reads `config.json` as it is on
disk, copies it to `backups/` and then:

- replaces the pages `ana` (Home), `claude`, `codex`, `antigravity`, `audio`, `muzik`, `main` (Deck)
  and `apps` with today's defaults and removes the old Mac page (`durum`); the Codex and
  Antigravity pages are kept (or added if the tool is found on this Mac and the page was not
  explicitly removed in the Page Editor) when the file had them or a matching tile,
- moves the keys you added to those pages (a key with an action that is not a page key and not
  already on a default page) to free cells on Deck, in page order; keys that do not fit, and the
  faders, tiles and page keys you added there, are removed and listed in Settings,
- keeps every other page (after the default pages), the settings, and the automatic page rules
  whose page still exists; on those pages, page keys to a page that is gone are removed and listed,
  and a second Apps or Audio page of yours is removed (only one of each may exist),
- saves the file with the current `layoutVersion` and reloads.

If the file does not load, the result would not validate (for example one of your pages uses a
default control ID; Settings names it), or the backup or save fails, nothing changes. To undo,
copy the backup back as `config.json` and choose **Reload**.

### Codex page

When DeckHost starts or reloads `config.json` and finds the Codex CLI at one of its known paths,
`~/.codex`, or `/Applications/Codex.app` (security.md 5.15), it adds a **Codex** page once for the
current offer version, right after the Claude page: `codex.rings` (2 × 2), `codex.sessionList`
(3 × 2) and `codex.today` (5 × 1; before layout version 4 also `codex.tokenRate`), with the Claude
page's iPad portrait and iPhone portrait layouts (DeckCore `CodexPage.swift`). It backs up
`config.json` first (`backups/`, like a layout update) and changes nothing else. Summary Codex tiles
on Home (`ana`) do not block adding the dedicated page, and colliding control IDs are deduplicated.
If you delete the page in the Page Editor, it is marked dismissed and is not added automatically
again (you can restore it anytime from Setup Assistant or Page Editor → Add Ready-Made Page → Codex);
if any non-Home page already has a `codex.*` tile, nothing is added. Without Codex nothing is
written and the next launch or Reload looks again.

The limits need no setup (Codex signed in with ChatGPT). Sessions, tokens and today's total come
from Codex hooks: deckOS Settings → **Integrations** → Codex → **Set Up…** shows the change to
`~/.codex/hooks.json` and writes it with a backup (and adds the Codex page if missing); then type
`/hooks` in Codex and trust the deckOS hooks (Codex skips new hooks until you do).

### Antigravity page

When DeckHost starts or reloads `config.json` and finds Antigravity (`Antigravity.app`,
`Antigravity IDE.app`, `~/.gemini/antigravity` or `agy`) at one of its fixed paths
(security.md 5.21), it adds an **Antigravity** page once for the current offer version, right after
the Codex page (or Claude): `antigravity.rings` (2 × 2), `antigravity.sessionList` (3 × 2) and
`antigravity.today` (5 × 1), with iPad portrait and iPhone portrait layouts matching the Codex page
(DeckCore `AntigravityPage.swift`). It backs up `config.json` first and changes nothing else. Like
the Codex page, summary tiles on Home (`ana`) do not block adding the page, colliding control IDs
are deduplicated, and deleting the page in the Page Editor marks it dismissed so it is not added
automatically again (it can be restored anytime from Setup Assistant or Page Editor → Add Ready-Made
Page → Antigravity).

Usage limits need no setup (read from the `agy` CLI). Sessions and today's total come from
Antigravity hooks: deckOS Settings → **Integrations** → Antigravity → **Set Up…** shows the change
to `~/.gemini/config/hooks.json` and writes it with a backup (and adds the Antigravity page if
missing).

### Phonebox layout

To arrange the Dashboard pages in the phonebox order, in Terminal on the Mac, in the repo folder:

```sh
python3 scripts/pano-layout.py            # to see it first: --dry-run
```

Then in the menu bar choose deckOS → **Reload** (⌘R). The page order becomes:

| Page | Contents |
|---|---|
| Home | Lock screen clock (3 × 2) with its summary line, the Smart Stack on the right (Now Playing, Claude sessions, weather, calendar), and at the bottom the Dock: up to 5 of your keys |
| Claude | Activity rings (`claude.rings`: 5-hour, weekly, context, 2 × 2), the session list, tokens/min, off-Mac usage (`claude.offMac`) |
| Mac | CPU and memory (2 × 2), GPU and network graphs; Top CPU |
| Music | Now Playing (4 × 3) and a system volume fader (`mixr.output.volume`, needs Mixr) |
| Deck | Your key page (`main`, or the first non-dynamic page if there is none) |
| … | Your other pages, then Apps and Audio (dynamic) |

The four Dashboard pages also get their own iPad portrait and iPhone portrait layouts (`layouts`,
widget sizes on the 3 × 5 and 4 × 6 grids; iPhone landscape uses the base grid). A layout you made
for one of these pages in the Mac page editor is kept on later runs. This was the default
before layout version 4; new installs now start with the five-tab default ("Format"), and the
script writes `layoutVersion` 3, so a file it leaves exactly as the old default moves to the new
default at the next launch or Reload. The command is for a config you edited before the Dashboard
pages existed, or to put the pages back in this order; after an app update DeckHost adds
new layouts itself ("Layouts after an update" above), so you do not need to run it again. On
iPhone portrait the Dock is the bottom row. The layout names its first 4 keys and hides a 5th, and
the iPhone draws all 5 evenly spaced in that row, like its own Dock (protocol.md 7.1 "Dock row").

Each data source has one place; only Now Playing and the session list are both in the Smart
Stack (which raises them when music plays or a session waits) and on their own page.

- The Dock: on the first run, the `app.open` keys in Deck's top row (one cell each) move to Home's
  bottom row, in the same columns. Later runs keep the Dock as it is, even when empty, so you can
  change its keys by hand on the Home page (row 2, one-cell keys that are not page keys; anything
  else there is dropped and listed in the output).
- If Deck's top row is then empty (its app keys went to the Dock), Deck's keys move up and left in
  reading order, like Home Screen icons, so no holes are left. Only a Deck of one-cell keys
  without its own `layouts`; a Deck with a key in row 0 is left as it is.
- Page keys on Deck (`"type": "page"`) are removed: page dots, swipe and the page overview (long
  press on the dots) reach every page.
- The sample `media` page is removed when it holds only media keys and back keys: the Now Playing
  card has previous, play/pause and next, and the Music page has the volume fader. A `media` page
  with any other key is kept.
- The command first writes a backup `config.json.backup-<date>` next to the file (0600). To undo,
  copy the backup back as `config.json` and reload.
- Temporary pages added by test steps (those whose `pageID` ends with `Test`, `muzikTam`) and the
  old `pano` page are deleted; so are the page keys and `autoPages` rules that go to these pages.
  Settings and other fields are kept.
- Running it again gives the same result (the `ana`, `claude`, `durum`, `muzik` pages are
  rewritten, except the Dock; other manual changes you made on these pages are lost).
- A full file generated from the sample layout: `docs/examples/phonebox-config.json` (the default
  before layout version 4; today's default is `docs/examples/default-config.json`).

## Actions (Stage 3)

### Open app / switch to app

```json
{ "type": "app.open", "bundleID": "com.apple.Safari" }
```

If the app is closed it opens it, if it is open it brings it to the front (shows it if hidden). To
find the `bundleID`, in Terminal: `osascript -e 'id of app "Safari"'`.

With the optional `display`, the app's window is moved to that display (Stage 6):

```json
{ "type": "app.open", "bundleID": "com.apple.Safari", "display": "LG" }
```

- `display`: a part of the display name (case-insensitive), or `builtin` for the Mac's own display.
  The names of connected displays are listed in deckOS Settings → Devices → Displays.
- If the display is not connected (e.g. the MacBook lid is closed) the app is only opened, and
  macOS puts it on the main display.
- Moving a window needs the Accessibility permission; without it the key says "Permission needed".
  Full-screen windows are not moved.

### Open URL

```json
{ "type": "url.open", "url": "https://www.youtube.com/watch?v=dQw4w9WgXcQ" }
```

- Opens a web address in the default browser, or an app link (`spotify:`, `mailto:`, …) in its app.
- Not allowed: `file:` addresses, spaces, addresses over 2048 bytes (security.md 5.19). In the page
  editor, "youtube.com/…" is saved as "https://youtube.com/…".

### Keyboard shortcut

```json
{ "type": "keyboard.shortcut", "shortcut": { "keyCode": 21, "modifiers": ["command", "shift"] } }
```

- `keyCode`: the macOS virtual key code (`kVK_*`, 0...127). Common ones: A 0, S 1, D 2, F 3,
  H 4, G 5, Z 6, X 7, C 8, V 9, B 11, Q 12, W 13, E 14, R 15, Y 16, T 17, 1 18, 2 19, 3 20,
  4 21, 6 22, 5 23, 9 25, 7 26, 8 28, 0 29, O 31, U 32, I 34, P 35, L 37, J 38, K 40, N 45,
  M 46, Return 36, Tab 48, Space 49, Delete 51, Escape 53, F1 122, F2 120, F3 99, F4 118,
  F5 96, F6 97, ← 123, → 124, ↓ 125, ↑ 126.
- `modifiers`: `command`, `option`, `control`, `shift`, `function`.
- `bundleID` (optional): the app to send the keys to, e.g. `com.googlecode.iterm2`. If the app is
  not running, DeckHost only opens it and sends no keys (a just-opened app shows its own window).
  If it runs, DeckHost brings it to the front, waits until it is the frontmost app (at most 3 s),
  then presses the keys. If the app does not come to the front in time, or is not installed, the
  keys are not sent and the key reports a failure. Without `bundleID` the keys go
  to whatever app is in front. In the page editor: "Send to" → "Frontmost App" or "Choose App…".

  ```json
  { "type": "keyboard.shortcut",
    "shortcut": { "keyCode": 45, "modifiers": ["command"], "bundleID": "com.googlecode.iterm2" } }
  ```

  This opens a new iTerm2 window (⌘N). If iTerm2 was not running, the press only opens iTerm2,
  which shows its own first window, so there is one window, not two.
- Needs the Accessibility permission (security.md 10). Without it the key says "Permission needed"
  on the iPad and cannot be pressed; "Allow…" on the "Accessibility Permission Needed" row of the panel opens the
  setting. Once permission is granted the key becomes active by itself.

### Apple Shortcuts (including home automation)

```json
{ "type": "shortcuts.run", "name": "Turn Off Lights" }
```

- It must match the name in the Shortcuts app exactly. The host runs `/usr/bin/shortcuts run <name>`
  without a shell, via argv (security.md 5). The name cannot start with `-`.
- For Home (HomeKit) scenes and devices, create a shortcut in Shortcuts and write its name here.
  The shortcut runs on the Mac; Home accessories are controlled from the Home account on the Mac.
- The output is not sent to the iPad; the `shortcuts` command is stopped after 30 s (work already
  handed off to Shortcuts may still finish). Pressing the same key again while it is running is
  ignored; at most 4 shortcuts run at the same time (K8). If it fails, the iPad shows
  "Action did not run on Mac".

### System actions

```json
{ "type": "system", "action": "lockScreen" }
```

| `action` | What it does | Permission | Confirmation on Mac (default) |
|---|---|---|---|
| `lockScreen` | Locks the screen (Control-Command-Q) | Accessibility | no |
| `sleep` | Sleep (`pmset sleepnow`) | none | no |
| `quitAllApps` | Normal quit of all apps except Finder | none | yes |
| `logOut` | Logs out | Automation | yes |
| `restart` | Restarts | Automation | yes |
| `shutDown` | Shuts down | Automation | yes |

Actions that cannot be undone (the last four) by default ask for confirmation on the Mac
(security.md K8, decision 2026-12-10): a "Run …?" window opens on the Mac, the default button is
"Cancel", and it is cancelled if not confirmed within 30 s. If the configuration is reloaded while
waiting for confirmation and the key's action changes, the old action does not run. macOS asks for
the Automation permission on first use; if it is denied, it can be turned on in System Settings →
Privacy & Security → Automation.

### Fixed reply to Claude and typed text

```json
{ "type": "claude.reply", "text": "Continue" }
{ "type": "claude.target" }
{ "type": "claude.compose" }
```

`claude.compose` (title e.g. "Write…") opens a sheet on the iPad or iPhone where you type or dictate
a message to the same target session; the fixed replies show there as buttons. The device asks for
Face ID or its passcode before each send. It needs everything below plus the device's switch under
**Can Type to Claude** in Settings → Claude (off for a new device); **Confirm Typed Text on This Mac**
under it makes the text wait for "Send" on the Mac. The page editor can add this key (Action → Write
to Claude). Details: security.md 5.16 "Typed text".

The sheet also shows the target session like Claude Code in the terminal: your prompts and Claude's
answer at the end of each turn (security.md 5.16 "Chat view"). After updating DeckHost, press
**Set Up…** in Settings → Claude once so the hook script that feeds it is rewritten.

`claude.reply` sends this text to the open Claude Code session on the Mac; Claude reads it like an
instruction from you (security.md 5.16). The key shows the folder name of the session the reply will
go to (`→ deckOS`); if there is no open session it says `No open session`. If more than one session
is open, the `claude.target` key moves the target to the next one; the default target is the most
recently opened session.

- Once: in Settings → **Claude**, **Set Up…** on the **Allow Replies to Claude** row copies to the clipboard
  the `claude mcp add` command that adds the channel and the `claude-deck` alias; run both in
  Terminal (add the alias to `~/.zshrc`).
- Start the sessions that should receive replies with `claude-deck` (`claude --dangerously-load-development-channels
  server:deckos`; a research preview, it asks for confirmation on launch). Sessions opened with plain
  `claude` or with `-p` do not receive replies. On Team/Enterprise plans an administrator must
  enable channels.
- In Settings → **Claude** turn on **Allow Replies to Claude** (`settings.claudeReplies`) and turn on the
  switch of the iPad under **Can Reply to Claude**. It works only from the local network (not over VPN).
- `text`: 1-500 Unicode characters, at most 6 lines; letters, digits, punctuation, symbols, spaces and
  line breaks. Text with invisible characters and color emoji (e.g. ❤️) is not loaded.
- If Claude is working, the message is read when the turn ends. A reply does not answer a permission
  prompt; for those there is the permission card (security.md 5.5). A press means "sent", not that
  Claude has read it.
- It comes in turned off in an imported configuration.
- `show` cannot be used on these two keys (the configuration is not loaded): the key shows the target
  session. With `"confirmOnMac": true` the reply is sent when you choose "Run" on the Mac (K8).

### New Claude session

```json
{ "type": "claude.newSession" }
{ "type": "claude.newSession", "folder": "~/Developer/deckOS", "terminal": "iterm" }
```

Opens a new Terminal window on the Mac in `folder` and starts `claude-deck` there (`claude
--dangerously-load-development-channels server:deckos`), so reply keys reach the new session
(security.md 5.18). The default Claude page has this key ("New Session").

- `folder`: optional; an absolute path, `~` or `~/...`. Without it, the home folder. In the page editor
  choose **New Claude Session** and **Choose…** to pick it. The key shows the folder name (`in deckOS`).
- `terminal`: optional; `terminal` (default) or `iterm`.
- It needs what replies need: **Allow Replies to Claude** on, the device under **Can Reply to Claude**,
  and the local network (not over VPN). Without the switch the key says "Off on the Mac".
- Claude Code asks you to confirm the development channel (and to trust a new folder) in the new
  window; answer it on the Mac. deckOS does not type into the terminal.
- `claude` must be on your `PATH` in a new Terminal window (it is after a normal install).
- One new session per 5 s at most. It comes in turned off in an imported configuration; `show` cannot
  be used on it.

## Mixr actions (Stage 4)

Per-app volume, muting and output device work through [Mixr](https://github.com/efegunay/mixr);
Mixr must be open (its local API, protocol.md 9). When Mixr is off, these controls say "Mixr off" on
the iPad, and "Not playing" if the app is not playing sound at that moment, and cannot be pressed.
DeckHost looks for Mixr again every 5 s.

```json
{ "controlID": "muzik-sessiz", "kind": "key", "col": 0, "row": 1, "title": "Music",
  "action": { "type": "mixr.app.mute", "appID": "com.apple.Music" } },
{ "controlID": "muzik-ses", "kind": "fader", "col": 4, "row": 0, "rowSpan": 3, "title": "Music",
  "action": { "type": "mixr.app.volume", "appID": "com.apple.Music" } },
{ "controlID": "ses", "kind": "rotary", "col": 3, "row": 0, "title": "Volume",
  "action": { "type": "mixr.output.volume", "step": 0.02 } }
```

| `type` | Fields | Control | What it does |
|---|---|---|---|
| `mixr.app.volume` | `appID`, `step`? | `key`, `fader`, `rotary` | The fader sets the volume; the rotary changes it by `step` per notch (0.02 if absent); the key changes it by `step` (e.g. `0.1` or `-0.1`), and does nothing if `step` is absent. |
| `mixr.app.mute` | `appID` | `key` | Mutes / unmutes the app. |
| `mixr.app.output` | `appID`, `outputUID`? | `key` | Sends the app's sound to this device; if `outputUID` is absent it follows the system output. |
| `mixr.output.volume` | `step`? | `key`, `fader`, `rotary` | System output volume, with the same rules. |
| `mixr.output.mute` | none | `key` | Mutes / unmutes the system output. |
| `mixr.input.mute` | none | `key` | Mutes / unmutes the microphone (system input). |
| `mixr.input.talk` | none | `key` | Push to talk: the microphone is on while the key is held and muted when released. If Mixr gets no 3 s refresh, it turns it off by itself after 60 s at most. Does not work with `confirmOnMac`. |

- `appID`: Mixr's app ID, that is the bundle ID (`osascript -e 'id of app "Music"'`).
- `outputUID`: the Core Audio UID of the output device. `step`: -1...1, cannot be zero.
- The fader and rotary show the current value in Mixr on the iPad; they update even when the volume
  is changed from the Mixr menu.

## Media keys (Stage 5)

```json
{ "controlID": "oynat", "kind": "key", "col": 2, "row": 1, "title": "Play/Pause",
  "action": { "type": "media.key", "key": "playPause" } }
```

| `key` | What it does |
|---|---|
| `playPause` | Play / pause |
| `next`, `previous` | Next / previous track |
| `volumeUp`, `volumeDown` | Raises / lowers the system volume by one step (the volume indicator appears on screen) |
| `mute` | Mutes / unmutes the system volume |

- Sends the same event as the media keys on a Mac keyboard: the app that currently holds "Now
  Playing" (Music, Spotify, a video in a browser…) responds.
- Needs the Accessibility permission (security.md 10); without it the key says "Permission needed".
- If you want a fader or rotary for volume, use `mixr.output.volume` (Mixr must be open).

## Remote Access (Stage 5)

When you are away from home, the iPad can connect to the Mac only over your own VPN (e.g. Tailscale;
both devices must be on the same tailnet). There is no port forwarding or port open to the internet
(security.md 9).

1. On the Mac, turn on **Allow Access over VPN** in Settings → **Devices**. The note below it shows the Mac's
   Tailscale address (e.g. `100.101.102.103`). The setting is written to `config.json` as
   `settings.allowVPN` (Settings rewrites the file in a tidy format; unknown fields are not kept).
2. On the iPad, type this address or the MagicDNS name (e.g. `mac.tailnet.ts.net`) into "Remote
   Access". A pairing QR created while the setting is on already carries the address.
3. The iPad first searches the local network (Bonjour); if it does not find it within 2 seconds, it
   connects to this address (TCP 48590).

- Pairing, certificate pinning and the device key are the same remotely.
- On connections that come over VPN, shell and AppleScript scripts do not run; to enable them use
  `settings.allowScriptsOverVPN` (there are no scripts yet anyway). Other actions run.
- When the setting is turned off, VPN connections close immediately. If port 48590 is taken by
  another app Settings says so; the local network still works, remote access does not.

## Home and Studio Tools (Stage C)

**Status: design.** The actions in this section arrive in separate PRs; each subsection works once its
code is merged. Until then, writing these types makes the configuration invalid (Settings → General shows the
error). Things that are on/off (an OBS scene, recording, a light) are drawn highlighted on the iPad.

### Pushed Values (`push` tile)

**Status: working.**

A script on the Mac, Shortcuts or cron sends a value to the tile (security.md 5.11):

```json
{ "controlID": "derleme", "kind": "key", "col": 0, "row": 1, "title": "Build",
  "show": "push", "push": "derleme" }
```

```sh
curl -s -X POST http://127.0.0.1:4318/v1/push/derleme \
  -H @"$HOME/Library/Application Support/deckOS/push-auth" \
  -H 'Content-Type: application/json' \
  -d '{"text":"Passed","detail":"main · 2 min","value":1,"tint":"green","ttl":3600}'
```

- `push`: the name, lowercase letters, digits and `-`, at most 32 characters. A value pushed to a
  name that is not in the configuration is rejected (404).
- The body fields are all optional: `text` (large line), `detail` (small line), each at most 48
  characters; `value` a 0-1 gauge; `tint` `green`, `blue`, `orange`, `pink`, `purple`;
  `ttl` in seconds (at most 1 day), when it runs out the tile says "No data"; if there is no `ttl`
  the value stays until the next push or until DeckHost restarts. A `{}` value clears it.
- The `push-auth` file holds the token as a header line (`-H @file`, the token does not appear on
  the command line). **Copy Push Example** in Settings → Integrations puts this example on the clipboard, **Renew
  Token** writes a new one. It works only from this Mac (`127.0.0.1`).

### OBS Studio

**Status: working.**

In OBS, under Tools → WebSocket Server Settings, turn the server on and set a password; in
Settings → **Integrations** enter the same password with **Enter OBS Password…** (it is kept in the Keychain). OBS
must be running on this Mac.

```json
{ "controlID": "sahne-kamera", "kind": "key", "col": 0, "row": 0, "title": "Camera",
  "action": { "type": "obs.scene", "scene": "Camera" } },
{ "controlID": "kayit", "kind": "key", "col": 1, "row": 0, "title": "Record",
  "action": { "type": "obs.record" } },
{ "controlID": "mikrofon", "kind": "key", "col": 2, "row": 0, "title": "Microphone",
  "action": { "type": "obs.input.mute", "input": "Mic/Aux" } }
```

| `type` | Fields | What it does | Highlighted |
|---|---|---|---|
| `obs.scene` | `scene` | Changes the program scene | While the scene is active |
| `obs.record` | - | Starts / stops recording | While recording |
| `obs.recordPause` | - | Pauses / resumes recording | While paused |
| `obs.stream` | - | Starts / stops streaming | While streaming |
| `obs.virtualCam` | - | Turns the virtual camera on / off | While on |
| `obs.input.mute` | `input` | Mutes / unmutes an audio input | While muted |

- `settings.obsPort`: the OBS WebSocket port, default 4455. Scene and input names are 1-256 bytes.
- If authentication is off in OBS it still connects, and DeckHost warns.
- When OBS is off the keys say "OBS off", and "Password" if the password is wrong.
- To avoid stopping the stream by accident, you can add `"confirmOnMac": true` to the key.

### MIDI

**Status: working.**

deckOS opens a MIDI source named "deckOS" on the Mac; choose it as an input in your DAW (Logic,
Ableton…).

```json
{ "controlID": "kayit-arm", "kind": "key", "col": 0, "row": 2, "title": "Arm",
  "action": { "type": "midi.note", "channel": 1, "note": 60 } },
{ "controlID": "filtre", "kind": "fader", "col": 4, "row": 0, "rowSpan": 3, "title": "Filter",
  "action": { "type": "midi.cc", "channel": 1, "controller": 74 } }
```

| `type` | Fields | Control | What it does |
|---|---|---|---|
| `midi.note` | `channel` 1-16, `note` 0-127, `velocity`? 1-127 (100) | `key` | The note turns on when pressed and off when released |
| `midi.cc` | `channel`, `controller` 0-127, `value`? 0-127, `toggle`? | `key`, `fader`, `rotary` | The fader sends 0-127; the rotary changes it by `step` per notch (1/127 if absent); the key sends `value`, and with `toggle: true` it alternates between 127 and 0 (highlighted = 127) |
| `midi.program` | `channel`, `program` 0-127 | `key` | Changes the program |

- A `midi.cc` key can also be given `step` (-1...1, multiplied by 127): each press changes the value
  by that much. If there is no `value`, `toggle` or `step`, the key sends nothing.
- A `midi.note` key cannot take `"confirmOnMac": true` (if the key were released while waiting for
  "Run" on the Mac, the note would never turn off); the configuration becomes invalid.
- If the connection drops, the key is cancelled or the configuration changes, a held note is turned off.

#### FL Studio Mixer

Master and mixer tracks 1-32, eight at a time, as channel strips with FL Studio's own names, colours,
levels, volumes, mute, solo and record arm, and a transport bar at the bottom. A tap on a
name selects the track in FL Studio and the other way round; an iPad in landscape shows the selected track's
large dB meter at the left, elsewhere each strip has its own dB number (the peak of the last 2 seconds).

A tap on the selected track's name, or **Details** under the large meter, opens its volume, pan, stereo width, effects
(on/off and mix level) and sends. The iPad shows them in a window, the iPhone in a sheet. The mix level is the one of the
effect slot; the effect's own knobs stay in FL Studio. A double tap on a slider goes back to its default.

In **Edit Pages…**, the grid button → **FL Studio Mixer…** → **Add Page
and Install Script** adds one page and installs the script `device_deckOS.py` in
`~/Documents/Image-Line/FL Studio/Settings/Hardware/deckOS/`. Settings → Integrations → **Install
Script** writes the script again (needed after a deckOS update that changes it).

```json
{ "pageID": "fl-mixer", "title": "FL Mixer", "dynamic": "flStudio" }
```

The page has no tab of its own: the iPad shows it in the last tab, with FL Studio's icon, while FL Studio is in front on the
Mac (protocol.md 7.3). "Stay on This Page" keeps it there; an `app.front` rule with
`com.image-line.flstudio` opens it by itself.

Then, once, in FL Studio: Options → MIDI Settings (F10):

1. In **Input**, select "deckOS", turn on **Enable** and set **Controller type** to "deckOS".
2. In **Output**, select "deckOS" and give it the same **Port** number as the input. Without this
   the faders work, but the page shows "No signal from FL Studio": no names, levels or changes made in FL Studio.

| Control | Message | FL Studio |
|---|---|---|
| Fader, track 0 (Master) to 32 | channel 16, CC 20-52 | Volume, 0 to 125%; 100% (0 dB) has a notch, a double tap goes back to it |
| Mute, track 0 to 32 | channel 15, CC 20-52, 127 / 0 | Mutes / unmutes the track |
| Solo, track 1 to 32 | channel 14, CC 21-52, 127 / 0 | Solos / unsolos the track |
| Arm, track 0 to 32 | channel 13, CC 20-52, 127 / 0 | Arms / disarms the track for audio recording |
| Select | channel 13, CC 110, track 0-32 | Selects the mixer track |
| Details | channel 12: CC 119 the track, then CC 20 pan, 21 stereo width (64 is the middle), 30-54 effect mix, 60-84 effect on / off (127 / 0); a send: CC 118 its target track, then CC 117 | Pan, stereo width, effects and sends of the track |
| Transport | channel 13, CC 102-108, 127 | Play/pause, stop, record, pattern/song, metronome, count-in, loop recording |
| Pads | channel 10: CC 118 the channel, then note on / off | Plays a channel rack channel at C5 (60), or an FPC pad at its note; recorded like a keyboard |

**Pads** (the third area next to Mixer and Plugin): sixteen pads, pad 1 at the bottom left. Each plays one channel of the
channel rack with its name and colour (banks A-D for up to 64 channels); while the selected channel is an FPC, the pads are
the FPC's. A pad sounds from touch down until the finger lifts, several at once. Where the finger lands sets the velocity
(top loud, bottom soft), or **Fixed 100**. Channels 10-16 are the FL Studio page's: give your own MIDI keys channels 1-9.

Arm chooses the tracks whose audio is recorded. Two things can only be set in FL Studio, its scripts have no
command for them: the audio input (the track's input menu in the mixer) and what the record button records
(right-click it: audio, notes, automation).

#### Ableton Live Mixer

The Main track and up to 64 tracks (those Live's mixer shows; a folded group hides its tracks), eight at a time, as the
same channel strips with Live's own names, colours, levels and dB values: the yellow numbered key is the track activator
(dark when the track is muted), then solo and record arm (not on group tracks). A tap on a name selects the track in Live
and the other way round. The transport bar has play/stop, stop, arrangement record, session record, loop, metronome, the
tempo with -1 / +1 and Tap, and the position (bars.beats.sixteenths). A double tap on a fader goes back to 0 dB.

In **Edit Pages…**, the grid button → **Ableton Live Mixer…** → **Add Page and Install Script** adds one page and installs
the Remote Script `__init__.py` in `~/Music/Ableton/User Library/Remote Scripts/deckOS/`. Settings → Integrations →
**Install Script** writes it again.

```json
{ "pageID": "ableton", "title": "Ableton Live", "dynamic": "ableton" }
```

Like the FL Studio page it is shown in the App tab, with Live's icon, while Live is in front (`com.ableton.live`).

Then, once, in Live (11 or later): restart it, open Settings → Link, Tempo & MIDI and choose "deckOS" as a **Control
Surface**, with "deckOS" as its **Input** and **Output**. Without the output the faders work, but the page shows "No
signal from Ableton Live".

| Control | Message | Ableton Live |
|---|---|---|
| Fader, track 0 (Main) to 64 | channel 8, CC 20-84 | Volume, -inf to +6 dB; 0 dB (0.85) has a notch |
| Activator, track 1 to 64 | channel 7, CC 21-84, 127 / 0 | Mutes / unmutes the track |
| Solo, track 1 to 64 | channel 6, CC 21-84, 127 / 0 | Solos / unsolos the track |
| Arm, track 1 to 64 | channel 5, CC 21-84, 127 / 0 | Arms / disarms the track |
| Select | channel 5, CC 111, track 0-64 | Selects the track |
| Transport | channel 5, CC 102-110, 127 | Play/stop, stop, arrangement record, session record, loop, metronome, tap tempo, tempo -1, tempo +1 |
| Clip | channel 5, CC 112 the track (1-64), then CC 113 the scene (0-63) | Launches the clip; an empty slot stops the track, or records when it is armed |
| Scene | channel 5, CC 114, scene 0-63 | Launches the scene |
| Stop | channel 5, CC 115 the track (1-64); CC 116 all | Stops the track's clips; all clips |
| Window | channel 5, CC 117 the group (0-7), CC 118 the first scene | Which eight tracks by five scenes Live reports |
| Details | channel 6: CC 119 the track (0-64), then CC 85 pan (64 is the middle), 86-97 send A-L level, 100-115 device 1-16 on / off (127 / 0) | Pan, sends and devices of the track |

On the remote, **Clips** next to the track ranges shows Live's session view: the eight tracks by five scenes, a scene
column with arrows for other scenes, and a row of stop keys.

The selected strip's name (or **Details** under the large meter) opens its details: volume, pan, sends to Live's
return tracks and its devices, each turned on or off with a tap. Other device settings and the return tracks' own
strips are not on the page.

#### Logic Pro Mixer

Stereo Out and eight channel strips at a time, in Logic's own order: pan knob, volume and peak in dB, fader with meter,
M and S, R, and the name at the bottom (layout B). A tap on a name selects the strip in Logic and the other way round;
the keys above the strips (1-8, 9-16...) change Logic's bank. The transport bar has go to start, rewind, forward, play,
stop, record, cycle, metronome and the position. A double tap on a fader goes back to 0 dB, on a pan knob to the middle.

deckOS is a Mackie Control to Logic, so the page shows what Mackie Control carries: names of up to 7 characters, no
track colours, a coarse meter per strip and none for Stereo Out, no tempo. dB values are worked out from the fader
position. Logic does not say which bank it shows: deckOS counts its own bank presses from the first bank, so after
banking on another control surface the strips may be another bank's until the page's bank keys are used.

In **Edit Pages…**, the grid button → **Logic Pro Mixer…** → **Add Page**. Nothing is installed.

```json
{ "pageID": "logic", "title": "Logic Pro", "dynamic": "logic" }
```

It is shown in the App tab, with Logic's icon, while Logic is in front (`com.apple.logic10`, or
`com.apple.mobilelogic` for the newer Logic Pro app).

Then, once, in Logic: **Logic Pro → Control Surfaces → Setup…**, **New → Install…**, choose **Mackie Designs / Mackie
Control** and set its **Output Port** and **Input Port** to "deckOS Logic" (Logic may also find it by itself). Until
Logic talks to it, the page shows "No signal from Logic Pro".

| Control | Message (Mackie Control, channel 1) | Logic Pro |
|---|---|---|
| Fader, strip 1-8, Stereo Out | pitch bend channel 1-8, 9; touch note 104-112 | Volume of the strip; 0 dB (0.75) has a notch |
| Pan | CC 16-23, relative | Pan of the strip (Assign Pan is pressed when Logic connects) |
| M / S / R | notes 16-23 / 8-15 / 0-7 | Mute / solo / record arm |
| Name | notes 24-31 | Selects the strip |
| Bank keys | notes 46 / 47 (Bank Left / Right), as often as needed | Which eight strips are shown |
| Transport | notes 91 rewind, 92 forward, 93 stop (go to start when stopped), 94 play, 95 record, 86 cycle, 89 click | |

#### Final Cut Pro

In **Edit Pages…**, use the grid button next to **+** and select **Final Cut Pro**. Open Final Cut on
the Mac and the App tab shows its icon. Give DeckHost Accessibility permission on the Mac. Use Final
Cut's default command set, open a project, and choose the event containing the imported clips.

1. Tap **Browser** to focus the Mac browser. Use the transport arrows to select a neighboring clip.
   To start at the first clip, use **Go to Start** and **Whole Clip** with skimming off.
2. Move the playhead with the jog strip or the **−1f** and **+1f** buttons, set **In** and **Out**, and
   tap **Append to Timeline**. Use **Preview Range** to play the source range first.
3. Tap **Timeline** to focus the timeline. Use the transport arrows to jump to an edit. Select its
   left, right, or both edges before nudging it one frame. The selected edge and available media
   determine the result. Use **Play/Pause**, **Stop**, and **Undo** to check and revise the edit.

Tap **Browser** or **Timeline** again to restore focus after interacting with the Mac. The **More
Commands** menu provides secondary controls such as skimming, zoom, and Timeline markers and snapping.
Drag the jog strip horizontally for ten-frame steps. Pull it upward to enter single-frame mode.
Check the actual focus, selection, playhead position, and playback state on the Mac.

### OSC

**Status: working.**

```json
{ "controlID": "isik", "kind": "key", "col": 1, "row": 2, "title": "Scene 1",
  "action": { "type": "osc.send", "host": "127.0.0.1", "port": 8000,
              "address": "/cue/1/go", "args": [] } },
{ "controlID": "osc-fader", "kind": "fader", "col": 3, "row": 0, "rowSpan": 3, "title": "Master",
  "action": { "type": "osc.send", "host": "192.168.1.20", "port": 7000,
              "address": "/master/level", "min": 0, "max": 1 } }
```

- `host`: an IP address only (not a name); this Mac (`127.0.0.1`, `::1`) or an address on the home
  network (`192.168.x.x`, `10.x.x.x`, `172.16-31.x.x`, `169.254.x.x`, IPv6 ULA `fd…`). Internet and
  VPN (Tailscale) addresses make the configuration invalid (security.md 5.13). `port` 1024-65535.
- `address`: starts with `/`, printable ASCII only, contains no space or `#*,?[]{}`, at most 128
  characters.
- `args`: at most 8 fixed values sent when the key is pressed, e.g. `[1, 0.5, "go", true]` (integer,
  decimal, text, bool; text at most 128 bytes, no control characters). In addition to these, a fader
  and rotary send a single decimal number in the `min`-`max` range (default 0-1); the rotary changes
  it by `step` per notch (0.02 if absent).
- `toggle: true` (key only): on each press it appends `true` / `false` at the end and alternates
  (highlighted = `true`).

### HomeKit (Home)

Home accessories work through the DeckHome helper (security.md 5.14); `scripts/install-home.sh`
(coming with the HomeKit PR) installs it, and it asks for Home permission on first launch. Accessory
and scene names are written the same as in the Home app.

```json
{ "controlID": "salon", "kind": "key", "col": 0, "row": 0, "title": "Living Room",
  "action": { "type": "home.toggle", "accessory": "Ceiling Light", "room": "Living Room" } },
{ "controlID": "salon-parlaklik", "kind": "fader", "col": 4, "row": 0, "rowSpan": 3, "title": "Brightness",
  "action": { "type": "home.brightness", "accessory": "Ceiling Light", "room": "Living Room" } },
{ "controlID": "aksam", "kind": "key", "col": 1, "row": 0, "title": "Evening",
  "action": { "type": "home.scene", "scene": "Evening" } }
```

| `type` | Fields | Control | What it does |
|---|---|---|---|
| `home.toggle` | `accessory`, `room`?, `service`? | `key` | Turns a light, outlet, switch or fan on / off (highlighted = on) |
| `home.brightness` | `accessory`, `room`?, `service`?, `step`? | `key`, `fader`, `rotary` | Light brightness; the key changes it by `step` (e.g. `0.1`), and does nothing if `step` is absent |
| `home.scene` | `scene` | `key` | Runs a Home scene |

- Locks, garage doors, curtain/door motors, alarms and cameras do not exist in deckOS; scenes that
  touch them do not run either (for safety, security.md 5.14).
- If two accessories have the same name, add `room`; if there are still several, the key says "Not found".
- If an accessory has more than one service (a ceiling fan with a light, a power strip with several
  outlets), write the service name with `service` (the name shown in Home, e.g. `"Light"`); if you
  do not, the first suitable service is used.
- Only the primary home in the Home app is visible. Names are 1-64 characters.
- If DeckHome is off the keys say "Home off". If you only want to run scenes, Shortcuts
  (`shortcuts.run`) also works, but it does not show state.

### Meetings (Zoom, Teams, Meet, Discord)

Page editor → ready-made pages → "Meeting Keys" adds the page (`"dynamic": "meeting"`, one at most). It has
no tab of its own: while a call runs, the App tab shows it, even when another app is in front. When a call runs in Zoom
(`us.zoom.xos`), Microsoft Teams (`com.microsoft.teams2`, classic `com.microsoft.teams`), or in
Chrome, Safari, Edge, Brave, Arc or Firefox for Google Meet, the Zoom web client ("… Zoom Meeting"
tab) or Teams on the web ("… | Microsoft Teams" tab, shown tab only), the App tab shows five equal keys: Mic (tap
toggles), Camera, Raise Hand, Stop Sharing (only live while sharing; there is no start key)
and Leave (hold). Each key shows the app's live state, or grey when it cannot be read.

A Discord voice channel (`com.hnc.Discord`, PTB, Canary, or discord.com in one of those browsers) counts as a
call too: the tab is named "Discord", the third key is **Deafen** (Discord has no raised hand) and Leave is
**Disconnect**. Disconnect presses Discord's own button; Discord's camera and stream toggles have no
label to read, so Camera shows "Unknown" (off) and Stop Streaming stays off there; Mic (⌘⇧M) and Deafen
(⌘⇧D) fall back to Discord's shortcuts. No channel, server or member name is shown. Labels are read in
English and Turkish.

| Key | Zoom | Teams | Meet | Discord |
|---|---|---|---|---|
| Mic | ⌘⇧A | ⌘⇧M | ⌘D | ⌘⇧M |
| Camera | ⌘⇧V | ⌘⇧O | ⌘E | app's button |
| Raise Hand (Discord: Deafen) | ⌥Y | ⌘⇧K | ⌃⌘H | ⌘⇧D |
| Stop Sharing | app's Stop Share item | app's button | app's button | app's Stop Streaming button |
| Leave (Discord: Disconnect) | app's button | ⌘⇧H | app's button | app's button |

DeckHost presses the app's own button (or Zoom's menu item) through Accessibility, so the meeting app
does not come to the front; only when it finds none does it send the shortcut above, bringing the app
(or its browser) to the front first. Zoom and Teams in a browser get no shortcuts, only button
presses. Needs the Accessibility permission (security.md 5.20). State is read
from English labels only; with the app in another language the keys work but show "Unknown".

## Not Working at This Stage

The configuration model already recognizes the following but the host does not run them yet; the
control appears disabled:
`system.volume`, `system.mute`, shell and AppleScript scripts (`script.*`, K4).
