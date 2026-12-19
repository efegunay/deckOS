# deckOS protocol (v1 draft)

Status: Phase 0 design document. There is no code yet; in Phase 1 DeckCore is written from this document.
The security rules and their rationale are in [security.md](security.md); this document defines
the format and flow of messages. If the two conflict, security.md wins and this document is corrected.

## 1. Scope and roles

| Role | App | Task |
|---|---|---|
| Host | DeckHost (macOS 14.2+, menu bar) | Sole owner of the configuration, pages, actions and state. Runs the actions. |
| Remote | DeckRemote (iPadOS 17+) | "Dumb display": draws the grid from the host and sends touches as input events. |
| Mixr | Mixr (separate repo, efegunay/mixr) | Sole owner of audio. DeckHost sends it commands over a local API (section 9). |

Basic rules:

- The remote never sends a command, script, file path, URL or action definition. It only says
  "this control received this input". The single exception is the allow/deny answer to a Claude Code
  permission prompt that the host opened (`prompt.answer`, section 7.7). (`claude.select`, 7.8, only
  picks a host-given session id as the reply target, as a `claude.target` key does.) What an action is lives only in the
  configuration on the host
  ([security.md, K1](security.md#k1-the-remote-only-sends-input)).
- The host holds the truth about state. On every connection the remote receives a full snapshot, then
  only changes arrive.
- v1 targets only the iPad; the protocol does not prevent several remotes from connecting at the same time
  (section 8).

## 2. Transport

- Discovery: Bonjour, service type `_deckos._tcp`. TXT records: `hid` (host ID, section 4),
  `pv` (supported protocol major versions, e.g. `1`). No user name or other personal data
  is put in the TXT.
- Connection: TLS 1.3 over TCP, WebSocket on top of it (`wss`). Both sides use
  Apple Network.framework (`NWProtocolTLS` + `NWProtocolWebSocket`).
- Server identity: the host's self-signed certificate; verification is done not by chain or
  hostname but by the SPKI fingerprint obtained during pairing (certificate pinning).
  Details: [security.md, section 4](security.md#4-pairing-and-authentication).
- Address: resolved by Bonjour on the local network. For paths where Bonjour does not work (VPN), the remote
  stores the address it learned during pairing or that the user entered (section 10).
- Port: the host listens on fixed TCP 48590 (Bonjour advertises this port too), so that a
  known port can be reached over VPN. If the port is taken, the host listens on a random port; then only
  Bonjour (local network) works and the Mac menu says so; the host retries the fixed port every
  60 s.
- Frames: WebSocket text frame, UTF-8 JSON, one message per frame.

### Size and rate limits

| Limit | Value | If exceeded |
|---|---|---|
| Frame size before authentication | 8 KiB | connection is closed |
| Frame size after authentication | 1 MiB | connection is closed |
| `input` message size | 4 KiB | message is dropped, `error` is returned |
| `key` `down` rate (per connection) | 60/s | excess `down` is dropped, `rate_limited`; the host ignores the `up`/`cancel` of a key whose `down` was dropped |
| fader `begin`/`change` and rotary `delta` rate (per control) | 30/s | excess is dropped |
| `up`, `cancel`, fader `end` | unlimited | not dropped by the rate limit (so there is no stuck key or lost final value); for the `layoutRevision` check see section 6 |
| `resync` | 1/s per connection | excess is ignored |
| `prompt.answer` | 4 KiB, 10/s per connection | excess is dropped (7.7) |
| `page.request` | 4 KiB, 10/s per connection | excess is dropped (7.3) |
| `claude.compose` | 4 KiB, 1/s per connection; one message per Claude session per 3 s | excess frames are dropped; a refused one gets `claude.composeResult` (7.8) |
| Authentication time | 10 s after connecting | connection is closed |
| Pairing connection time | at most 90 s after `pair.request` arrives (including approval on the Mac) | connection is closed |
| `icon.request` | 16 hashes per message, one open request at a time, 32 MiB/min per connection | excess gets `rate_limited` |
| Simultaneous authenticated connections | 4 | a new one is rejected with `busy` |

Performance target (local network): under 100 ms between a key press and the start of the action.
While a fader is being dragged, the remote sends at most 30 `input` per second (section 6.2).

## 3. Message envelope

Every message is a single JSON object:

```json
{ "type": "input", "id": 42, "body": { } }
```

| Field | Required | Meaning |
|---|---|---|
| `type` | yes | Message type, in the form `area.action` (e.g. `state.patch`). |
| `id` | no | The sender's increasing integer within the connection. Required on messages that expect a reply. |
| `re` | no | The `id` of the message being replied to. |
| `body` | yes | Type-specific content; may be empty (`{}`). |

Rules:

- Unknown fields are ignored (forward compatibility).
- If an unknown `type` arrives after authentication, the receiver returns `error` (`unknown_type`)
  and keeps the connection. If it arrives before authentication, it closes the connection.
- Numbers are JSON numbers; `NaN`/infinity cannot be sent. The receiver rejects out-of-range values
  (section 6).

### Error message

```json
{ "type": "error", "re": 42, "body": { "code": "unknown_control", "message": "..." } }
```

`message` is for debugging only; the text shown to the user is generated on the remote from `code`.
Codes: `version_unsupported`, `auth_failed`, `pairing_closed`, `pairing_rejected`,
`busy`, `unknown_type`, `bad_message`, `unknown_control`, `unknown_icon`, `stale_layout`, `rate_limited`,
`action_failed`, `internal`.

## 4. Identifiers

| Name | Format | Source |
|---|---|---|
| `hostID` | 128 bits random, lowercase base32 | The host generates it on first launch; constant until the identity is reset. |
| `fingerprint` | SHA-256 of the host certificate's SPKI, base64url | Host certificate. |
| `deviceID` | SHA-256 of the remote device's public key, base64url | The host computes it during pairing. |
| `controlID` | UUID text | For every control in the host configuration. |
| `pageID` | UUID text | For every page in the host configuration. |
| `iconHash` | SHA-256 of the icon bytes, hex | When the host generates the icon. |

## 5. Connection flow and versioning

```
remote                                     host
  | --- TLS (pinned fingerprint) -----------> |
  | --- hello ------------------------------> |
  | <-- hello ------------------------------- |   common major version selected
  | <-- auth.challenge ---------------------- |   (unpaired device: pair.* flow, security.md)
  | --- auth.response ----------------------> |
  | <-- auth.ok ----------------------------- |
  | <-- snapshot ---------------------------- |
  | --- input / icon.request / resync ------> |
  | <-- state.patch / page.show / icon.data - |
  | <-- prompt.show / prompt.clear ---------- |   only claudePrompt.v1 (7.7)
  | --- prompt.answer ----------------------> |
  | --- page.request -----------------------> |   only pageRequest.v1 (7.3)
  | <-> ping / pong                           |
```

### 5.1 `hello`

The remote sends first, the host replies.

```json
{ "type": "hello", "id": 1, "body": {
  "protocol": { "min": 1, "max": 1 },
  "app": { "name": "DeckRemote", "version": "0.1.0", "build": "12" },
  "role": "remote",
  "device": { "kind": "ipad", "name": "Efe's iPad",
              "screen": { "width": 1180, "height": 820, "scale": 2 } },
  "capabilities": ["fader", "rotary", "icons.v1"]
} }
```

The host reply has the same format and gives the selected major version in `body.selected`:

```json
{ "type": "hello", "re": 1, "body": { "selected": 1, "hostID": "…", "app": { … },
  "role": "host", "capabilities": ["icons.v1", "claudePrompt.v1", "pageRequest.v1", "pagePin.v1"] } }
```

Version rules:

- The protocol version is a single integer (the major version). The host picks the largest value in the
  intersection of the two ranges. If there is no intersection, it sends `error` (`version_unsupported`,
  `body.host: {min,max}`) and closes; the remote shows the message "Update the Mac app / Update the iPad app"
  depending on which one is old.
- Within the same major version only additions are made: a new optional field, a new optional
  message type. A new message type is sent only if the other side has announced the related
  capability (`capabilities`).
- Removing a field, changing its meaning or adding a new required field raises the major version. The host keeps
  supporting at least one previous major version for one release cycle.
- Every version change gets a "Changelog" row in this document (section 13).

### 5.2 Authentication

The fields and signature rules of `auth.challenge`, `auth.response`, `auth.ok` and the pairing messages
(`pair.*`) are defined in [security.md, section 4](security.md#4-pairing-and-authentication). Before `auth.ok` arrives, the host accepts only
`hello`, `pair.request`, `auth.response`, `ping` and
`pong` messages. The full list of messages the remote may send after authentication
is in [security.md, K1](security.md#k1-the-remote-only-sends-input).

### 5.3 Liveness

The host sends `ping` after 15 s of silence; if no frame arrives within 45 s it considers the connection dead
and closes it. The other side answers `ping` with `pong` (with `re`).

The remote checks more often, because the user sees a drop on its screen: it sends
`ping` after 3 s of silence, and if no frame arrives within 10 s it considers the connection dead, closes it and
reconnects (8). `ping`/`pong` are also allowed before authentication (5.2), so while the Mac is waiting for
pairing approval the connection stays open. Old hosts also answer `ping` with `pong`, so
no new message or capability is needed. `ping`/`pong` do not count as input (7.3).

**Probe on press.** When a key goes down on the remote and the last frame is older than 1 s, the remote sends a `ping`
immediately; if no frame arrives within 4 s the connection is considered dead. The press is still sent once,
is not queued and is not repeated after reconnecting (security.md K7); the probe only makes a drop
visible while the user is waiting.

## 6. Input (remote → host)

A single message type: `input`. The remote does not know what a control does; it only reports the raw input.

```json
{ "type": "input", "id": 57, "body": {
  "layoutRevision": 7, "controlID": "6F1C…", "kind": "key", "event": "down", "t": 12345.678
} }
```

| Field | Meaning |
|---|---|
| `layoutRevision` | The revision of the layout the remote drew (section 7.1). If it differs from the host's current `layoutRevision`, `down`, `begin`, `change` and `delta` are not run, `error` (`stale_layout`) is returned and the host sends a new `snapshot`. State changes (`state.patch`) and page switching do not change this value, so state updates arriving while a fader is dragged do not make the input stale. Ending events (`up`, `cancel`, `end`) are not subject to this check: the host handles them according to its own "pressed / being dragged" record (section 6.4). |
| `controlID` | The control ID given by the host. If unknown, `unknown_control`. |
| `kind` | `key`, `fader`, `rotary`. Must match the control's type in the layout, otherwise `bad_message`. |
| `t` | Seconds from the remote's monotonic clock (only for long press and ordering; the host trusts its own clock and uses this value only to measure the difference between events of the same control). |

### 6.1 Key (`key`)

- `event`: `down` | `up` | `cancel`.
- Meanings such as short press, long press and press-and-hold are derived by the host from the interval between `down` and `up`.
- If the connection drops while a key is pressed, the host assumes `cancel` for that key (press-and-hold actions,
  e.g. push-to-talk, do not stay stuck).
- Optional `velocity`: how hard an FL Studio pad was struck (7.5 "Pads"), a number 0...1, only on a `down` of a
  `deckos.flStudio.pad.N` control. On any other event it fails decoding (`bad_message`); out of range or not finite is
  `bad_message`; on a `down` of any other control the host answers `bad_message` and runs nothing. The host turns it
  into MIDI velocity 1-127 (none: 100). The remote never sends a note, channel or target (K1).
- Optional `part`: only for a button inside a tile that carries `media` (7.6),
  `previous` | `playPause` | `next`. Any other value, or `part` on a non-`key` input, is
  `bad_message`. Only `down` runs anything; `up`/`cancel` with `part` are ignored (the button does not enter the
  pressed-controls record, section 6.4). A `down` with `part` on a control that is not a `media` tile
  gets `action_failed`. The remote still sends only the control ID and this fixed name; the host chooses which
  app it goes to (K1). An old host ignores the field and counts it as a normal key press.
- **Tap** (`ControlLayout.tap`, 7.1): for a key whose host action is one-shot (the action runs once on
  `down`, nothing happens on `up`; e.g. open app, shortcut, page and dynamic page keys), the host puts
  `"tap": true` in the layout. On such a key the remote holds back `down` until the touch is classified:
  if the finger lifts within 0.3 s without moving, it sends `down` and immediately after `up`; if it
  rests without moving for 0.3 s, `down` is sent at that moment (and `up` on lift); if it first slides more than 10 pt it sends nothing; this
  slide may be a page swipe (7.3). The `t` of a `down` sent late is the moment the touch began.
  An aborted press never reaches the Mac, so no `cancel` is needed; if a key whose `down` has been sent
  leaves the screen, `cancel` is still sent (6.4, K7). The messages and the host's rules do not change (K1): this is only
  about when the remote sends. For press-and-hold actions (which stop on release) there is no field, and the remote
  sends `down` immediately; an old remote that does not know the field does the same. Tiles in a Smart Stack
  already work like this (7.6 "Stack").

### 6.2 Fader

- `value`: absolute value between 0.0 and 1.0. If out of range or not a number, `bad_message`.
- `phase`: `begin` | `change` | `end`. The remote sends `change` messages at most 30/s and
  merges the ones in between; when the finger lifts it always sends the final value with `end`. The host
  ignores `change` and `end` messages of a fader whose `begin` was not recorded (e.g. dropped by the rate limit).
- The host rejects a non-numeric value with `bad_message` and clamps a valid value to
  0...1 before applying it to the action. Mixr also clamps again on its side with `AppVolume.clampedVolume` (Mixr
  turns an infinite/NaN value into 1; the host never sends such a value to Mixr).

### 6.3 Rotary (`rotary`)

- `delta`: signed integer step, -100...100 per message. The remote merges up to 30/s.
- Pressing a rotary control is defined in the layout as a separate `key` control.

### 6.4 Held controls and layout changes

The host keeps a record of pressed keys and dragged faders for each connection. If an ending event
(`up`, `cancel`, `end`) belongs to a control in this record, it is handled regardless of `layoutRevision`.
If a layout change deletes a control or changes its action, the host applies `cancel` to a press
pending in the record for that control, and `end` with the last known value to a drag, and clears the record;
an ending event arriving afterwards is ignored.

### 6.5 Delivery rule

The remote does not queue input while there is no connection. When it reconnects, old presses are never
sent again (a late "lock" or "run script" is dangerous). While there is no connection, the
controls appear disabled.

## 7. State and layout (host → remote)

### 7.1 `snapshot`

Sent right after every `auth.ok` and when needed (`stale_layout`, `resync`, configuration
change). It replaces the remote's entire view.

```json
{ "type": "snapshot", "body": {
  "epoch": "k3j9…",
  "revision": 1,
  "layoutRevision": 7,
  "layout": {
    "grid": { "columns": 5, "rows": 3 },
    "pages": [ { "pageID": "…", "title": "Home",
      "controls": [ { "controlID": "…", "kind": "key", "col": 0, "row": 0,
                      "colSpan": 1, "rowSpan": 1 } ] } ],
    "currentPageID": "…"
  },
  "states": { "6F1C…": { "title": "Spotify", "iconHash": "ab12…", "value": 0.4,
                          "badge": null, "enabled": true } }
} }
```

- `epoch`: the host generates a new random value on every launch.
- `layoutRevision`: a single host-wide counter; it increases only when the layout changes (configuration
  edited, control added or deleted). Inputs carry this value (section 6).
- `revision`: the per-connection message stream counter. Every `snapshot` resets it to 1, and every
  `state.patch` and `page.show` on the same connection increases it by 1. A page switch on one iPad
  does not affect the counters of other connections.
- `grid`: the host chooses it based on the screen size in `hello`. The remote fits the given grid to the screen and
  computes no layout of its own, except on a compact remote (below).
- `states`: the visible state of the control (title, icon, value, badge, enabled). Action definitions,
  commands, scripts or paths are never present in these messages.
- `controls[].tap`: optional; if `true`, the key's action is one-shot and the remote may
  classify the touch before sending (6.1 "Tap"). It does not say what the action is.

**Compact remotes.** An iPhone in portrait draws each page as a scrolling column, like the iOS Home
Screen (`DeckCore/PhoneLayout.swift`): controls in reading order (row, then column); runs of plain keys
become app-style icons, four to a row (three larger ones on a page of keys only); a card at least three columns wide, a one-column list three or
more rows tall, Now Playing, clock, weather, calendar, session lists and smart stacks take the full
width; a fader is a full-width horizontal bar; other tiles go two to a row. Keys and tiles in the column classify the touch first (6.1
"Tap"), so a scroll that starts on a key sends nothing. A narrow iPad window (compact width, regular
height) instead reflows the grid into four columns (`DeckCore/CompactGrid.swift`). Only where a control
is drawn changes: inputs carry the same `controlID`s and nothing new is sent (security.md K1). In
landscape the iPhone draws the host's grid as it is.

**Layout variants.** A page in `config.json` may give its own layout for iPad portrait, iPhone
portrait and iPhone landscape (config.md "Layouts"). The host then sends, on every control of that
page, the optional `controls[].variants`: an object keyed by layout name (`padPortrait` 3 × 5,
`phonePortrait` 4 × 6, `phoneLandscape` 5 × 3), each value either
`{ "col", "row", "colSpan"?, "rowSpan"? }` (spans default to 1) or `{ "hidden": true }`. The host
resolves every control of the page, so a listed layout names each control. The grid sizes are fixed
by this document and are not sent.

```json
{ "controlID": "spotify", "kind": "key", "col": 0, "row": 0, "colSpan": 1, "rowSpan": 1,
  "variants": { "phonePortrait": { "col": 0, "row": 0 }, "padPortrait": { "hidden": true } } }
```

- A remote in that screen shape and orientation draws the page from the listed layout and does not
  draw a hidden control. A layout not listed (or `variants` absent) is drawn as before (grid or
  "Compact remotes"). A remote ignores layout names it does not know; an older remote ignores the
  field. In major version 1 every value keeps one of the two shapes above, for every layout name,
  so a remote can always decode it.
- **Dock row** (iPhone portrait, since 2026-12-12), the one exception to "does not draw a hidden
  control": on the first page (Home), one-cell plain keys of the base grid's bottom row (the Dock)
  that `phonePortrait` places in its own bottom row are drawn together with the keys of that base row
  it hides, evenly spaced in base column order (at most 6), like the iPhone's Dock: 5 Dock keys on
  4 columns. Not for tiles, stack members, keys hidden by their state, or when anything else is in
  that row. Display only.
- Only where a control is drawn changes: inputs carry the same `controlID`s, and a hidden control
  is still a control of the page for the host (security.md K1). A change to a layout is a layout
  change (`layoutRevision`).

### 7.2 `state.patch`

```json
{ "type": "state.patch", "body": { "epoch": "k3j9…", "revision": 2,
  "changes": { "6F1C…": { "value": 0.55 } } } }
```

- The state of each control in `changes` is merged field by field; a `null` field deletes it.
- If the `epoch` differs, or the `revision` is not exactly one more than the previous one, the remote does not
  apply the patch and sends `resync { "lastRevision": n }` (`n` = the last revision it applied); the host
  answers that connection with a new `snapshot`.
- The host merges changes to the same control up to 30/s.

### 7.3 Page switching

Folder and page switching are actions on the host: the remote sends a key input, and the host
answers with `page.show { "pageID": "…", "revision": n }`. `page.show` only increases that connection's
`revision` counter; `layoutRevision` does not change.

- The page is per connection (section 8). The host keeps the shown page and a history of at most 32
  pages for each connection. Targets: a specific page (`pageID`), `back` (the last page in the history; the first page if the history
  is empty), `next`/`previous` (order in the configuration, wraps at the ends). Going to the page already shown
  sends nothing.
- A page key runs no action on the Mac and does not enter the pressed-controls record (6.4): it leaves the screen
  with the key's page, and its `up` may not arrive.
- `snapshot` carries the connection's current page as `currentPageID`. On a configuration
  change the page is kept; if the page was deleted, it returns to the first page.
- When the page changes, the remote sends `cancel` for a pressed key that leaves the screen, and `end` with the last
  value for a dragged fader (K7).
- **Swiping and page dots** (`pageRequest.v1`): if the host announces this capability in `hello`,
  the remote may request a page change:
  `page.request { "direction": "next" | "previous" }` (horizontal swipe) or
  `page.request { "pageID": "…" }` (tapping a page dot). The body has exactly one of the two,
  otherwise `bad_message`. This is a request, not an action: nothing runs on the Mac, the decision
  is the host's, and the result is again `page.show`. The host goes only to pages that are not hidden
  (`PageLayout.hidden`; menus cannot be swiped to), `next`/`previous` does not wrap at the ends, and it ignores the request while on a
  menu page or while the connection has a pressed key or a dragged fader.
  An unknown or hidden `pageID`, and a swipe at the end, are silently ignored (the layout may have
  just changed). The request counts as a tap for the automatic page. A remote does not send this message to a host that
  does not announce the capability; an old host returns `unknown_type`. The remote does not
  queue the request while there is no connection (6.5).
- **Pinning** (`pagePin.v1`, "Stay on This Page"): if the host also announces this capability, the remote
  may send `page.request { "pin": true }` or `{ "pin": false }`; the body has exactly one of
  `direction`, `pageID` and `pin`. When `true`, the host does not move that connection on its own:
  automatic page rules and the `idleHomeMinutes` return stop for that connection. Page keys,
  swiping and page dots keep working. With `false`, or when the connection ends, the pin
  is lifted; if a rule is in effect at that moment, the connection goes to the rule's page once it has been quiet (15 s).
  When pinning is switched on or off the host forgets the page from before the rule: it does not go back when the rule ends.
  Pinning does not change the page, does not send `page.show`, counts as a tap and runs nothing on the Mac.
  The remote keeps the choice itself and sends it again after every connection. Only a host that announces
  `pageRequest.v1` may announce `pagePin.v1`; `pin` is not sent to an old host that does not announce it
  (its body would be `bad_message` to it).
- **Tabs** (remote only): the iPad tab bar and the iPhone tab bar show one tab per page that is not
  hidden, except pages of a group, which share one tab when two or more of them are in the layout: "AI"
  (the Claude page `claude`, the Codex page `codex`, the Antigravity page `antigravity`), "Audio" (the Mixr page `audio`, the Music page
  `muzik`) and "Deck" (`main`, the Apps page `apps`), in that switch order. The tab sits at the place of the
  first of its pages and has a switch at the top of the page (e.g. "Claude | Codex | Antigravity"); a group page alone is a
  normal tab under its own title (DeckCore `PageTabs`). Tapping a group tab asks for the page of it this
  device showed last. While pages share a tab, a swipe moves by tab: the remote sends
  `page.request { "pageID" }` for the neighbouring tab's page instead of `direction`, and nothing at the
  ends. The iPhone's tab bar is a floating capsule of icons under the deck (held sideways: small icons in
  the title bar, so the short rows keep their height) (DeckCore `PageTabSymbols`:
  a filled SF Symbol per group or default page, else the title's first letter in a circle; VoiceOver
  reads the title). A red badge shows how many sessions wait in a "Needs You" tile on that tab (rows
  with `tool` and status `waiting`, 7.6); a long press shows every page. A page change slides by the tabs'
  order (`PageTabs.isForward`), not config.json's, so it moves the way the swipe went. Nothing on the wire changes and
  the host still decides (K1).
- **Automatic page** (config.md `autoPages`, `settings.idleHomeMinutes`): the host may also
  move a connection itself; the message is the same `page.show`. When a rule becomes active the host takes the connection
  to the rule's page; when the rule ends, if the connection is still on that page, it returns to its previous page.
  A connection that sent `input`, `page.request` or `prompt.answer` in the last 15 s is not moved; it is moved once it has been quiet.
  When no rule is active, a connection that gets no input for `idleHomeMinutes` returns to the first page.
  Ping/pong do not count as input; it is also not moved while a key is pressed or a fader is held. If the idle time has
  already elapsed when a rule ends, it goes directly to the first page. Automatic transitions are also added to
  the page history (`back` undoes them too).
- **App tab:** a page made for one Mac app (`PageLayout.app: true`; the FL Studio, Ableton Live and Logic Pro Mixers and the meeting page) has no
  tab or page dot of its own. All of them share one last tab, with that app's icon, so more integrations never make
  the tab bar longer. It opens the page of the app in front on the Mac; the host sends that page's ID as
  the `subtitle` of the state `deckos.appTab` (no control has this ID; `hidden: true` when the app in
  front has no page). The name and icon are the `title` and `iconHash` of the state `deckos.appTab.<pageID>`, one
  for each app page; the remote shows the icon alone and uses the name for VoiceOver and until the icon has loaded. While an app's page is on screen the tab stays and stands for that page, also
  when another app comes to the front. `next`/`previous` and swipes walk the tabs in this order; a
  `page.request` with `pageID` may name any app page ("All Pages" lists them). When a quiet, unpinned
  connection shows an app's page and another app with a page comes to the front, the host moves it there;
  it does not return to the first page after `idleHomeMinutes` while the page's app is in front.
  The meeting page (7.5) belongs to the call, not to one app: the tab opens it while a call runs in Zoom, Teams,
  Meet or a Discord voice channel, whichever app is in front, unless the app in front has a page of its own. Its name is the call's app
  ("Zoom", "Teams", "Meet", "Discord"; "Meeting" with no call), its icon the app's own (a call in a browser: a camera symbol). The "first page" a
  connection starts on and returns to is the first that is not an app's. The host never opens the
  tab by itself otherwise; an `app.front` rule does that.

### 7.4 Icons

- The layout and states refer to an icon only by `iconHash`.
- The remote caches icons on disk by hash (LRU, at most 50 MB). It requests the ones not in the cache
  in batches: `icon.request { "hashes": ["…"] }` (at most 16 per message, one open
  request at a time; limits in section 2).
- For each one the host sends `icon.data { "hash": "…", "mime": "image/png", "data": "<base64>" }`.
  At most 256 KiB per icon. The remote compares the SHA-256 of the received bytes with `hash` and
  discards them if they do not match. `icon.data` and `unknown_icon` errors carry the `id` of the `icon.request` in the
  `re` field; when one of the two has arrived for every requested hash, the request counts as
  closed and the remote may send a new one.
- For an unknown hash the host returns `error` (`unknown_icon`). If the connection's icon bytes in the last
  1 minute would exceed 32 MiB, it returns `error` (`rate_limited`, with `re`) for that hash; this also counts as that
  hash's answer. The remote does not re-request on that connection the hashes whose answer was not `icon.data`.
- Which controls carry icons (Phase 7): `app.open` keys, `keyboard.shortcut` keys with a target
  app (`bundleID`; the command symbol until the icon is rendered), app keys on the Apps page and the app
  menu header, app faders on the Audio page and the audio menu header.
  The icon is the app's icon on the Mac (at most 256×256 PNG); the host does not send the app's path or
  bundle ID for the icon, only its bytes.
- Keys that do not open an app (config keys, the Back/More/Bring to front/Quit/display/audio
  keys of dynamic pages, Mixr faders) carry an SF Symbol icon chosen by action type from a fixed table (`KeySymbols`): a white
  symbol inside a circle filled with the table's color (Control Center button; media pink,
  system gray, page blue), 128×128 PNG. The color comes from the same fixed table and
  shows only the action's type (media, system, page); config cannot change it. There is no icon field in config (decision 2026-12-10). The remote sees only the image; no symbol name or action is sent. The image
  says no more than the title already says (e.g. a lock icon on a lock key; K1).

### 7.5 Dynamic pages (Phase 6)

The host generates the controls of a page that has `"dynamic": "apps"`, `"audio"`, `"flStudio"`, `"ableton"`, `"logic"` or `"meeting"` in the configuration
(config.md). The list is always on the Mac; the remote still sends only `input` (K1).

- The layout is fixed: each dynamic page carries fixed "slots" in the grid (see the table below for 5 × 3). When
  the open apps or the apps playing audio change, the layout does not change and
  `layoutRevision` does not increase; the slots' title, value and visibility arrive with `state.patch`.
- Control IDs are the slot number (`deckos.apps.3`); the process number (pid), bundle ID or
  device UID are not in the ID. The `deckos.` prefix is reserved for the host; IDs in the configuration
  cannot use it.
- Slots keep their order and have no holes: when an app leaves the list, the apps after it move up
  one slot in the same order and the empty slots stay at the end; a new arrival takes the first slot
  after the last app. If there are more items than slots, the "More ›" key shows the next group of slots on that connection
  (per connection, like a page).
- Menus are hidden pages (`deckos.appMenu`, `deckos.audioMenu`; `PageLayout.hidden: true`).
  Pressing an app slot binds, for that connection, the menu's target to the app currently in the slot
  and opens the menu with `page.show`. Actions in the menu apply to this target; even if the slots
  change later, the target does not. If the target closes, the menu keys become disabled. After an action the menu
  stays open (bring to front, move to display, play/pause, mute, output selection), and the user may choose another
  action or return with "‹ Back". Only after "Close" does the host go back to the dynamic page
  (`page.show`), because the target no longer exists.
- A remote may draw the two menus as a sheet over the last page it showed (the iPhone and iPad
  remotes do, since 2026-12-11): the same controls as rows, the same `down`/`up`; "Done" and
  dismissing the sheet press the menu's `deckos.appMenu.back` / `deckos.audioMenu.back` key. Display
  only: the host sees the same inputs as from the grid (K1).
- A remote may draw the Audio page as a card per app slot instead of the grid (the iPhone and iPad
  remotes do, since 2026-12-12): `deckos.audio.N.volume` with that slot's `.mute` and `.menu` keys
  in one card, then `deckos.audio.master` and `deckos.audio.more`; hidden slots are left out. A tap
  on a card's button sends that key's `down` and `up`. Display only, the same inputs as the grid (K1).
- A fader drag is bound to the app in the slot at the moment of `begin`; if the slot switches to another
  app during the drag, the following `change`/`end` are ignored (6.4).
- Without Mixr on the Mac (DeckHost finds no Mixr app and Mixr does not answer), the host leaves the
  audio page and its menu out of the layout, and sends every `mixr.*` control as `hidden: true`. The
  page stays in `config.json`; it returns (a new `layoutRevision`) once Mixr is installed or opened, or
  on Reload. A remote on the audio page falls back to the first page (7.3); page keys and rules to it
  do nothing meanwhile. No new fields (since 2026-12-12).

- **FL Studio Mixer** (`flStudio`): `deckos.flStudio.master` with `.master.mute` and `.master.arm`, eight strips
  `deckos.flStudio.N.volume` / `.N.mute` / `.N.solo` / `.N.arm`, `.master.select` / `.N.select` (selects the track in FL Studio), the transport keys
  `deckos.flStudio.transport.X` (X: `play`, `stop`, `record`, `songMode`, `metronome`, `countIn`, `loopRecord`), and `deckos.flStudio.group.G`, which shows tracks 8G+1 to 8G+8
  in the strips on that connection (`active` on the group shown). A volume's `value` is FL Studio's 0...1
  (0.8 = 100%, 1 = 125%); `title` and `color` are the track's, `levels` its left and right level (0...1
  for -60...+6 dB). `active` on a key: it is on (muted,
  soloed, armed, playing, recording, song mode instead of pattern...). `transport.play` carries the song position in `subtitle` and the
  tempo in BPM in `note`, `transport.record` the armed tracks' names in `subtitle`. `active` on a
  select key: FL Studio's selected track. `deckos.flStudio.selected` is display only: that track's `title`, `color` and
  `levels`, or Master's when the page does not have the track. Strips and groups FL Studio has no tracks for are `hidden`. The host sends changes at
  most about 20 times a second, an update of the script as one patch, and `levels`, position and tempo only to a connection that shows the page. `badge` on the
  master says that FL Studio sends nothing back; the faders still work then.
  `deckos.flStudio.detail.X` are the details of the selected track (Master's as above), which a remote opens as a window:
  `volume`, `pan`, `width` (0.5 is the middle), `effect.S` (a key, `active` when on) and `effect.S.mix` for effect slots
  0-24, and `send.N` for its first 16 sends. `title` is the effect's or the target track's name, `color` the target's. What
  the track does not have, and everything but `volume` before FL Studio's script has answered, is `hidden`. A drag is bound to the
  track at `begin`. There is no menu page. The page has more strips than the grid has columns, so its
  cells overlap: a remote draws it as channel strips (an iPhone in portrait four at a time), not as a grid.
  `deckos.flStudio.plugin.X` are the knobs of one plug-in (FLStudioPlugin.swift), which a remote shows as a second area
  ("Plugin") next to the strips: `header` (`title` the plug-in's name, `subtitle` how many parameters it names, `active`
  while its window is in front in FL Studio), `knob.K` for knobs 0-7 and `last` for the parameter moved last in FL Studio
  (faders: `title` the parameter's name, `subtitle` FL Studio's text for its value, `value` 0...1 or none while FL Studio
  does not say where a VST parameter is), `knob.K.learn` (a key on an empty knob: puts the last moved parameter on it),
  `put` (the same for the first empty knob, `title` its number), `chip.C` for up to 12 plug-ins of the selected channel
  and mixer track (a key that shows that plug-in; `subtitle` "Channel" or "Slot N", `active` on the one shown) and
  `preset.previous` / `preset.next`. Everything is `hidden` until the script reports a plug-in. A drag is bound to the
  plug-in and parameter at `begin`. Which parameters are on the knobs is kept per plug-in name on the Mac.
  When the plug-in shown has an EQ template (FLStudioEQ.swift; for now FabFilter Pro-Q 4, matched by the plug-in's name and
  its parameters' names, never their numbers) and the script reports its bands, `eq` is shown (`title` the template,
  `active` while the plug-in is bypassed) with the faders `eq.scale` and `eq.output` (Pro-Q's gain scale and output
  level, `value` 0...1, `subtitle` "150 %" or "+3.0 dB"), the keys `eq.bypass` and `eq.autoGain` (`active` while on;
  auto gain hidden for a template without it), and for each band B (0-23) in use: `eq.B.used` (display only),
  `eq.B.on`, `eq.B.solo` and `eq.B.dyn` (keys: turn the band on or off, solo it so only its range is heard, or turn
  its dynamic EQ on or off; `active` while on) and the faders `eq.B.freq`, `eq.B.gain`, `eq.B.q`, `eq.B.shape`,
  `eq.B.slope`, `eq.B.stereo` and `eq.B.dynRange` (Dynamic Range, how far the gain moves when the dynamics act) (`value` 0...1 as FL Studio has it, none while unknown; `subtitle` the value in Hz, dB, Q, or the
  choice's name). Bands not in use are `hidden`. A remote draws the curve from these values with `FLEQCurve` and
  sends a band's fields as its faders (choices as a `begin` and an `end` with the choice's value; the host rounds to a
  choice). `eq.solo` is the mixer's solo key of the track the plug-in is on (`subtitle` the track's name, `active`
  while soloed; hidden for the channel rack, Master and tracks past 32): the spectrum is FL Studio's whole output, so
  soloing is how it shows that track. A press sends the mixer's own solo message for the track the script reported.
  Adding or removing a band is not offered. Wire to FL Studio on channel 11: the plug-in (CC 118, 119), the
  band (CC 88), the field (CC 89, `FLEQField`: 1 on, 2 frequency, 3 gain, 4 Q, 5 shape, 6 slope, 7 stereo, 8 solo,
  9 dynamics, 10 dynamic range; 0 "used" is never written) and the 14-bit value (CC 90 high, 91 low). A setting of the whole plug-in goes as CC 92
  (`FLEQGlobal`: 1 bypass, 2 gain scale, 3 output level, 4 auto gain) after CC 88 = 127 (no band, so a script from
  before CC 92 sets nothing), then the same value; the next CC 88 below 127 is for a band again. Back from the script: SysEx 13 (index, slot, band, flags 1 used 2 on 4 solo 8 dynamics, then for frequency, gain, Q, shape, slope, stereo and dynamic range: 1 if known
  and two 7-bit parts; an unused band stops after its flags; a script from before dynamic range stops after stereo) and SysEx 14 (index, slot, flags 1 bypassed 2 auto gain, gain scale and output level the same way).
  Spectrum: while the EQ page shows FL Studio's spectrum, the remote holds `eq` (`down` when the curve appears,
  `up` when it goes; nothing runs, K1). While any connection that shows the FL Studio page, is not over VPN and can
  run `eq` holds it, DeckHost keeps a Mixr `spectrum.start` lease on FL Studio (9.2, security.md 8). The frames
  become `levels` of `eq` (48 numbers 0...1 for -90...0 dBFS, bands spaced evenly in octaves over 20 Hz-20 kHz), sent
  like the mixer's levels only to connections that show the page, at most about 20 times a second; a second
  without frames removes them. The remote draws them behind the curve with 4.5 dB per octave added around 1 kHz
  (`FLEQSpectrum`).
  Compare and undo (2026-12-16) are the remote's own, with no new messages: "hear original" is a press of
  `eq.bypass` when the finger lands and another when it lifts (only if bypass was off); A/B snapshots and undo are
  copies of the 0...1 values above kept on the remote (`PluginAB`, `PluginHistory`, `FLEQCompare`), sent back as
  the same faders (`begin` and `end`) and `eq.B.on` presses, only for bands in use now (K1).
  Holding a band's point still on the curve is "listen": a press of `eq.B.solo` when the hold is recognised and
  another when the finger lifts (only if the band was not soloed). Focus (zooming the curve to the selected band)
  is drawing only. A double tap on a point (gain to 0 dB) and "Flip" (gain turned upside down) are `eq.B.gain`
  faders with a value worked out on the remote (2026-12-19). Dynamic EQ (2026-12-17): a band with `eq.B.dyn` on draws a dashed curve where the gain goes with
  its Dynamic Range and a DYN handle there; dragging the handle sends `eq.B.dynRange` as a fader. Threshold, attack
  and release are not on the page (no live level to set them by).
  **Pads** (FLStudioPads.swift): `deckos.flStudio.pad.N` for N 0-15 (pad 0 at the bottom left) are sixteen pads of the
  bank shown, which a remote shows as a third area ("Pads"): the channel rack's channels (one per pad, `title` the
  channel's name, `subtitle` its number, `color` its colour), or, while the selected channel is an FPC, the FPC's pads
  (`title` "Pad N", `subtitle` the note). `padBank.B` (B 0-3, `title` A-D, `active` on the bank shown) are shown only when
  there is more than one bank of 16. Everything is `hidden` until the script reports pads. A pad is not `tap`: `down`
  goes at touch down, with an optional `velocity` (6.1), and the note sounds until `up` or `cancel`; the host binds the
  note-off to the channel and note of the `down`, ends it when the connection closes (K7), and a second `down` of a
  pad that sounds does nothing. Wire to FL Studio on channel 10: CC 118 the channel (global index), then note on or
  off; the script plays it there with `channels.midiNoteOn` (the channel rack at note 60, FPC at the pad's note), which
  FL Studio records like a keyboard. Back from the script, every fourth update: SysEx 15 (source 0 rack / 1 FPC, the
  FPC's channel or 127, how many pads, at most 64) and SysEx 16 (source, place, channel, note, RGB as six hex digits,
  the channel's name as hex digits, at most 32 bytes), only while DeckHost's lease is fresh: every 2 s while any
  connection shows the FL Studio page, DeckHost sends CC 117 = 127 on channel 10, and the script reads names and colours
  only within 4 s of the last one (nothing otherwise). When the script stops, it ends the notes it started.
- **Logic Pro Mixer** (`logic`): Logic Pro through its Mackie Control support (layout B). `deckos.logic.master`
  (Stereo Out: a fader only), eight strips `N.volume` / `N.pan` / `N.mute` / `N.solo` / `N.arm` / `N.select`, `selected`,
  and `group.G` for Logic's bank G (strips 8G+1 to 8G+8). A volume's `value` is the fader's 0...1 (0.75 = 0 dB, 1 =
  +6 dB), its `subtitle` dB worked out from it (`-3.2`, `-∞`), `note` the highest meter step of the last 2 s in dB,
  `levels` the strip's meter (one value twice; Mackie Control has one coarse meter a strip and none for Stereo Out), and
  `title` the name on Logic's display (at most 7 characters, no colour). `N.pan` has `value` 0...1 (64/127 the middle)
  and `subtitle` such as `L20`, `C`, `R10`. A strip the bank does not fill is `hidden`; `group.G` is shown for the
  banks known to have strips. The transport keys are `deckos.logic.transport.X` (X: `start`, `rewind`, `forward`,
  `play`, `stop`, `record`, `cycle`, `click`); `transport.play` carries the position from Logic's time display in
  `subtitle`. No tempo. Before Logic answers, `master` has the `badge` "No signal from Logic Pro". A fader drag
  touches the fader in Logic at `begin` and lets it go at `end`.
- **Final Cut Pro** (`finalCut`): a jog wheel, edit keys and a transport bar shown in the App tab (7.3).
  Its `deckos.finalCut.*` key slots carry ordinary `down`/`up` input. The jog wheel taps the same frame
  keys in 1-frame or 10-frame steps. To slow down during a shuttle, DeckRemote uses the optional
  `deckos.finalCut.forwardHalfSpeed` or `deckos.finalCut.reverseHalfSpeed` slot followed by taps in
  the same direction. Without the corresponding slot it keeps the current speed. Releasing the
  shuttle sends `deckos.finalCut.stop`. The keys are enabled only while Final Cut is in front and DeckHost
  has Accessibility permission. No timecode or playback state is sent (security.md 5.22).
  Browser and Timeline controls use the same fixed slots for focus (`focusBrowser`, `focusTimeline`),
  browser navigation (`previousBrowserClip`, `nextBrowserClip`, `goToBeginning`), source editing
  (`selectClipRange`, `clearRange`, `append`, `playSelection`, `skimming`), and edit-point adjustments
  (`selectLeftEdge`, `selectRightEdge`, `selectBothEdges`, `nudgeLeft`, `nudgeRight`). Remotes show the
  workspace switcher when the host advertises both focus slots. Workspace selection is local to the remote.
- **Ableton Live Mixer** (`ableton`): like the FL Studio Mixer, with `deckos.ableton.` instead of `deckos.flStudio.`:
  `master` (Live's Main track; no switches), `master.select`, eight strips `N.volume` / `N.mute` / `N.solo` / `N.arm` /
  `N.select`, `selected`, and `group.G` for tracks 8G+1 to 8G+8 of up to 64 (the tracks Live's mixer shows; folded
  groups hide theirs). A volume's `value` is Live's 0...1 (0.85 = 0 dB, 1 = +6 dB) and its `subtitle` Live's own text
  for it, such as `-3.2 dB`. `N.mute` is the track activator (`active`: muted); `N.arm` is `hidden` for a track Live
  cannot arm (a group track). The transport keys are `deckos.ableton.transport.X` (X: `play`, `stop`, `record`
  (arrangement), `sessionRecord`, `loop`, `metronome`, `tapTempo`, `tempoDown`, `tempoUp`); `play` starts or stops,
  `tempoDown`/`tempoUp` round to the next whole BPM. `transport.play` carries the position (bars.beats.sixteenths) in
  `subtitle` and the tempo in `note`. Updates come about ten times a second. The detail window of the selected
  track: `detail.volume` (like its strip), `detail.pan` (`value` 0...1, 0.5 the middle, `subtitle` Live's text such
  as `25L`), `detail.send.0` to `.11` (sends to return tracks A-L: `title` the return track's name, `color` its
  colour, `value` 0...1, `subtitle` Live's text) and `detail.device.0` to `.15` (keys: `title` the device's name,
  `active` while it is on). What the track does not have, and everything but `volume` before Live's script has
  answered for that track, is `hidden`. A drag is bound to the track at `begin`, a press to the track shown.
  The page also has Live's session view, five scenes at a time: `clip.N.R` (strip N, row R 0-4; `title` and `color` the
  clip's, `active` while it plays or records, `subtitle` `queued` / `recording`; an empty slot has no `title` and
  `subtitle` `armed` when the track is armed), `scene.R` (`title` Live's name or the scene number, `subtitle` `queued`),
  `N.stop`, `stopAll`, and `scenes.up` / `scenes.down` (both `title` the scenes shown, such as `6-10`; `enabled` when
  there are more). A press launches the clip or scene, stops the track or all clips, or shows other scenes. Live
  reports one window of eight tracks by five scenes: the last remote to choose a group or scenes sets it. On another
  remote, clips and scenes of a window Live does not report have `subtitle` `unknown` (no `title`): a press asks for
  that remote's window again and launches nothing. A remote shows
  the clips or the strips (a Mixer | Clips switch of its own).
- **Meeting** (`meeting`, security.md 5.20): five keys `deckos.meeting.mic`, `.camera`, `.hand`, `.share`, `.leave`.
  `active` is the call's state (mic open, camera on, hand up, sharing); absent with the badge "Unknown" when the app's
  label could not be read. Every key is disabled with the badge "No call" while there is none; `share` is enabled only
  while a share runs (it only stops one). A `down` presses the key once (the mic is a plain toggle; no
  hold-to-talk yet, security.md 5.20). Leave is sent only after a 0.6 s hold on the remote. In a Discord voice
  channel `hand` is titled "Deafen" (`active`: deafened) and `leave` "Disconnect"; the remote draws them so.
  In a browser, Meet and the Zoom and Teams web apps get the camera symbol as the App tab icon. No menu page. A remote draws the page as five large keys (direction B), not as a grid.

New optional fields (an old remote ignores them, the major version does not change):

| Field | Meaning |
|---|---|
| `ControlState.hidden` | `true`: the slot is empty (or a `mixr.*` control without Mixr); the remote does not draw the control and it cannot be pressed. The host also sends a hidden control as `enabled: false`. |
| `ControlState.levels` | Left and right level, 0...1 (FL Studio and Ableton Live Mixer volumes only). |
| `ControlState.color` | The track's colour, `0xRRGGBB` as a number (FL Studio and Ableton Live Mixer volumes, Ableton clips and scenes). |
| `ControlState.theme` | `"claude"`, `"codex"` or `"antigravity"`: draw the tile in that AI's colours on any page (7.6 "Page themes"; `claude.rings`, `codex.rings`, `antigravity.rings`). |
| `PageLayout.app` | `true`: a page for one Mac app, shown in the App tab (7.3). |
| `PageLayout.hidden` | `true`: menu page; it gets no dot in the page indicator and is not reached with `next`/`previous`. |

Slots in a 5 × 3 grid:

| Page | Cells |
|---|---|
| Apps (`apps`) | 0-13: open apps (`deckos.apps.<n>`), 14: "More ›" |
| App menu | row 0: app name, "Bring to front", "Close" (column 4); row 1: displays (`→ LG …`, hidden if not connected); row 2 column 4: "‹ Back" |
| Audio (`audio`) | columns 0-3 each an app: fader (row 0), mute (1), output menu (2); column 4: system output fader (rows 0-1), "More ›" (row 2) |
| Audio menu | row 0: app name, "Play/Pause" (only apps that support it), mute; rows 1-2: "System output" and output devices, "‹ Back" |

The cell number is `row × column count + column`. The Apps and Audio pages have no "‹ Back" key
(since 2026-12-11): page dots, swipe and the page overview leave them (7.3). The hidden menus keep
theirs, because a menu page has no dot and ignores `page.request`. The Audio page's list is Mixr's `apps.list`
(section 9); an app that has stopped stays in its slot as "Not playing" as long as it stays open on the Mac. Apps that
support play/pause (Music, Spotify) are in the list when open even if they are not playing.

### 7.6 Dashboard tiles

A `key` that carries `"show": "<source>"` in the configuration is a dashboard tile (config.md). The host fills its state
from data it reads on the Mac; the remote still only displays and sends key input (K1).
The layout is as on normal pages (it may be 2 cells wide with `colSpan`), and the data arrives
with `state.patch`.

- New optional field `ControlState.subtitle`: short text of at most 2 lines (with `\n`). The remote
  draws a `key` that carries `subtitle` as a tile: title, first line large, second line
  small, `value` (0-1) a gauge (bar or ring). An old remote ignores the field and draws a normal key.
- New optional field `ControlState.series`: at most 60 numbers, each 0-1, oldest to newest.
  The remote draws it as a small line chart in place of the gauge.
- New optional field `ControlState.mark` (0-1): a notch above the gauge. On limit
  tiles it is the elapsed share of the window (pace). If `value > mark`, usage is ahead of pace and
  the remote draws the gauge red.
- New optional field `ControlState.note`: a single short line below the gauge (e.g. the pace
  forecast). Drawn red if `value > mark`, otherwise in the secondary color.
- A tile with no action only displays: it is `enabled: false`, but the remote does not draw it dimmed.
  A tile with an action works like a normal key.
- New optional field `ControlState.rows`: a short list of at most 6 rows, each row
  `{label, status, detail?}`. `status` is `running`, `waiting` or `idle`; the remote draws an unknown value
  like `idle`, and `waiting` is red. The remote draws as many rows as fit.
- New optional field `ControlState.media` (only `media.nowPlaying`): drawn like the Apple Music lock
  screen card. Fields: `title` (required), `artist`, `album` (each at most 80
  characters), `duration` and `position` (seconds), `positionAt` (the moment `position` was read, Unix
  seconds by the Mac clock),
  `playing` (bool), `artworkHash` (cover art, via the 7.4 icon flow), `appIconHash` (Music or Spotify
  icon), `controls` (bool; if `false` the buttons are dimmed). While `playing`, the remote advances the position with its own
  clock from `positionAt` (both clocks are tied to network time; if the iPad clock is behind,
  the position does not go backwards) and stops at `duration`. The host resends the position
  only when the track or play state changes or when the real position deviates from the estimate by more than 2 s.
  The buttons add `part` to `input` (6.1). An old remote ignores the field and draws
  `subtitle` (`Song\nArtist`) as a normal tile; `value` is the progress.
- New optional field `ControlState.weather` (only `weather`): drawn like the iPadOS Weather
  widget. Fields: `city`, `temperature`, `high`, `low` (integer °C), `condition` (short
  text), `symbol`, `hours` (at most 6: `{label, symbol, temperature}`, the first is `Now`),
  `days` (at most 7: `{label, symbol, low, high}`, the first is `Today`). `symbol` is an SF Symbol name
  from a fixed table (`WeatherSymbol`); the remote draws a value not in the table as `cloud.fill`
  (it does not use the name as is). The tile has no action. An old remote draws `subtitle`.
- New optional field `ControlState.tint`: the color of the `series` chart (of the gauge if there is no `series`, after Phase C), `green`, `blue`, `orange`,
  `pink` or `purple`; orange if absent or unknown.
- New optional field `ControlState.calendar` (only `calendar.next`): drawn like the iPadOS Calendar
  widget. Fields: `weekday` (`THURSDAY`), `day` (day of the month), `items` (at most 3:
  `{title, day, time, tint}`, `day` is `Today`/`Tomorrow`/short day, `time` is `09:30 – 10:00` or `All day`),
  `countdown` (for the first event, `in 25 min` or `Now`). On a VPN connection `title` is always
  `Event` (security.md 5.9). The host refreshes this tile once a minute.
- New optional field `ControlState.clock` (only `clock`): drawn like the lock screen clock.
  The iPad writes the time and date from its own clock and time zone (the Mac time is not sent). A single field
  `summary`: at most 3 short items next to the date, each `{symbol, text, tone}`. `symbol` is an SF
  Symbol name from a fixed table (`SummarySymbol`: `sparkle`, `exclamationmark.triangle.fill`, `music.note`);
  the remote does not draw one that is not in the table; `text` at most 24 characters; `tone` is `normal`,
  `warning` (orange) or `critical` (red), unknown is `normal`. The host chooses the items itself in a fixed
  order (config cannot change this): Claude 5-hour usage (`34%`, `warning` if ahead of
  pace), a pending permission prompt (only to a device that receives prompts, 7.7) or a pending
  session (`1 waiting for permission`, `critical`; the permission prompt if both), the name of the playing song if there is one (`music.note`, shortened to 24 characters;
  only if the configuration also has a `media.nowPlaying` tile, i.e. the Mac is already reading it:
  the clock tile alone does not start reading Music/Spotify, security.md 5.6).
  If there is no data the item is not sent; `summary: []` is only the time and date. An old remote draws `subtitle`
  (`Clock` / items instead of `10:11`) as a normal tile.
- New optional field `ControlState.raise` (bool, only for tiles in a stack, see below):
  the host sets this to `true` in only these fixed cases: while there is a waiting session in `claude.sessionList`
  or `codex.sessionList` (`home.needsYou`: in either), and while `media.nowPlaying` is playing; when the condition ends it deletes it with `null`.
- New optional field `TileRow.tool` (only `home.needsYou`): `claude` or `codex`, the AI the row is about; the remote draws
  that AI's mark in its theme colour (7.6 "Page themes"). Unknown or absent: the plain status dot. `TileRow.status` `done`
  (a finished turn) is drawn like `idle` by a remote that does not know it.
- New optional field `TileRow.info` (only `claude.sessionList` and `codex.sessionList`): when the row is tapped the remote shows this
  information in a sheet on the iPad; nothing goes to the Mac (K1), except "Write to Claude" (7.8). Fields,
  all optional: `started` and `active` (the moment DeckHost received the first and last hook from that session,
  Unix seconds by the Mac clock; if DeckHost restarts, `started` is that moment; the remote writes it like "3h ago"),
  `model` (at most 32 characters), `context` (context fullness 0-1), `cost` (estimated
  USD, 0-10⁶), `tokensIn`, `tokensCached`, `tokensOut` (since DeckHost first saw that session;
  input = `input` + `cacheCreation`, cache = `cacheRead`; each 0-10¹²; security.md
  5.3), `channel` (`claude.sessionList` only: the host's id of the session's channel helper, for
  "Write to Claude" in the sheet, 7.8 "From a session"). The host sends `info` only on a `claude.sessionList` tile that has no action (on a tile
  with an action a tap is already an `input`). If a row has no `info`, the remote does not draw the row as tappable.
  The row list in the tile does not scroll (as many are drawn as fit). An old remote ignores the field.
- New optional field `ControlState.bars` (only `mac.topApps`): a bar list of at most 5 rows
  (like Screen Time), each row `{label, value, text, iconHash?}`: `label` at most 32
  characters, `value` 0-1 (the share of the Mac's total processor capacity, all cores = 1; not scaled
  to the largest), `text` (`7.1%`, the same share), `iconHash` the app's icon (7.4 icon flow).
  An old remote draws `subtitle`.
- New optional field `ControlState.rings` (only `claude.rings` and `codex.rings`): nested activity rings like the
  Fitness app's, outermost first, at most 3, each `{label, value, mark?, text, detail?, ahead?}`:
  `label` at most 16 characters (`5-hour`), `value` 0-1, `mark` the pace notch (as `mark` above),
  `text` at most 12 (`34%`), `detail` at most 40 (`Resets 13:10`), `ahead: true` when usage is
  ahead of pace or full (the remote draws `text` red). The remote clamps what it decodes. Display
  only. An old remote draws `value`/`mark` (the outer ring) and `subtitle`.
- New optional field `ControlState.active` (bool, Phase C): the thing the key is bound to is currently
  on (the current scene in OBS, recording/streaming in progress; a HomeKit light on; a MIDI/OSC `toggle` key on).
  The remote draws the key highlighted (filled, colored); normal if `false` or absent. The host sends the badge separately
  ("Recording", "On"); a new remote draws both together, an old remote ignores `active` and
  sees only the badge.
- `push` tile (Phase C, security.md 5.11): a value that a script on the Mac pushes to `127.0.0.1:4318`.
  There are no new fields: `text` → the first line of `subtitle`, `detail` → the second line, `value` → gauge,
  `tint` → `tint` (a new remote also draws the gauge with this color when there is no `series`; an old remote
  ignores the color). If there is no value or it has expired, `subtitle` is `No data`. If the tile carries
  `"vpn": "hide"`, only the title and a `subtitle` of `Hidden` go to a VPN connection.
- Tile text carries no path, project name or session ID (security.md 5.2). The single exception is
  the folder name in `claude.sessionList` rows (security.md 5.4).

**Stack (Smart Stack):** the optional `ControlLayout.stack` in the layout (at most 32 characters,
letters, digits, `-`; valid within a page) merges tiles that share the same slot: controls on the
same page that carry the same `stack` value have the same `col`, `row`, `colSpan`, `rowSpan`,
are all `key`s, a stack has 2-6 controls, and no other control intersects the stack's area,
even partially (the host checks this when loading the configuration, config.md). The remote draws one
tile from the stack and shows vertical page dots on the right edge; a vertical swipe moves to the previous /
next tile in the stack. The switch is only on the iPad, no message goes to the Mac and it does not
count as a page swipe. A swipe must not trigger a press: on a tile in a stack the remote sends `down` not on touch
but once the touch is classified. If the finger lifts having moved less than 10 pt, `down` and immediately `up`
(tap); if it stays pressed for 0.3 s having moved less than 10 pt, `down`, and `up` on lift (press and hold);
if it moves more than 10 pt before 0.3 s elapses it is a swipe and no input is sent (if vertical, the stack
turns; if horizontal, it becomes a `page.request` like a page swipe). Movement after a press-and-hold has begun
does not break the press, as on a normal key. The same classification also
applies to card buttons (`part`) and `info` rows. The `t` of `down` is the moment the touch began, so the long press duration does not change. This
delay is only for tiles in a stack. A tile that is not shown is not on screen: a key held down gets `cancel` when the stack turns
(6.4, K7).

Which tile is in front: the first one in configuration order among those with `raise: true`; if none, the stack's
first tile. The remote applies this at launch, on `snapshot` and when the layout changes; afterwards it turns to a
tile only when that tile's `raise` becomes `true` while it was not (rising edge). The tile the user
swiped to stays in place even when `raise` is lifted. If a rising edge arrives before 15 s have passed since the last touch on the stack (swipe or
press), the remote turns when the 15 s are up, if `raise` is still
`true` at that time. An old remote ignores `stack` and `raise` and draws the tiles on top of each other: the top one
(the last in the configuration) is visible and only it can be pressed.

| Source | Title (if absent) | `subtitle` | `value` |
|---|---|---|---|
| `claude.fiveHour` | Claude 5-hour | `42%` / `Resets 21:20` (`Mon 09:00` if more than a day away) | share used; `mark` + `note` below |
| `claude.sevenDay` | Claude weekly | same format | share used |
| `claude.rings` | Claude | `5-hour 34% · Weekly 61% · Context 20%`; before the first limits `Waiting for data` | 5-hour share used, its `mark`; `rings`: 5-hour, weekly, the active session's context (`—` / `No active session` without one) |
| `claude.offMac` | Claude cloud | `~$4.10 · ~1.2M tokens` / `Today 9% · window 3%`; before calibration the second line is `Waiting for calibration`, before the first report `Waiting for data` | none; estimate of non-Mac usage (security.md 5.17) |
| `codex.fiveHour` | Codex 5-hour | format of `claude.fiveHour`; Codex's short window (shorter than 1 day) | share used; `mark` + `note`, window length as reported by Codex |
| `codex.sevenDay` | Codex weekly | same format; long window (1 day or longer) | share used; `mark` + `note` |
| `codex.rings` | Codex | `5-hour 22% · Weekly 48%` (`· Context 31%` when Codex gives the context window); without limits the text of `codex.fiveHour` | short window's share used, its `mark`; `rings`: short window, long window (`—` / `Not on this account` if missing), the newest request's context in the last 10 minutes when known |
| `codex.sessionList` | Codex sessions | format of `claude.sessionList`, from Codex hooks; before the first hook `Waiting for data` / `Set up Codex in deckOS on the Mac` | none; `rows` and `TileRow.info` (model, context, tokens; no cost) as `claude.sessionList` |
| `codex.tokenRate` | Codex tokens/min | format of `claude.tokenRate`; tokens of Codex model requests (cache = cached input) | none; `series` |
| `home.needsYou` | Needs You | `2 waiting` / `1 finished`; with nothing `Nothing waiting` and no rows | none; `rows`: Claude, Codex and Antigravity sessions waiting (longest first, `Waiting · 3 min`), then turns ended (`Stop`; Codex also `Interrupt`) in the last 15 min (newest first, status `done`, `Done · 2 min`); each with `tool`; no `info` |
| `codex.today` | Codex today | `412.0K` / `tokens · 23 prompts` since midnight (Mac's time zone; DeckHost keeps it in memory, a restart counts from zero) | none |
| `antigravity.rings` | Antigravity | `5-hour 53% · Weekly 14%` (`· Context 31%` when hooks report context, otherwise `· Claude/GPT 0%` when reported); without limits the text of Antigravity CLI status | 5-hour window's share used, its `mark`; `rings`: 5-hour window, weekly window (`—` / `Not on this account` if missing), newest request's context in the last 10 minutes or Claude/GPT quota window |
| `antigravity.sessionList` | Antigravity sessions | format of `claude.sessionList`, from Antigravity hooks; before the first hook `Waiting for data` / `Set up Antigravity in deckOS on the Mac` | none; `rows` and `TileRow.info` (model, context, tokens; no cost) as `codex.sessionList` |
| `antigravity.tokenRate` | Antigravity tokens/min | format of `claude.tokenRate`; tokens of Antigravity model invocations (cache = cached input) | none; `series` |
| `antigravity.today` | Antigravity today | `412.0K` / `tokens · 23 turns` since midnight (Mac's time zone; DeckHost keeps it in memory, a restart counts from zero) | none |
| `claude.sessions` | Claude Code | `2 active · Opus 5.5` / `Context 38% · $3.12` | context fullness |
| `deckos.connection` | deckOS | `Local network` or `VPN` / `1 paired device` | none |
| `claude.sessionList` | Claude sessions | `1 waiting` / `2 running · 1 idle` (the first line is the first non-empty state) | none; `rows`: waiting, running, idle in that order, `deckOS · waiting · 3 min` |
| `media.nowPlaying` | Now Playing | `Song` / `Artist`; if nothing is playing `Nothing playing` / `Music or Spotify` | progress; `media` above |
| `weather` | Weather | `9° · Partly cloudy` / `Istanbul · H:12° L:6°`; until the first data `Waiting for data` | none; `weather` above |
| `mac.cpu` | CPU | `14%` / `User 9% · System 5%` | none; `series` last 2 min (every 2 s, 0-1), `tint` `green` |
| `mac.gpu` | GPU | `6%` / `Usage`; until the first reading `Waiting for data`, if the driver does not report `No data` / `This Mac does not report GPU usage` | none; `series`, `tint` `green` |
| `mac.memory` | Memory | `21.2 GB` / `of 64.0 GB` (binary GB, like Activity Monitor) | none; `series` used / total, `tint` `blue` |
| `mac.network` | Network | `↓ 7.9 MB/s` / `↑ 245 KB/s` | none; `series` download, 0-1 relative to the window's highest, `tint` `orange` |
| `calendar.next` | Calendar | `Sprint` / `Tomorrow 09:30 – 10:00`; if none `No upcoming events`; if no permission `Calendar permission needed` | none; `calendar` above |
| `clock` | Clock | `Clock` / items joined with `·` | none; `clock` above. The host refreshes when the summary changes and once a minute |
| `mac.topApps` | Top CPU | `Xcode 7.1%` / `Safari 5.7%` | none; `bars`: up to 5 apps using the most CPU, by the last 60 s average, every 5 s |
| `claude.tokenRate` | Claude tokens/min | `18.4K` / `output 2.1K · cache 12.9K` (last 60 s) | none; `series`: last 10 min, 20 slices of 30 s, 0-1 relative to the largest |

**Pace (limit tiles):** the host uses the window length (5 hours, 7 days) and `resets_at` to
compute the elapsed share: `mark = (window − (resets_at − now)) / window`, 3 digits.
The time of reaching `100%` at the average rate so far is `now + (100 − used) × elapsed / used`.
If this is before the reset, `note` = `At this pace, full around 18:40` (`Wed 14:00` if more than a day away),
otherwise `At this pace, it lasts`; at `100%` `Full`. In the first 5% of the window or below `1%`, the forecast
is meaningless: `mark` and the forecast are not sent (at `100%` it still says `Full`). The host refreshes these tiles once a minute even if no new data arrives
(a field that has not changed is not sent).

Codex tiles also say `Codex not found` / `Install Codex CLI on the Mac` if Codex is not found, `Could not read limit` / `Sign in to Codex with ChatGPT` if reading
fails, `Codex did not start` / `Update Codex CLI` if the app-server exits without answering, and `Not on this account` if the account does not have that window; if Codex
gives no reset time, only the percentage is written and there is no pace (security.md 5.15).
Antigravity `antigravity.rings` similarly says `Antigravity CLI not found` / `Install agy CLI on the Mac`, `Can't read limit` / `Sign in with agy login`, or `Antigravity CLI failed` / `Update agy CLI` when `agy usage --json` is missing or fails (security.md 5.21).

When there is no data, limit tiles say "Waiting for data", a reset window says "0% · reset",
the session tile says "No active sessions", the session list says "Waiting for data" until the first hook, then "No sessions"
if there are no sessions, and the token tile says "Waiting for data" until the first data.
The source of Claude Code data is in security.md 5.2 and 5.3.

Page themes (remote only): a remote draws the page whose `pageID` is `claude`, `codex` or
`antigravity` in that AI's own colours instead of the Fitness colours (`DeckCore/PageTheme.swift`):
the rings and their labels, the `series` chart, the dot of a `running` row and the round button of
a key without an icon; the page title and a tile's large value are serif on the Claude page,
monospaced on the Codex page and rounded on the Antigravity page. The page
background and cards stay the system ones, light and dark mode both; text keeps 4.5:1 and graphics
3:1 against the card (WCAG AA). On other pages a tile is drawn in an AI's colours only when its
`ControlState.theme` names that AI: the host sets `"claude"` on `claude.rings`, `"codex"` on
`codex.rings` and `"antigravity"` on `antigravity.rings` tiles, wherever they are (Home's rings). A remote ignores a value it does not know and an
older remote ignores the field. Other tiles on other pages are unchanged.

### 7.7 Claude Code permission prompts

When Claude Code asks for permission for a tool on the Mac, the host may show the prompt on the iPad; the iPad only returns
an "allow" or "deny" answer. The flow and limits are in security.md 5.5.

**Capability.** Both sides always announce `claudePrompt.v1`. If either side did not
announce it, no `prompt.*` message is sent; if one arrives, the host returns `unknown_type`. Whether the feature is on
is decided not by the capability but by the setting on the Mac: while `settings.claudeApprovals` is off, the
host does not send `prompt.show` and ignores an incoming `prompt.answer`; it can be switched on and off during a connection, and
reconnecting is not needed.

**`prompt.show`** (host → remote):

```json
{ "type": "prompt.show", "body": {
  "promptID": "9f2c0d7e5b1a4c3e8d6f0a2b4c6e8f10",
  "folder": "deckOS", "tool": "Bash",
  "summary": "rm -rf node_modules && npm install",
  "truncated": false, "canAllow": true, "reason": null,
  "expiresIn": 60
} }
```

| Field | Meaning |
|---|---|
| `promptID` | 128 bits random, 32 lowercase hexadecimal characters. Single use. |
| `folder` | The session's folder name (not the path), at most 32 characters including markers (a marker is not split); may be absent. |
| `tool` | Tool name: only `Bash`, `Edit`, `Write`, `MultiEdit`, `NotebookEdit`, `WebFetch` (security.md 5.5 allow list). |
| `summary` | Bash: the command. WebFetch: the raw `url` string as is (marked); to be approvable it must comply with the security.md 5.5 "URL rule". File tools: the path, for information only (relative if inside the project, `~/…` if in the home folder, otherwise absolute). At most 300 characters and 6 lines; the limit applies to the raw text before marking. |
| `truncated` | `true` if `summary` was cut or exceeded the line limit. |
| `canAllow` | If `false`, the remote never shows **Allow**, only "Answer on Mac" and **Deny**. Always `false` for file tools; other cases are in security.md 5.5 "No approval without seeing". |
| `reason` | When `canAllow: false`, the cause: `file`, `url`, `long`, `characters`. If more than one applies, the first in this order is sent. |
| `expiresIn` | Remaining lifetime, seconds (1-60). No absolute time; clocks may differ. |

Texts are marked on the host, not deleted: every character in Unicode classes Cc, Cf, Zl and Zp
(tab, bidi direction marks, zero-width characters, U+2028/2029) is replaced with a visible marker
(`⟨U+0009⟩`); only the `\n` line break in `summary` remains. This applies to all of `folder`, `tool` and
`summary`. If `summary` has even a single character other than printable ASCII (U+0020-U+007E) and `\n`,
`canAllow` becomes `false` (security.md 5.5): tabs, invisible
spaces, look-alike letters and right-to-left letters can make the displayed text
look different from the text that will run (`rm -rf ./build⟨TAB⟩~`). The remote draws the text as plain text in a forced left-to-right
direction: no Markdown, links or data detection; long lines are wrapped, never
cut, and the card is scrolled if necessary.

**`prompt.clear`** (host → remote): `{ "promptID": "…", "reason": "answered" | "expired" | "cancelled" }`.
`answered`: a device answered. `expired`: time ran out. `cancelled`: the prompt is no longer waiting
for an answer (the Claude Code hook closed, for example because it was answered from the terminal or the turn was interrupted;
or `claudeApprovals` was switched off). The remote closes the card; it ignores a `promptID` it does not know.

**`prompt.answer`** (remote → host): `{ "promptID": "…", "allow": true }`. There is no reply.

- The host accepts the answer only from the authenticated connection, not over VPN, to which it sent
  `prompt.show` for that `promptID`. Every other case (unknown, expired,
  answered, shown to another connection, malformed `promptID`) is silently ignored; which
  IDs are open cannot be learned this way. If `allow` is not a boolean, `bad_message`.
- If `allow: true` arrives for a prompt with `canAllow: false`, it is ignored.
- The first valid answer wins; the host sends `prompt.clear` (`answered`) to the other connections.
  The answering device closes its own card as soon as it answers.
- When the remote reconnects it does not send old answers (K7). The host re-sends open prompts as
  `prompt.show` with the remaining `expiresIn` (it does not generate a new `promptID`).

**Remote card.**

- It opens in the middle of the screen (on an iPhone held upright: as a sheet from the bottom edge) whichever
  page is showing and blocks tapping the keys underneath.
  At the moment it opens, `cancel`/`end` are sent for held controls (K7, 6.4).
- Folder and tool at the top, countdown on the right; `summary` in the middle in monospaced type. If `truncated`,
  "… (truncated)" at the end of the text. When `canAllow: false`, the cause is written on one line
  (`reason`: `file` "File change: approve on Mac", `url` "Address could not be verified: approve on Mac",
  `long` "Long text: approve on Mac",
  `characters` "Special characters: approve on Mac").
- **Deny** always; **Allow** only when `canAllow`. Allow becomes enabled 0.5 s after each time the question
  shown on the card changes (the next question).
- New prompts go into a queue and do not replace the card being shown; the card says "1/2".
- When time runs out the remote also closes the card itself and sends no answer.
- When the app stops being active (Control Center, app switcher) the card is covered and its text does not
  stay on screen; when it goes to the background the card is deleted (so the app switcher does not take a screenshot).
  The prompt text is not written to disk, cache or log; no notification is shown.

**Limits.** `prompt.answer` is at most 4 KiB and 10/s per connection; excess is dropped.

### 7.8 Typed text to Claude (`claude.compose`)

A `claude.compose` key opens a "Write…" sheet on the remote; the text typed there goes to the Claude
Code session the key shows. The rules (device mark, Face ID, Mac confirmation, VPN, text rule) are in
security.md 5.16 "Typed text". This is the only remote → host message that carries text (K1).

**Capability.** Both sides announce `claudeCompose.v1`. If the remote did not announce it, a
`claude.compose` gets `unknown_type`; a remote does not send one to a host that did not announce it.

**Key state.** A `claude.compose` key carries `ControlState.compose`: an array of controlIDs of fixed
`claude.reply` keys (enabled, page order, at most 8) that the sheet offers as chips; `[]` for none.
A chip presses that key with a normal `input`, so a fixed reply's text never goes to the remote. Its
`subtitle` is the target (`→ deckOS`), `No open session` or `Off on the Mac`, like `claude.reply`. A
remote that does not know `compose` draws it as a tile and its press does nothing on the host.

**`claude.compose`** (remote → host, with `id`):

```json
{ "type": "claude.compose", "id": 41, "body": { "controlID": "claudeYaz", "text": "Evet, PR'i ac." } }
```

**`claude.composeResult`** (host → remote, `re` = the `claude.compose` id):

```json
{ "type": "claude.composeResult", "re": 41, "body": { "ok": false, "reason": "target_changed" } }
```

`reason` when `ok` is false: `not_allowed` (replies off, device not marked, not a `claude.compose`
key, or over VPN), `no_session`, `target_changed` (the new target goes out in the same turn as a
`state.patch`), `invalid_text`, `rate_limited`, `cancelled_on_mac`, `not_sent` (the helper could
not be written). An unknown reason counts as not sent. With "Confirm Typed Text on Mac" the result
comes after the Mac's answer (at most 30 s). The remote keeps one `claude.compose` open at a time,
gives up after 45 s, and treats an `error` with the same `re` or a closed connection as not sent;
it never resends by itself (K7).

**From a session (`claudeSession.v1`).** Both sides also announce `claudeSession.v1`; without it a
`claude.select` gets `unknown_type` and a `claude.compose` without `controlID` gets `not_allowed`.
A `claude.sessionList` row's `info` may carry `channel` (integer > 0): the host's id of that
session's channel helper while it can be the reply target. The remote shows "Write to Claude" in the
row's detail and sends:

```json
{ "type": "claude.select", "id": 42, "body": { "channelID": 2 } }
```

The host makes that helper the target for every device (as a `claude.target` key does) and sends the
new states and chat; if the id is not a candidate or the connection may not type to Claude, it
answers `error` `action_failed` (same `re`) and changes nothing. At most 4 KiB and 1/s per
connection; a select over the rate also gets `action_failed`, so the sheet never opens on the old
session. The sheet then sends `claude.compose` without `controlID` and with the picked helper
(`{ "text": "...", "channelID": 2 }`), checked as above with "It goes to the target you see"; if
`channelID` is missing or is no longer the target (another device picked a session, or the helper
left), the result is `target_changed` and nothing is sent.

### 7.9 Chat view (`claude.chat`)

The "Write…" sheet shows the target session's prompts and Claude's end-of-turn answers. Rules (source,
cleaning, who may see it) are in security.md 5.16 "Chat view".

**Capability.** Both sides announce `claudeChat.v1`; the host sends `claude.chat` only to a remote that
announced it. A remote never sends it (`bad_message`).

**`claude.chat`** (host → remote): the whole chat of the current target, sent when it changes, when
the target changes and after `auth.ok`; an empty body when the device may not (or no longer) see it.

```json
{ "type": "claude.chat", "body": { "target": "→ deckOS", "running": false, "entries": [
  { "kind": "prompt", "text": "README'yi guncelle", "source": "Mac" },
  { "kind": "reply", "text": "Guncelledim ve PR #95'i actim." }
] } }
```

| Field | Meaning |
|---|---|
| `target` | The target's label, as on the key's `subtitle`; empty with no target or no permission. The sheet shows entries only when it equals the label it shows. |
| `running` | A prompt was seen and no answer since. |
| `entries` | Oldest first, at most 20 (a remote drops the rest). `kind`: `prompt` or `reply` (unknown: shown as a reply). `text`: at most 2000 characters, 60 lines, plain text. `source` (prompts only): `Mac`, `iPad` or `iPhone`. |

## 8. Multiple devices and connection loss

- v1 is for a single iPad, but the host broadcasts the same layout and the same state to every authenticated
  connection; page selection is per connection. Device-specific profiles (by `deviceID`) may be added in a later
  version; since this is a new optional field, it does not require a major version.
- When the iPadOS app goes to the background or the screen locks, the connection closes; this is normal.
  When it returns to the foreground, the remote reconnects immediately and receives a new `snapshot`. Briefly becoming inactive
  (Control Center, notification, app switcher gesture) does not close the connection;
  held keys get `cancel` and held faders get `end` (6.4).
- If the Mac is off or unreachable, the remote shows the last layout it drew grayed out and disabled,
  with "Can't connect to Mac" at the top. Tapping the grayed deck sends nothing; the text shakes and a
  separate "not sent" sound plays (K7). Retry: a wait starting at 0.5 s and doubling, up to
  3 s at most; if the host reappears in Bonjour it tries immediately.
- The remote keeps the Mac's address (IP and port) from its last authenticated connection only in memory;
  after a drop or on returning to the foreground it first tries this address with a 2 s connection timeout, and if that fails it
  switches to Bonjour (and to the address in 10 if there is one). This address goes through the same pinning and `hostID` check
  (security.md 4.1, T3); a wrong address is only a failed connection.
- The remote may keep the last layout and the icons in cache (only display data; action
  definitions never reach the remote).

## 9. Mixr local control API (DeckHost → Mixr)

Decision: Mixr manages audio; DeckHost does not set up a process tap for audio. The API is in the Mixr repo
under `Mixr/Control/` (Phase 4); this section is its final form. Every change in Mixr goes through
the controllers the menu uses, so the API does not open a second audio path.

### 9.1 Transport

- Unix domain socket: `~/Library/Application Support/Mixr/control.sock`. Folder permission `0700`,
  socket `0600`. No TCP or loopback port is opened.
- Mixr reads the connecting process's user ID with `getpeereid` (under it `LOCAL_PEERCRED`);
  if it is not its own uid, it closes the connection. DeckHost likewise connects only to a socket
  owned by its own user. Details: [security.md, section 8](security.md#8-mixr-local-api).
- Framing: one JSON object per line (JSON Lines), a line is at most 64 KiB; a longer line
  closes the connection. Mixr accepts at most 4 clients; a client that does not read (1 MiB of unsent
  data) is closed.
- If Mixr is not running, the socket does not exist; DeckHost shows Mixr keys as `enabled: false` with the "Mixr off"
  badge and retries every 5 s. Starting Mixr is a separate, explicit action.
- A second Mixr does not delete a live socket (if it can connect, it runs without the API); a dead
  socket left over from a crash is deleted and recreated; if the path holds a file that is not a socket, it is left alone.

### 9.2 Messages

Request: `{ "type", "id", "body" }`; `id` is a non-negative integer and is required. The reply carries the same
`type` and `re: id`. Error: `{ "type": "error", "re": id, "body": { "code" } }`. Events have
no `re`. The first message must be `hello`; if anything else comes first, Mixr replies `bad_message` and
closes. Malformed requests after `hello` do not close the connection.

```json
{"type":"hello","id":1,"body":{"api":{"min":1,"max":1},"client":"DeckHost/0.1.0"}}
{"type":"hello","re":1,"body":{"api":1,"server":"Mixr/0.1"}}
```

| Request | `body` | Reply `body` / note |
|---|---|---|
| `apps.list` | `{}` or absent | `{ "apps": [ { "appID", "name", "bundleID"?, "volume", "muted", "outputUID"? } ] }` Only apps currently playing audio (Mixr's `AudioAppMonitor` list). |
| `app.setVolume` | `{ "appID", "volume" }` | `{ "app" }`. `volume` is a number; Mixr clamps it to 0...1 with `AppVolume.clampedVolume`. |
| `app.setMuted` | `{ "appID", "muted": bool }` | `{ "app" }`. Absolute value instead of toggle: the result is the same even if sent again. |
| `app.setOutput` | `{ "appID", "outputUID": string \| null }` | `{ "app" }`. The key is required; `null` = system default. |
| `output.get` | `{}` or absent | `{ "output": { "name"?, "volume"?, "muted", "canSetVolume", "canMute" } }` |
| `output.setVolume` | `{ "volume" }` | `{ "output" }`. System output device volume, clamped to 0...1. |
| `output.setMuted` | `{ "muted": bool }` | `{ "output" }` |
| `devices.list` | `{}` or absent | `{ "devices": [ { "uid", "name" } ] }` |
| `input.get` | `{}` or absent | `{ "input": { "name"?, "muted", "canMute", "held" } }` The system input device (microphone). `held` = a push-to-talk hold is in progress. |
| `input.setMuted` | `{ "muted": bool, "holdSeconds"?, "holdID"? }` | `{ "input" }`. `holdSeconds` only with `muted: false`, 0 < h ≤ 10; if present it is a push-to-talk hold (below). `holdID` only with `holdSeconds`, a non-negative integer: the id of the press. |
| `subscribe` | `{ "topics": ["apps", "output", "devices", "input"] }` | `{ "topics" }`. An unknown topic is `bad_message`. Events arrive afterwards. |
| `spectrum.start` | `{ "appID", "leaseSeconds" }` | `{ "spectrum": { "appID", "bands", "lowHz", "highHz", "floorDB", "fps" } }`. 0 < `leaseSeconds` ≤ 10. Starts or renews this connection's lease on one playing app's spectrum (one app per connection; another `appID` replaces it). |
| `spectrum.stop` | `{}` or absent | `{}`. Ends this connection's lease. |

Events (Mixr → DeckHost, only for subscribed topics): `apps.changed { apps }`,
`output.changed { output }`, `devices.changed { devices }`, `input.changed { input }`. Mixr sends a
topic only when its content changes.

Spectrum (2026-12-16, the EQ page's spectrum, 7.5): while a connection holds a lease, Mixr sends it
`spectrum.frame { "appID", "levels": [48 integers 0...255] }` about 20 times a second: `floorDB` (-90)...0 dBFS per
band, bands spaced evenly in octaves over `lowHz`...`highHz` (20 Hz-20 kHz). Mixr reads the app with an unmuted
process tap (the app is still heard as before; Mixr plays nothing for it), a Hann window and a 4096-point FFT.
The lease ends when it is not renewed within `leaseSeconds`, on `spectrum.stop` or when the connection closes;
with no lease left the tap is removed. Like other taps it needs a playing app (`app_not_running`) and the audio
capture permission (`permission_denied`); `not_supported` if the tap cannot start. DeckHost asks with
`leaseSeconds: 4` and renews every 2 s; it drops a frame with another band count or a level outside 0...255. An
older Mixr answers `unknown_type`; DeckHost then stops asking until the page asks again.

Push-to-talk hold (`input.setMuted` + `holdSeconds`): Mixr unmutes the microphone and mutes it again if no new hold
arrives from the same client within `holdSeconds` (clamped to 0.5...10).
A hold remembers the device it started on: even if the default input changes it mutes that device. Whatever the
renewals, a hold lasts at most 60 s; after that the microphone is muted. The hold ends when the client connection
closes, when the Mac wakes from sleep, when the hold's device stops being the default input, or when an
`input.setMuted` without `holdSeconds` arrives (on close, on wake and on a device change the microphone is muted).

An ended hold is not reopened by late renewals of the same press, and the 60 s counter does not start over.
`holdID` names the press: for each new press the client picks a `holdID` greater than the earlier ones on that
connection, and sends the same one in renewals. Mixr keeps the largest `holdID` it has seen per connection; a
request with the open hold's `holdID` is a renewal, a larger `holdID` is a new press, and any other (an ended
press) opens nothing and returns the current `input` without an error. When a hold ends (wake, device change,
connection close or any absolute `input.setMuted`), every connection that held it up to then, except the one
that ended it with its own absolute request, is blocked for hold requests without `holdID`: they open nothing
until that connection itself sends an absolute `input.setMuted` (key release). So old clients that send no
`holdID` cannot reopen an ended hold with a renewal either. If the new press fails to unmute the microphone,
that press's renewals do not retry; the key must be pressed again. An absolute mute from an old client's own
connection cannot be told apart from a key release; only `holdID` protects that case. An old Mixr ignores the
unknown `holdID` field.

- `appID` is Mixr's `AudioApp.id` value (the bundle ID if known, otherwise `pid:<n>`).
  `appID` and `outputUID` are at most 512 bytes.
- Mixr can control only apps that are playing audio. For an `appID` not in the list,
  `error` (`app_not_running`) is returned; DeckHost shows the key as "Not playing".
- Error codes: `bad_message`, `unknown_type`, `app_not_running`, `device_not_found`,
  `permission_denied` (if Mixr has no audio capture permission), `not_supported` (the output device has no volume
  or mute control), `version_unsupported` (Mixr then closes).

### 9.3 State flow

When DeckHost connects it sends `hello`, then `subscribe` (three topics), `apps.list`, `output.get` and
`devices.list`. Then it probes with `input.get`; if a reply comes, it sends a second `subscribe` that also includes the `input` topic. If an old Mixr gives `unknown_type`, input actions become `enabled: false` with no badge,
and other actions are not affected. It processes incoming replies and events into its own copy of Mixr state, converts them into control states
and sends them to the remote as `state.patch` (only changed fields). So even if the volume is changed from the
Mixr menu, the iPad shows the same value. Mixr settings stay in its own `UserDefaults`;
DeckHost does not copy them.

| Action | State |
|---|---|
| All, Mixr off | `enabled: false`, badge "Mixr off" |
| `mixr.app.*`, app not playing | `enabled: false`, badge "Not playing" |
| `mixr.app.volume` | `value` = app volume; if muted, badge "Muted" |
| `mixr.app.mute`, `mixr.output.mute` | if muted, badge "Muted"; if the device has no mute control, `enabled: false` |
| `mixr.app.output` | if the selected device is not connected, `enabled: false` |
| `mixr.output.volume` | `value` = output volume; if the device has no volume control, `enabled: false` |
| `mixr.input.mute` | if muted, badge "Muted"; if there is no input device or no mute control, `enabled: false` |
| `mixr.input.talk` | badge "On" while a push-to-talk hold is in progress in Mixr and the microphone is on; `enabled: false` if there is none / no control or if `confirmOnMac` is set |

The missing macOS permission badge ("Permission needed") takes precedence over the Mixr badge.

### 9.4 From input to request

| Action | Key `down` | Fader (`begin`/`change`/`end`) | Rotary (`delta`) |
|---|---|---|---|
| `mixr.app.volume`, `mixr.output.volume` | if `step` is set, current + `step`, otherwise does nothing | the value itself | current + `delta` × `step` (0.02 if absent) |
| `mixr.app.mute`, `mixr.output.mute` | the opposite of the current (absolute `setMuted`) | - | - |
| `mixr.app.output` | `setOutput` | - | - |
| `mixr.input.mute` | the opposite of the current (absolute `input.setMuted`) | - | - |
| `mixr.input.talk` | held (below) | - | - |

The result is always clamped to 0...1. Key `up` does nothing. As soon as the host sends the volume request it
updates the value in its own copy (fast rotary steps accumulate); Mixr's reply or event
writes the real value. If Mixr rejects the request, the remote gets `action_failed`.

`mixr.input.talk` (push-to-talk): the key does not carry `tap`, `down` arrives immediately. As long as the key of this
action is held in any session, DeckHost sends `input.setMuted {muted: false,
holdSeconds: 3, holdID}` every 1 s. `holdID` goes up by one on the first press that arrives while no session
holds the key; presses from other sessions keep the same hold going. If the Mixr connection drops during a hold,
DeckHost does not renew that press even after it reconnects; the key must be pressed again for the microphone. When the key goes `up`/`cancel`, the session closes, or the configuration removes or
disables the key, or the key can no longer run for another reason (permission, VPN), it sends `input.setMuted
{muted: true}`. A push-to-talk key that has Mac confirmation (`confirmOnMac`) never runs (K8). If the connection or DeckHost goes away, Mixr mutes
itself within 3 s at most (K7).

## 10. Remote access (Phase 5)

The default is the local network only. When "Allow Access over VPN" is switched on in the Mac menu, the same protocol
works over a VPN such as Tailscale:

- Authentication does not depend on the network path (pinned certificate + device key), so the same flow
  works unchanged over VPN.
- Since Bonjour does not work on a VPN, the remote stores an address for the host that was entered by hand or learned during pairing
  (e.g. a Tailscale IP or MagicDNS name). The remote searches Bonjour first; if it
  finds nothing within 2 s, it connects to port 48590 of this address. The same order is followed on every retry.
- The pairing QR carries an optional `a=<address>` if the setting is on (the Mac's Tailscale address, IPv4
  first). `a` contains only letters, digits, `.`, `-`, `:`, is at most 253 bytes, and is ignored
  if invalid. The address only says where to look; the identity is determined by `fp`.
- No port forwarding, UPnP or cloud relay server is used. Which source addresses are
  accepted is in [security.md, section 9](security.md#9-remote-access-vpn).

## 11. Configuration file (outside this document, note)

The host configuration (pages, controls, actions) is JSON and carries a `schemaVersion`
field and migration steps from day one. This file is not part of the network protocol and is never
sent to the remote; only the layout and states derived from it are sent. Its schema is defined with
DeckCore in Phase 1.

## 12. DeckHome local API (DeckHost → DeckHome, Phase C)

DeckHome is the Mac Catalyst helper that accesses HomeKit (security.md 5.14). Transport and framing
are the same as the Mixr API (9.1, 9.2): socket `~/Library/Application Support/deckOS/home/control.sock`,
JSON Lines, `{ "type", "id", "body" }` request, reply carrying `re`, first message `hello`
(`{"api":{"min":1,"max":1},"client":"DeckHost/…"}` → `{"api":1,"server":"DeckHome/…"}`).

| Request | `body` | Reply `body` / note |
|---|---|---|
| `home.list` | `{}` | `{ "authorized": bool, "services": [ { "id", "accessory", "name", "room"?, "kind", "on"?, "brightness"?, "reachable" } ], "scenes": [ { "id", "name" } ] }`. The list is per service, not per accessory (a ceiling fan + light is two rows, a multi-outlet power strip is one row per outlet). `kind` is `light`, `outlet`, `switch` or `fan` (security.md 5.14 allow list); `on` is `PowerState` for light/outlet/switch and `Active` for fan (`PowerState` on an old fan service); `brightness` 0-100 only for lights. No other kind is ever listed. At most 256 services and 128 scenes; the excess is skipped. |
| `service.setOn` | `{ "id", "on": bool }` | `{ "service" }`. Absolute value (not toggle). |
| `service.setBrightness` | `{ "id", "brightness" }` | `{ "service" }`. Integer, DeckHome clamps to 0-100. |
| `scene.run` | `{ "id" }` | `{}`. A scene that touches a secure accessory is `not_allowed`. |
| `subscribe` | `{ "topics": ["home"] }` | Afterwards `home.changed { services, scenes }` events (only on change). |

- `id` is the UUID of the HomeKit service or scene (36 characters); `accessory`, `name` and `room` are at most 64
  characters, no control characters. DeckHost also checks these and `brightness` (0-100) itself,
  drops a row that does not comply, and does not trust DeckHome either.
- Only the primary home in the Home app is listed.
- Error codes: `bad_message`, `unknown_type`, `not_found`, `not_allowed` (outside the allow list),
  `unreachable` (the accessory is not responding), `not_authorized` (no Home permission), `version_unsupported`.
- State and input mapping:

| Action | State | Key `down` | Fader / rotary |
|---|---|---|---|
| All, DeckHome off | `enabled: false`, badge "Home off" | - | - |
| All, no Home permission | `enabled: false`, badge "Permission needed" | - | - |
| `home.toggle` | `active` = on; if unreachable `enabled: false`, badge "No response" | `service.setOn(!on)` | - |
| `home.brightness` | `value` = brightness/100, `active` = on | if `step` is set, current + `step`, otherwise does nothing (as in 9.4) | fader value; rotary current + `delta` × `step` (0.05 if absent) |
| `home.scene` | if the scene does not exist `enabled: false`, badge "Not found" | `scene.run` | - |

Name resolution (the name in the configuration → `id`) is on DeckHost: `accessory` matches the accessory name; if the accessory has
more than one suitable service, it is chosen with `service` (the service name, e.g. "Light"), otherwise the first suitable service is
used (the first light for `home.brightness`). If a name matches more than one accessory it is narrowed with `room`
(`"room": "Living Room"`), and if still more than one, the badge is "Not found". As soon as a brightness request
is sent the local copy is updated (as in 9.4); DeckHome's reply writes the real value.

## 13. Changelog

| Date | Version | Change |
|---|---|---|
| 2026-12-10 | 1 (draft) | First version. |
| 2026-12-16 | 1 (draft) | FL Studio Pads area (7.5) and the optional `velocity` of a pad's `down` (6.1). |
| 2026-12-10 | 1 (draft) | Signature format (raw `r ‖ s`) and transcript inputs clarified (security.md 4.2). The host sends `auth.challenge` right after `hello`, to an unpaired device too; a new `auth.challenge` follows `pair.accept`. |
| 2026-12-10 | 1 (draft) | Section 9 finalized with the Mixr PR: `output.get`, `unknown_type`, `not_supported`, full-list `apps.changed` instead of `app.changed`, state table and input mapping (9.3, 9.4). The host handles fader/rotary input (6.2-6.4) and sends Mixr state with `state.patch`. |
| 2026-12-10 | 1 | Phase 5: page switching rules (7.3), fixed port 48590 (2), remote access and QR `a` (10). No new messages. |
| 2026-12-10 | 1 | Phase 6: dynamic pages and menus (7.5); optional `ControlState.hidden` and `PageLayout.hidden`. No new messages. |
| 2026-12-10 | 1 | Dashboard tiles (7.6): optional `ControlState.subtitle`. No new messages. |
| 2026-12-10 | 1 | Dashboard: `claude.tokenRate` tile and optional `ControlState.series` (7.6). No new messages. |
| 2026-12-10 | 1 | Dashboard: pace on limit tiles; optional `ControlState.mark` and `note` (7.6). No new messages. |
| 2026-12-10 | 1 | Dashboard: `claude.sessionList` tile and optional `ControlState.rows` (7.6). No new messages. |
| 2026-12-10 | 1 | Claude Code permission prompts (7.7): `prompt.show`, `prompt.clear`, `prompt.answer`; capability `claudePrompt.v1`. Optional messages, major version does not change. |
| 2026-12-10 | 1 | Dashboard: `media.nowPlaying` tile, optional `ControlState.media` (7.6) and `input.part` (6.1). No new messages. |
| 2026-12-10 | 1 | Dashboard: `weather` tile, optional `ControlState.weather` (7.6). No new messages. |
| 2026-12-10 | 1 | Dashboard: `mac.cpu`, `mac.gpu`, `mac.memory`, `mac.network` tiles and optional `ControlState.tint` (7.6). No new messages. |
| 2026-12-10 | 1 | Dashboard: `calendar.next` tile and optional `ControlState.calendar` (7.6). No new messages. |
| 2026-12-10 | 1 | Automatic page and return to the first page when idle (7.3): the host may send `page.show` itself. No new messages. |
| 2026-12-10 | 1 | Swiping and page dots (7.3): `page.request`; capability `pageRequest.v1`. Optional message, major version does not change. |
| 2026-12-11 | 1 | The circle of symbol icons is filled with the table's color (7.4). Messages and fields do not change. |
| 2026-12-11 | 1 | Dashboard: `clock` and `mac.topApps` tiles, optional `ControlState.clock`, `raise`, `bars`, `TileRow.info` and `ControlLayout.stack` in the layout (7.6). No new messages. |
| 2026-12-11 | 1 | Swiping over a key: optional `ControlLayout.tap` (6.1 "Tap", 7.1). No new messages. |
| 2026-12-11 | 1 | Phase C: optional `ControlState.active`, `push` tile (7.6); DeckHome local API (12). OBS, MIDI and OSC work only on the Mac, no remote message is added. |
| 2026-12-11 | 1 | Dashboard: `codex.fiveHour` and `codex.sevenDay` tiles (7.6, security.md 5.15). No new messages or fields. |
| 2026-12-11 | 1 | Page pinning (7.3 "Pinning"): optional `pin` in `page.request`; capability `pagePin.v1`. No new messages. |
| 2026-12-11 | 1 | `claude.reply` and `claude.target` actions (security.md 5.16): a fixed reply to Claude with a normal `input`; the key's `subtitle` is the target folder, `note` the queue warning, `enabled: false` if there is no target; state is the same for all connections. No new messages. |
| 2026-12-11 | 1 | Dashboard: `claude.offMac` tile; Claude limits with `claude -p /usage` when there is no session (7.6, security.md 5.17). No new messages or fields. |
| 2026-12-11 | 1 | Mixr API: `input.get`, `input.setMuted` (`holdSeconds` hold), `input` topic (9.2); actions `mixr.input.mute`, `mixr.input.talk` (9.3, 9.4). No remote message is added. |
| 2026-12-11 | 1 | Fast drop detection and reconnecting: the remote pings at 3 s, dead at 10 s, probe on press (5.3); briefly becoming inactive does not close the connection, wait cap 3 s, last address first (8). No new messages. |
| 2026-12-11 | 1 | iPhone remote: portrait reflow into four columns (7.1 "Compact remotes"). No new messages or fields. |
| 2026-12-11 | 1 | iPhone portrait drawn as a Home Screen-like column; keys there classify touches (7.1 "Compact remotes"). No new messages or fields. |
| 2026-12-11 | 1 | Mixr API: optional `holdID` (press id) on `input.setMuted`; an ended hold is not reopened by old renewals, the 60 s counter does not reset; an input device change ends the hold (9.2, 9.4). Compatible with old clients and old Mixr. |
| 2026-12-11 | 1 | Layout variants (7.1): optional `ControlLayout.variants`, the page's own iPad portrait, iPhone portrait and iPhone landscape layouts. No new messages. |
| 2026-12-11 | 1 | Apps and Audio pages have no "‹ Back" key (7.5): Apps has 14 app slots, the Audio system output fader spans rows 0 to the second-last row. Menus keep "‹ Back". No new messages or fields; a remote without page dots or swipe (before `page.request`) leaves these pages only with a config page key elsewhere, so update the iPad app. |
| 2026-12-11 | 1 | Apps and Audio slots compact (7.5): when an app leaves, the later apps move up in order and empty slots stay at the end (before: the slot stayed empty). Host only; no new messages or fields. |
| 2026-12-12 | 1 | Dashboard: `claude.rings` tile and optional `ControlState.rings` (7.6). Remotes may draw the app and audio menus as a sheet (7.5). No new messages. |
| 2026-12-12 | 1 | iPhone portrait Dock row (7.1 "Layout variants"): on the first page, the Dock keys a layout hides are drawn in its bottom row with the others. Remote only; no new messages or fields. |
| 2026-12-12 | 1 | Remotes may draw the Audio page as a card per app (7.5): volume, mute and output of one app together. Remote only; no new messages or fields. |
| 2026-12-12 | 1 | Typed text to Claude (7.8, security.md 5.16 "Typed text"): capability `claudeCompose.v1`, new messages `claude.compose` (remote → host) and `claude.composeResult`, optional `ControlState.compose`, action `claude.compose`. |
| 2026-12-12 | 1 | `claude.newSession` action (security.md 5.18): a normal `input` opens a new Claude Code session on the Mac; the key's `subtitle` is "in <folder>", `note` the confirmation hint; state is the same for all connections. No new messages or fields. |
| 2026-12-12 | 1 | Dashboard: Codex page tiles `codex.rings`, `codex.sessionList`, `codex.tokenRate`, `codex.today` (7.6, security.md 5.15). No new messages or fields. |
| 2026-12-12 | 1 | Chat view (7.9, security.md 5.16 "Chat view"): capability `claudeChat.v1`, new host → remote message `claude.chat`. |
| 2026-12-12 | 1 | Page themes (7.6): remotes draw the `claude` and `codex` pages in their own colours. Remote only; no new messages or fields. |
| 2026-12-12 | 1 | Write from a session (7.8 "From a session"): capability `claudeSession.v1`, new remote → host message `claude.select`, optional `TileRowInfo.channel`, `claude.compose` without `controlID` but with `channelID`. |
| 2026-12-12 | 1 | Tabs (7.3): the remote shows the `claude` and `codex` pages as one "AI" tab with a switch; swipes move by tab with `page.request { "pageID" }`. Remote only; no new messages or fields. |
| 2026-12-12 | 1 | Dashboard: `home.needsYou` tile, optional `TileRow.tool`, row status `done` (7.6). No new messages. |
| 2026-12-12 | 1 | Tabs (7.3): Audio (`audio`, `muzik`) and Deck (`main`, `apps`) tabs with a switch, like AI. Remote only; no new messages or fields. |
| 2026-12-12 | 1 | Dynamic pages (7.5): without Mixr the audio page is left out of the layout and `mixr.*` controls are sent `hidden`. No new messages or fields. |
| 2026-12-12 | 1 | Tabs (7.3): the iPhone shows an icon-only tab bar instead of page dots, with a "Needs You" badge; pages slide by tab order. Remote only; no new messages or fields. |
| 2026-12-12 | 1 | Tabs (7.3): an iPhone held sideways shows the tab icons in the title bar. Remote only; no new messages or fields. |
| 2026-12-12 | 1 | FL Studio Mixer page (7.5) and App tab (7.3): optional `ControlState.levels`, `ControlState.color` and `PageLayout.app`, state `deckos.appTab`. No new messages. An old remote draws the page as an overlapping grid: update the iPad app. |
| 2026-12-12 | 1 | Page themes (7.6): optional `ControlState.theme` ("claude", "codex") on `claude.rings` and `codex.rings`, so Home's rings use the AI's colours. Older remotes ignore it. |
| 2026-12-12 | 1 | Ableton Live Mixer page (7.5): dynamic kind `ableton`, controls `deckos.ableton.*`, shown in the App tab. No new messages or fields. An old remote draws the page as an overlapping grid: update the iPad app. |
| 2026-12-12 | 1 | Ableton Live session view (7.5): `deckos.ableton.clip.N.R`, `scene.R`, `N.stop`, `stopAll`, `scenes.up/down`. No new messages or fields; an old remote leaves them out. |
| 2026-12-13 | 1 | Ableton Live detail window (7.5): `deckos.ableton.detail.volume`, `.pan`, `.send.N`, `.device.N`. No new messages or fields. |
| 2026-12-13 | 1 | Logic Pro Mixer page (7.5): dynamic kind `logic`, controls `deckos.logic.*`, shown in the App tab. No new messages or fields. An old remote draws the page as an overlapping grid: update the iPad app. |
| 2026-12-13 | 1 | Dashboard: `antigravity.rings` tile (7.6, security.md 5.21) and `ControlState.theme` `"antigravity"`. No new messages or fields; older remotes ignore `theme` and draw `subtitle`/`value`. |
| 2026-12-13 | 1 | Final Cut Pro (7.5): dynamic kind `finalCut`, controls `deckos.finalCut.*` in the App tab. No new messages or fields. |
| 2026-12-16 | 1 | FL Studio EQ spectrum (7.5, 9.2): the remote holds `deckos.flStudio.plugin.eq` while the curve shows; its state gets `levels` (48 bands). Mixr `spectrum.start`/`spectrum.stop`, event `spectrum.frame`. No new remote messages; an old remote ignores `levels`. |
