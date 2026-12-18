# deckOS security design (v1 draft)

Status: Phase 0 design document. Message formats are in [protocol.md](protocol.md). This document
defines the threat model, pairing, authentication and the limits of triggering actions from the
network. If the two documents conflict, this document wins.

In deckOS, a message from the local network can open an app on the Mac, send a shortcut key and
run scripts the user defined. If pairing is weak, this means anyone on the local network can run
commands on the Mac. So the rules below are not "nice to have". They are the acceptance criteria
of the app.

## 1. Assets

| Asset | Where | Why it matters |
|---|---|---|
| Authority to run actions on the Mac | DeckHost | If taken over, code runs on behalf of the user. |
| Host TLS private key | Mac Keychain | If stolen, the host can be impersonated. |
| Device private key | iPad Secure Enclave | If stolen, an attacker connects as a paired device. |
| Paired device list | Mac, Application Support | If changed, a foreign device is added. |
| Configuration (action definitions, scripts) | Mac, Application Support | If changed, arbitrary commands get bound to keys. |
| Pairing secret | Mac screen, QR | If captured within 120 s, an attempt is made to add a device. |

## 2. Threat model

### Attackers

| # | Attacker / situation | What it can do | Countermeasure |
|---|---|---|---|
| T1 | Any device on the same local network | Connects straight to the host port, sends messages | Authentication with the device key (section 4.3); only handshake messages before authentication (K6) |
| T2 | Man-in-the-middle on the network (ARP/DNS spoofing, fake Wi-Fi) | Tries to read or change traffic | TLS 1.3 and pinning to the fingerprint in the QR (section 4.1) |
| T3 | Fake Bonjour advertisement | Redirects the iPad to its own server | Pinning; even if `hid` matches, the connection is dropped when the fingerprint does not match. The iPad keeps retrying (after 3 failed attempts it only shows a re-pairing hint, section 4.1 migration) |
| T4 | Person who photographs the QR | Tries to pair their own device | Single-use secret valid for 120 s; approval on screen on the Mac and the same verification code on both screens (section 4.2) |
| T5 | Lost or stolen iPad | Connects as a paired device | Device revocation from the Mac (section 4.4); the iPad can only press defined keys (K1); if marked on the Mac, it can answer Claude Code permission prompts (section 5.5) and send Claude the fixed replies defined on the Mac (section 5.16); if also marked "Can Type to Claude", it can type text to Claude, only after Face ID or the device passcode (5.16 "Typed text") |
| T6 | Replay of recorded traffic | Sends an old "press" message again | TLS; per-connection random challenge and TLS channel binding (section 4.3) |
| T7 | Malicious or broken remote client | Sends unexpected values, unknown controls, floods | Limits, value clamping, rejecting unknown input (K1, section 7) |
| T8 | Shared malicious configuration file | When imported, binds commands to keys or instructions to Claude | Imported script and `claude.reply` actions come disabled (K4); no invisible characters in reply text (section 5.16) |
| T9 | Another user account on the Mac | Connects to the Mixr socket | Socket permissions and uid check (section 8) |
| T10 | Delayed packets, dropped connection | An old press runs late or a key stays held | Delivery without queuing, and `cancel` on disconnect (K7) |
| T11 | Denial of service (connection or message flood) | Keeps the host busy | Connection, size, rate and time limits (section 7) |
| T12 | A web page running on the Mac or another user's process (Phase C) | Pushes a fake value to `127.0.0.1:4318`; while OBS is off, holds 4455 and captures the challenge response for the OBS password; connects to the DeckHome socket and tries to change home accessories | Push token and `Host` check (5.11); the response is only a salted digest of the password, the offline guessing risk is accepted, a strong password is recommended (5.12); socket permissions, uid and signature check, no safety-critical accessories (5.14) |

### Out of scope

- Malware running on the Mac under the same user account: it can already do everything DeckHost
  can do. Still, the configuration and device list files are `0600`.
- Root on the Mac, or physical access to an unlocked Mac.
- Bugs in the operating system, Network.framework, CryptoKit or Secure Enclave.
- A person who picks up an unlocked iPad: they can press defined keys and, if the device is
  marked, answer open Claude Code permission prompts and send Claude a fixed reply (limited by
  revocation in T5; optional confirmation on the Mac K8; sections 5.5, 5.16). Typing free text to
  Claude also needs Face ID or the device passcode on each send (5.16 "Typed text").

## 3. Rules

These rules are checked in code and in review. Rule numbers are cited in PRs and tests.

### K1. The remote only sends input

The complete list of messages allowed in the remote → host direction:

- Before authentication: `hello`, `pair.request`, `auth.response`, `ping`, `pong`.
- After authentication: `input` (`controlID`, input type, numeric value), `icon.request`
  (icon hashes), `resync` (last revision), `prompt.answer` (`promptID`, boolean), `claude.compose`
  (`controlID` or none, text; only with `claudeCompose.v1`, section 5.16 "Typed text"),
  `claude.select` (a host-given channel id; only with `claudeSession.v1`, 5.16 "From a session"),
  `page.request`
  (`next`/`previous`, a non-hidden `pageID` given by the host, or a `pin` boolean to pin the page),
  `ping`, `pong`.

The only message that triggers an action is `input`. There are two exceptions. `prompt.answer`
(section 5.5) says yes or no to a single-use Claude Code permission prompt that is open on the
Mac at that moment and was generated by the host; it does not carry the command, tool or rule and
cannot change them. `claude.compose` (section 5.16 "Typed text", Efe's decision 2026-12-12) carries
text that a marked device typed, and the host passes it only to the Claude Code session shown as the
target, as the user's next message; DeckHost never runs it, never puts it into a command, script,
path or URL, and Claude still asks its own permissions (5.5). Apart from that text there is no
message that carries command text, a script, a file path, a URL, an app name or an action
definition, and none will be added. `page.request` is not an action: it only
asks to change the page shown by that connection and runs nothing on the Mac; the host decides
which page is shown, and it does not lead to menu (hidden) pages (protocol.md 7.3). `pin` only
stops or restarts the host moving that connection by itself (Automatic Pages, return on idle); it
does not choose a page, carry a rule or change rules (K2). Every change that adds to this list
also updates this document. The host rejects an unknown `controlID`, input that does not match the
type, and a value that is out of range or not a number.

Per-screen layouts (protocol.md 7.1 "Layout variants") only tell the remote where to draw: they are
set in the Mac's `config.json`, the remote cannot send or change one, and a control hidden in one
layout is still on the page, so hiding is not a way to turn a key off.

On dynamic pages too (section 5.1), the remote only sends a slot id generated by the host
(`deckos.apps.3`). The host resolves from its own list which app, display or audio device is
meant; pid, bundle ID, app name or device UID never come from the remote.

### K2. Actions are defined only on the Mac

Action definitions live only in the configuration on the Mac and change only through the UI or the
file on the Mac. In v1 there is no message that changes the configuration over the network. If
editing from the iPad is wanted later, it needs a separate design and security review; it is not
added without updating this document.

### K3. Data from the network does not enter a command

- Shell actions run with `Process`, with a fixed `executableURL` and a fixed argument list. If the
  user defines a one-line shell command on the Mac, it can run with `/bin/sh -c`, but no value
  from the network (fader value, rotary step, device name) is added to this text, and there is no
  template substitution.
- AppleScript actions follow the same rule: the script text is on the Mac and takes no value from
  the network.
- Actions that take a value (such as volume) are only typed built-in actions. The value goes to
  the relevant API as a number (the Mixr API, system volume). It is never converted to text and
  appended to a command.

### K4. Script actions are opened explicitly

- The global "Allow script actions" setting (shell and AppleScript) is off by default; a warning
  is shown on the Mac when it is turned on.
- Shell and AppleScript actions in an imported configuration, and fixed replies to Claude
  (`claude.reply`, section 5.16), come disabled. They are shown on the Mac as a list with their
  full text, and the user turns on each one individually. Importing means running code. Giving
  Claude instructions is the same.

### K5. No privilege escalation

DeckHost runs as the logged-in user. There is no helper running as root (privileged helper),
`sudo`, launchd daemon or SUID binary. If one is ever needed, it gets a separate design and extra
review under CLAUDE.md "Risky areas".

### K6. Narrow surface before authentication

Before `auth.ok`, the host accepts only the pre-authentication messages in K1 and closes the
connection on any other message. At this stage the frame limit is 8 KiB. The time limit is 10 s
after connecting. For a connection that sends a valid `pair.request` while pairing mode is open,
the time limit is at most 90 s after `pair.request` arrives, so that it covers waiting for
approval on the Mac.

### K7. Delivery without queuing and no stuck keys

The remote does not accumulate input while there is no connection, and does not send old presses
when it reconnects. If the connection drops while a key is held, the host applies `cancel` for that
key. Finishing events (`up`, `cancel`, fader `end`) are dropped neither by the rate limit nor by
the layout revision check. If a layout change deletes a held control, the host applies
`cancel`/`end` to it (protocol.md 6.4). The same happens when the host closes the connection
(heartbeat timeout, device removal, protocol violation, malformed or oversized frame): held keys
are released before closing, and a held MIDI note gets note-off (5.13). Closing goes through a
single path and a repeated close does nothing. If another connection still holds the same key, its
note is not closed.

### K8. Action limits

- A script action runs for at most 30 s, then it is terminated. A new press that arrives while the
  same action is running is ignored. At most 4 script actions run at the same time.
- Script output (stdout/stderr) is not sent to the remote; the remote only sees the
  success/failure status. The output may be written to the log on the Mac.
- Any action can have an "Ask for confirmation on Mac" option. When it is on, the action runs
  after the notification on the Mac is approved. It is off by default. It is on by default only
  for irreversible system actions: shut down, restart, log out, quit all apps (decision
  2026-12-10). Script actions are already locked separately by K4.
- Confirmation exists only on keys. Faders and rotaries send values while moving; a prompt is not
  opened for every value. So a fader/rotary configuration that carries `confirmOnMac` is not
  loaded, such a control never runs (even if it was built in code), and DeckHost's runner checks
  the same condition.

## 4. Pairing and authentication

### 4.1 Host identity and pinning

- On first launch the host generates a P-256 key and a self-signed X.509 certificate (valid for 10
  years). The private key is stored in the Keychain as non-synchronizable. The target is the data
  protection Keychain (`kSecUseDataProtectionKeychain`) with
  `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`. This requires an app signed with a team
  identity and approved by a provisioning profile with the `keychain-access-groups` entitlement
  (`<team>.com.efegunay.deckos.host`, project.yml): the Developer ID install
  (`scripts/install-host.sh`) and Xcode Run with the same team. The key is tied to this access
  group, not to the signature; every build of the same team finds the same key, so the iPad's
  pinning does not break across updates. A build without the entitlement (unsigned, ad-hoc) gets
  `errSecMissingEntitlement` and falls back to the file-based login Keychain: there
  `kSecAttrAccessible` has no effect, and the only protection is the item's access list (DeckHost
  only). This fallback path is for local development only (section 14).
- Migration (section 14, decision 2026-12-11): the old key in the login Keychain is not migrated.
  The first Developer ID install that moves to the data protection Keychain generates a new key
  there; the paired iPad pairs again once. If the iPad sees a certificate other than the pinned
  fingerprint in 3 handshakes in a row, it says in the status line to re-pair with "Forget This
  Mac", but it does not stop trying (so a fake Bonjour advertisement cannot stop the connection
  permanently, T3). There is no automatic trust: the new key is trusted only through the QR shown
  on the Mac. The old key is not deleted: no label search and delete is done in the login Keychain
  (lesson of section 4.1); the user can delete it in Keychain Access if they want.
- On every launch the host signs a test message with the private key and verifies it with the key
  in the certificate. If the private key is not found or does not match the certificate, the
  identity is deleted and regenerated (TLS has never worked with such an identity, so there is no
  pinning to break). A locked or inaccessible Keychain and denied access are only shown in the
  menu; the key is not deleted.
- `fingerprint` = SHA-256 of the certificate's SubjectPublicKeyInfo.
- The remote verifies only this fingerprint, with `sec_protocol_options_set_verify_block`: the
  chain and hostname are not used, and if the fingerprint does not match, the connection is dropped
  immediately. The pinned fingerprint is stored in the Keychain on the remote.
- "Reset Identity" on the Mac generates a new `hostID` and a new key; all paired devices are
  deleted and must pair again.

### 4.2 Pairing

1. The user chooses "Pair Device…" on the Mac. The host enters pairing mode: it generates a 120 s,
   single-use, 32-byte random secret `s`. While the mode is not open, `pair.*` messages are
   rejected with `pairing_closed`.
2. The Mac screen shows a QR:
   `deckos://pair?v=1&hid=<hostID>&fp=<fingerprint>&s=<s, base64url>&exp=<unix seconds>&n=<host name>`
   (an optional `a=<address>` for remote access later). The secret is visible only on screen; it is
   not written to the log, the clipboard or a file. There is no manually typed short PIN in v1:
   because it does not carry the fingerprint, it is open to a man-in-the-middle.
3. The iPad reads the QR, generates a device key in the Secure Enclave (P-256, non-exportable,
   `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`) and looks up `hid` in Bonjour. It sets up a
   TLS connection pinned to the fingerprint and sends `hello`.
4. The remote gets a channel binding value from the TLS exporter:
   `cb = TLS-Exporter(label "EXPORTER-deckos-v1", no context, 32 bytes)`
   (Network.framework: `sec_protocol_metadata_create_secret`).
5. The remote sends `pair.request`:
   ```json
   { "type": "pair.request", "id": 2, "body": {
     "hostID": "…", "deviceName": "Efe's iPad",
     "publicKey": "<X9.63 uncompressed, base64url>",
     "proof": "<HMAC-SHA256(s, T_pair), base64url>",
     "signature": "<ECDSA-P256-SHA256(device key, T_pair), base64url>" } }
   ```
   `T_pair = enc("deckos-pair-v1") ‖ enc(hostID) ‖ enc(publicKey) ‖ enc(cb)`; `enc(x)` = 4-byte
   big-endian length + the bytes of `x`. Labels and `hostID` enter as UTF-8 text; `publicKey`
   (X9.63, 65 bytes), `nonce` and `cb` enter as raw bytes, not base64url. All signatures
   (`pair.request`, `auth.response`) are in the raw `r ‖ s` form of ECDSA-P256-SHA256 (64 bytes,
   not DER), then base64url (without padding). This encoding is a single function in DeckCore
   (`Transcript`) and is tested with test vectors.
6. The host compares `proof` in constant time and verifies the signature. If it is wrong, it
   returns `pairing_rejected` and closes the connection. 3 wrong `proof`s from the same source
   address block that address until the end of pairing mode; 10 wrong `proof`s in total invalidate
   the secret and close the mode (the 256-bit secret cannot be guessed anyway; the limit prevents
   the secret from being tried forever). Someone who uses many source addresses can still close
   the mode; this is a known trade-off, the user restarts pairing, and the attempts are visible in
   the log. The host handles only one valid `pair.request` at a time; others that arrive while
   waiting for approval on the Mac get `busy`.
7. The host asks for approval on the Mac screen: the device name and a 6-digit verification code
   derived from `cb` (first 4 bytes of `HMAC-SHA256(cb, "deckos-sas-v1")` mod 10^6). The iPad
   shows the same code. If the codes are the same, the user presses "Add" on the Mac. If approval
   does not come within 60 s, the request is rejected.
8. When approved, the host writes the device record (`deviceID` = SHA-256 of the public key, name,
   public key, pairing date, last seen), deletes the secret, closes the mode and sends
   `pair.accept { deviceID }`. On the same connection, authentication in 4.3 starts right away.

### 4.3 Authentication on every connection

1. The host sends `auth.challenge { "nonce": "<32 random bytes, base64url>" }`.
2. The remote returns `auth.response { "deviceID": "…", "signature": "…" }`;
   the signature is ECDSA-P256-SHA256 over `T_auth = enc("deckos-auth-v1") ‖ enc(hostID) ‖
   enc(nonce) ‖ enc(cb)`.
3. The host finds the device, verifies that it is not revoked and verifies the signature, then
   sends `auth.ok`. For an unknown device and for a wrong signature the same error (`auth_failed`)
   is returned and the connection closes; it does not say which one was wrong.
4. After 5 failed verifications from the same source address in 1 minute, that address is rejected
   for 1 minute.

Because `cb` is different in every TLS session, a signature cannot be reused on another
connection; `nonce` prevents replay within the same session.

### 4.4 Revocation

- The "Devices" list on the Mac shows each device's name, pairing date and last seen. "Remove"
  deletes the record and immediately closes that device's open connections.
- On the iPad, "Forget This Mac" deletes the pinned fingerprint and the device key.
- The device key is not carried from a backup to another iPad (`ThisDeviceOnly`); a new iPad pairs
  again.

## 5. Triggering actions from the network

Trigger chain: authenticated connection → `input` → the host finds the `controlID` in its own
configuration → runs it according to the action type. Rules K1-K8 limit every link of this chain.
By action type:

| Action | What is used from the network | Extra rule |
|---|---|---|
| Open app, open URL | Only "pressed" | The target is in the configuration on the Mac |
| Shortcut key | Only "pressed" | Needs Accessibility permission; an optional target app (bundle ID from the configuration on the Mac) that is not running is only opened (no keys); a running one is brought to the front first, and the keys are sent only once it is frontmost (at most 3 s, otherwise not sent) |
| Apple Shortcuts | Only "pressed" | `/usr/bin/shortcuts run <name>`, the name is on the Mac; through argv, no shell |
| Media keys, system volume | Press or a 0...1 number | Value is clamped; sending a media key event needs Accessibility permission |
| Mixr (app volume, mute, output) | Press or a 0...1 number | Section 8; the value is clamped in Mixr too |
| Shell, AppleScript | Only "pressed" | K3, K4, K8; off by default |
| Page/folder | Only "pressed" | Only changes the view |
| Open app, choosing a display (`display`) | Only "pressed" | The display name is in the configuration on the Mac; moving a window needs Accessibility permission; if the display is not connected, it only opens |
| Dynamic: bring app to front, move to display, quit | Only "pressed" (slot id) | Section 5.1 |
| Dynamic: play/pause (Music, Spotify) | Only "pressed" | Fixed AppleScript text, apps on the allow list; Automation permission (K3) |
| Dynamic: app volume, mute, output device | Press or a 0...1 number | Through Mixr (section 8); `appID` and `outputUID` come from Mixr's own list |
| OBS (scene, record, stream, virtual camera, input mute) | Only "pressed" | Section 5.12; scene/input name is on the Mac, `127.0.0.1` only |
| MIDI note/CC, OSC message | Press or a 0...1 number | Section 5.13; the number is converted to 0-127 or to `f`, it does not enter text; the OSC target is a local address only |
| HomeKit (on/off, brightness, scene) | Press or a 0...1 number | Section 5.14; through DeckHome, except locks/garage/security |
| Fixed reply to Claude (`claude.reply`, `claude.target`) | Only "pressed" | Section 5.16; text is on the Mac, the host chooses the target session (`claude.select` from a session's detail only picks a host-given id, 5.16 "From a session"), `settings.claudeReplies`, marked device, off over VPN, off on import; the sent text also appears in the chat view of devices that may see it (5.16) |

### 5.1 Dynamic pages (Phase 6)

- Lists are built only on the Mac: open apps from `NSWorkspace` (only `regular` apps shown in the
  Dock), displays from `NSScreen`, apps and devices playing audio from Mixr's API.
- The menu target is bound at the moment of the press (protocol.md 7.5): "Quit" and "move" go only
  to the app that was in the slot when the menu was opened. Before the action, the host checks that
  the pid is still running and carries the same bundle ID (the pid may have been reused); if it
  does not match, `action_failed`.
- "Quit" is a normal quit (`NSRunningApplication.terminate`): the app asks its own question about
  unsaved work. There is no force quit (`forceTerminate`, `kill`). Finder appears in the list but
  "Quit" is disabled for it. Two taps are needed (slot, then "Quit"); "Ask for confirmation on Mac"
  is off by default, because the action is reversible (the app is reopened) and the app's own
  question covers the risk of loss (K8).
- Window moving uses the Accessibility API (`AXUIElement` position and size) and applies only to
  the standard, non-minimized windows of the target app; full-screen windows are not moved. If the
  permission is missing, the display keys are disabled with a "Permission needed" badge.
  Accessibility calls wait for the target app's answer; so that a frozen app does not freeze the
  main queue, that is all keys, moving runs on a single background queue: each item waits at most
  0.5 s (`AXUIElementSetMessagingTimeout`), a move takes at most 2 s, and a move that arrives while
  another is running does not queue; it gets `action_failed` (K8).
- Play/pause works only for apps on the allow list (Music `com.apple.Music`, Spotify
  `com.spotify.client`), with the fixed text `tell application id "<bundle ID>" to playpause`. The
  text is a constant in DeckCore; no value from the network enters it (K3). For apps such as
  browsers and GeForce NOW there is no reliable general API, so only volume and mute are offered.
- The new data going to the iPad is display data only: app names, display names, audio device
  names. It is also sent over VPN; it is not considered secret, but this document records it
  explicitly.
- All of these actions are typed built-in actions; they also work over VPN (section 9).

### 5.2 Dashboard tiles and Claude Code data

Dashboard tiles (protocol.md 7.6) carry data to the iPad in a new direction: display data from the
Mac to the iPad. There is no new message from the remote to the Mac (K1); tapping a tile is a
normal `input`.

- Claude Code data comes from Claude Code's documented status line interface. The DeckHost setup
  window's "Claude Code" step (also "Set Up…" on the "Claude Code Bridge" row in Settings → Claude) shows the
  change to `~/.claude/settings.json` as a diff. Only when the user presses "Add to settings.json"
  does DeckHost write the script `~/Library/Application Support/deckOS/bin/deckos-claude-bridge`
  (0700) and the settings, with the same rules as `scripts/claude-settings.py` below (DeckCore
  `ClaudeSettings`, tested against that script's output): a 0600 backup first, never over an older
  backup; only if the file still has the text that was shown; at most 1 MiB, UTF-8, a regular file
  (a symlink is followed and kept); the file's mode kept; written through a temporary file and
  `rename`. Nothing from the network reaches this step (K1): it runs only from the Mac's own window.
  "Copy Settings Instead" writes the script and copies the settings to the clipboard for the user to
  add by hand.
- `scripts/setup.sh` may add it instead, only after the user agrees: `DeckHost
  --install-claude-bridge` writes the same scripts and prints the same settings (it opens no menu
  and listens on nothing), and `scripts/claude-settings.py` shows the change as a diff, asks y/N on
  the terminal, writes a backup first and adds only entries whose commands are under
  `deckOS/bin/`. Settings it does not own (the user's `env` values, hooks, other keys) are never
  changed; a user's own status line command is kept as the bridge's argument.
- The script writes the JSON that Claude Code gives on stdin, without interpreting it, at most 64
  KiB, to `~/Library/Application Support/deckOS/claude/<session>.json` (0600, folder 0700). The
  file name is only letters, digits and `-`; any other value becomes `unknown`, and it cannot write
  outside the folder. If the user has their own status line command, it is given to the script as
  an argument and runs with the same input; this is a command in the user's own settings, not a
  value from the network (K3).
- These files are untrusted input: another process on the Mac can write them too. DeckHost reads
  the newest 32 files, without reading them if older than 8 days, with a 64 KiB limit per file.
  `ClaudeStatusSample` takes only limit percentages and reset times, estimated cost, context
  percentage and model name (at most 32 printable characters); a value of the wrong type, a
  non-finite value or an out-of-range value is dropped or clamped. A fake file only corrupts the
  number on screen; it triggers no action.
- From the status line files, the working folder, `transcript_path` and project name are not even
  taken into DeckCore and do not go to the iPad (for the folder name in the session list see 5.4).
  The session id is used only from the file name and only on the Mac, to match it with hook events
  for the session detail (5.4); it does not go to the iPad. The conversation text (JSONL records)
  is never read.
- Tile data also goes over VPN; Claude usage percentages and connection type are not considered
  secret, but this document records it explicitly. When personal tiles such as the calendar are
  added, the VPN rule is set separately.

### 5.3 Claude Code token measurements (local OTLP receiver)

The tokens/min tile uses Claude Code's documented OpenTelemetry output. For this, DeckHost opens a
second, separate listener; it has nothing to do with deckOS's network listener (section 7).

- The listener binds only to `127.0.0.1:4318` (TCP, no TLS). No other machine, iPad or VPN can
  reach it. If the port is taken, it does not open and the panel says so; the rest of deckOS is not
  affected.
- Only `POST /v1/metrics` (and `POST /v1/claude/hooks` for the session list, see 5.4; and
  `POST /v1/push/<name>` with a token for pushed values, see 5.11), `Content-Type:
  application/json`, with `Content-Length`, is accepted. The header is limited to 8 KiB and the
  body to 1 MiB; a chunked or compressed body, or any other path or method, is rejected. If the
  `Host` header is not `127.0.0.1:4318` or `localhost:4318`, 421 is returned (DNS rebinding: a web
  page that resolves to 127.0.0.1 sends its own name). At most 16 connections at the same time,
  each closes after 10 s; the connection closes after every response.
- From the body, only `claude_code.token.usage` data points are taken (at most 512 per export):
  the type (`input`, `output`, `cacheRead`, `cacheCreation`) and a number in the range 0-10⁹. The
  session id and model are kept only on the Mac, in memory, only to separate cumulative series (at
  most 256 series; when full, those not seen for 10 minutes are deleted); only totals and 0-1 graph
  values go to the iPad.
- For the session detail (5.4), DeckHost also keeps three cumulative totals per session (input +
  cache write, cache read, output; each at most 10¹²). They are kept only for sessions in the
  session list (`ClaudeSessionTracker`, at most 32) and are deleted with the session; they are
  independent of the 10-minute window and the 256-series limit. For cumulative series, it also
  keeps the last value of each series (model × type, at most 16 per session) within the session, so
  that a deleted series does not make the next point count from zero. It is in memory only: if
  DeckHost restarts, it counts from zero. Not the session id but only these three numbers go to the
  iPad.
- Timestamps are not used: tokens are written at the time of arrival, so the sender cannot put data
  in the past or the future. Records older than 10 minutes and more than 4096 records are dropped.
- Any process on the Mac can send fake numbers to this port; this only corrupts the number on
  screen and triggers no action. This is why authentication was not added.
- The Claude Code setting (`env`) only turns the measurements on. Prompt, response and tool details
  are not exported by default; deckOS does not recommend a setting that turns them on, and does not
  accept the log endpoint (`/v1/logs`).

### 5.4 Claude Code session list (hooks)

The `claude.sessionList` tile uses Claude Code's documented hooks. The same setup step (5.2) also
writes the `deckos-claude-hook` script (0700, next to the bridge) and adds the `hooks` block to
`~/.claude/settings.json` (or copies it to the clipboard).

- Home's `home.needsYou` tile reads the same session state (and Codex's, 5.15): folder name, state, how long,
  and when a turn last ended (`Stop`, kept in memory with the session). It adds no data and no action.
- Events: `SessionStart`, `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `Notification`,
  `Stop`, `SessionEnd`. Each runs the script as a **command hook** (3 s timeout for the
  synchronous ones).
- **Tool call events run in the background:** `PreToolUse` and `PostToolUse` run on every tool call;
  these two are defined with `"async": true`, and Claude Code does not wait for the script (Claude
  Code hooks documentation, "Run hooks in the background"). An async hook cannot make a decision;
  the script prints nothing anyway. The timeout does not apply to an async hook; `curl -m 2` limits
  the time. Events that do not run per tool call stay synchronous so that their order is not
  broken; `PermissionRequest` (5.5) is synchronous and does not change. An async tool event can
  arrive after a following `Stop`, a permission `Notification` or `SessionEnd` (process timing,
  curl's 2 s). **Ordering by hook time:** the script takes `date +%s` as its first step and sends it
  as `time`; because Claude Code runs a session's hooks in order, this time gives the production
  order. DeckHost clamps it between the last 60 s and now (untrusted); a tool event with a time
  older than 60 s (the Mac slept between `date` and `curl`) does not change the state at all. A tool
  event does not turn the state back unless it is later than the time of the last non-tool event
  that took the session out of `running` (the same second included); no matter how late it
  arrives. No timed tool event brings back a session that received `SessionEnd`: a closed session is
  remembered for 2 hours (at most 64), and only a synchronous event (continuing with `SessionStart`,
  a prompt) reopens it. Real new activity is not stuck: the prompt and the session start are
  synchronous, and tool events that run in the seconds after `Stop` also set the state to
  `running`. A tool that finishes within the same second after permission is granted can leave the
  session in "waiting" until the next event; this is rare because Claude Code sends
  `permission_prompt` when the prompt has waited a few seconds. For an old script that does not send
  `time`, the old rule applies: a tool event that arrives within 1 s after leaving `running` or
  after `SessionEnd` is ignored (`ClaudeSessionTracker.lateToolEventWindow`); for the new rule,
  "Set Up…" in Settings → Claude rewrites the script (`settings.json` does not change).
- **A command hook, not an HTTP hook:** Claude Code reads the 2xx JSON response of an HTTP hook as a
  hook decision (for example, `permissionDecision: "allow"` in `PreToolUse` skips the permission
  prompt). While DeckHost is closed, another process (including one of another macOS user) can hold
  4318. So the hook input is not sent directly: the script takes only four fields on the Mac with
  `plutil` and sends only those (and the hook time) to `127.0.0.1:4318/v1/claude/hooks` with
  `curl`; it discards the response, prints nothing, and always exits with 0. This way, whoever
  holds the port does not see the prompt, command or tool data, and cannot return a decision to
  Claude Code.
- Fields sent: `session_id` (only letters, digits, `-`; if not, nothing is sent), `hook_event_name`
  (only letters), `notification_type` (only `a-z` and `_`), the **last component** of `cwd`
  (control characters, `"` and `\` are dropped); `time`, the moment the hook ran (whole seconds,
  digits only). A fake listener that holds the port sees at most session ids and folder names.
- On the DeckHost side, the same listener and limits (5.3; at most 16 connections at the same
  time). The body is untrusted input: `ClaudeHookEvent` applies the same rules again and trims the
  folder name to at most 32 characters. A fake request only corrupts the list; it triggers no
  action.
- To the iPad go, per session, the folder name, the state (`running`, `waiting`, `idle`) and the
  time in that state (Efe's decision, 2026-12-10); and, on a tile that has no action, also the
  session detail (below; Efe's decision, 2026-12-11). The session id and the full path do not go to
  the iPad. Tile data also goes over VPN; folder names are included.
- At most 32 sessions are kept; a session for which no hook has arrived for 2 hours is dropped (a
  closed terminal may not send `SessionEnd`).
- **Session detail** (protocol.md 7.6 `TileRow.info`): to the iPad also go, per session, the time
  DeckHost received the first and last hook, the model name, context fill and estimated cost from
  the status line (5.2), and that session's token totals from OTLP (5.3). Matching is done on the
  Mac by session id; the id does not go to the iPad. The `unknown.json` status line file matches no
  session. Tool name, command, file path and prompt do not go to 4318; the four fields stay the
  only thing sent there. The prompt and Claude's end-of-turn answer reach DeckHost only through the
  Unix socket for the chat view (5.16 "Chat view"). The fixed reply to Claude (5.16) does not use
  this list to choose a target.
- Known limits: after permission is granted, the session looks "waiting" until the tool finishes
  (`PostToolUse`); a turn interrupted with Esc does not send `Stop`, and the session stays
  "running" until the `idle_prompt` about 60 s later or until a new prompt.

### 5.5 Claude Code permission prompts (approval from the iPad)

"Allow" on the iPad means letting Claude Code run a tool (for example a shell command) on the Mac.
So this is the most sensitive surface of deckOS; the design was approved by Efe on 2026-12-10 and
gets a Codex review before merge.

**Flow.** Claude Code's documented `PermissionRequest` hook runs the `deckos-claude-permission`
script. The Claude Code setting: `"type": "command"`, `"timeout": 70`,
`"matcher": "Bash|Edit|Write|MultiEdit|NotebookEdit|WebFetch"`. `onFailure` is not written (if it
were `block`, a timeout would be a denial and the terminal prompt would be lost). The script sends
the hook input as it is to the socket inside the Mac and waits at most 65 s; if the input is
larger than 1 MiB, it sends and writes nothing (the terminal asks). The text is processed by
DeckHost, not by the script: `ClaudePermissionRequest` (DeckCore, tested on Linux) reads the tool
name, from `tool_input` only the `command`, `file_path`, `notebook_path` and `url` fields, and
`cwd`, and produces and sanitizes the `summary` (protocol.md 7.7). Bash's `description` field and
`permission_suggestions` are never read.

**Allow list.** Only `Bash`, `Edit`, `Write`, `MultiEdit`, `NotebookEdit`, `WebFetch` go to the
iPad. File tools (`Edit`, `Write`, `MultiEdit`, `NotebookEdit`) can only be **denied** from the
iPad; their approval stays on the Mac (Efe's decision, 2026-12-10): the iPad does not show file
content, and path tricks (symbolic link, `..`, settings files that start with a dot) can make a
file name look innocent. MCP tools, `AskUserQuestion`, `ExitPlanMode` and every other tool stay in
the terminal. The list is enforced both in the hook `matcher` and in DeckCore (tested).

**Permission mode.** The hook also runs on calls that Claude Code cannot ask about and would deny
by itself. DeckHost sends the prompt to the iPad only when `permission_mode` is `default` or
`acceptEdits`; for `plan`, `dontAsk`, `bypassPermissions`, `auto`, and a missing or unknown value,
it returns `none` at once (`plan` mode is left out because the effect of hook approval there is not
clearly documented). This way the iPad cannot override the user's "do not ask, deny" rule.

**No approval without seeing.** In each of the following cases the host sends `canAllow: false`;
the iPad shows only **Deny** and "Answer on Mac":

- The tool is a file tool (`reason: file`).
- The WebFetch URL does not meet the "URL rule" (`reason: url`).
- The command or URL exceeds 300 characters or 6 lines (`reason: long`).
- The `summary` has any character other than printable ASCII (U+0020-U+007E) and line breaks
  (`reason: characters`): tabs and other control characters, bidi marks, zero-width and invisible
  spaces, right-to-left letters, look-alike letters. These are not deleted; they are shown with a
  visible marker (protocol.md 7.7). So a command that contains Turkish letters is also approved on
  the Mac; this is a strictness chosen on purpose.

**URL rule (WebFetch).** The iPad shows the raw `url` string, not a URL rebuilt by DeckHost: Claude
Code reads the address with its own parser (WHATWG), and if two parsers read it differently, the
iPad may show another server (`https://attacker.com\x@github.com/`). `canAllow` is `true` only if
all of the following are true: the scheme is lowercase `http` or `https`; the string has no `\`,
`@`, space or control character; the string can be parsed and its host is not empty, and the host
has no `%` (WHATWG decodes `%` in the host); the URL parsed and rebuilt is byte-for-byte the same
as the raw string. If one does not hold, `reason: url`. There is a DeckCore test for each case.

**Malformed input.** If the body is not valid JSON, if `hook_event_name` is not
`PermissionRequest`, if `tool_name`, `permission_mode` or the tool's expected field (`command`,
`url`, `file_path`, `notebook_path`) is missing, is not text or is empty, DeckHost does not send
the prompt to the iPad and returns `none` at once (the terminal asks). Malformed input is never an
approval.

**Channel inside the Mac: a Unix socket, not TCP.** The socket is
`~/Library/Application Support/deckOS/run/claude.sock`; folder 0700, socket 0600. No port is used:
while DeckHost is closed, another process (including one of another macOS user) could hold a port
and return "allow".

- DeckHost compares the user id of the connecting process (`LOCAL_PEERCRED`) with its own.
- Before connecting, the script checks that the folder and the socket belong to its own user, are
  not a symbolic link, and that the socket really is a socket (`[ -S ]`, `[ -O ]`, `[ ! -L ]`); if
  not, it writes nothing. If Claude Code stops the hook, the script also stops curl, so that
  DeckHost sees that the socket closed.
- At launch, DeckHost deletes only a socket that belongs to its own user and does not accept
  connections; it does not delete a file that is not a socket or a live socket, it keeps the
  feature off and says so in Settings → Claude (the Mixr socket rule, section 8). If the path exceeds
  macOS's 104-byte `sun_path` limit, the feature does not open.
- Request: HTTP/1.1 `POST /v1/permission`, the body is the hook input. The response body is one
  word: `allow`, `deny` or `none`. For `allow` the script writes the fixed
  `{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}`,
  for `deny` the fixed denial text (`"message":"Denied from iPad"`); in every other case it writes
  nothing. In every case it exits with 0. `updatedInput` and `updatedPermissions` are never
  written: the iPad can only allow this one time.

**No error turns into a permission.** If the socket is missing or someone else's, DeckHost is
closed, the response is malformed, time runs out, the setting is off or there is no eligible iPad,
the script writes nothing: Claude Code asks its normal question in the terminal. The only way to
write `allow` is DeckHost's `allow` response; DeckHost gives it only for that prompt, with a valid
`prompt.answer {allow: true}` that comes from the connection to which it showed that prompt.

**Which device can answer.**

- Only devices that are authenticated, **not** over VPN, and marked on the Mac as "Can reply to
  Claude" (old name "Can answer Claude permissions", 5.16) see the prompt. The mark is per device,
  is off on a newly paired device and is turned on in Settings → Claude, under "Can Reply to Claude" (`devices.json`). This way a
  second paired iPad (for example a family member's) cannot approve commands.
- The prompt is never shown to a device connected over VPN, and an answer from there is not
  accepted. In v1 this is not opened by a setting either.
- A stolen or lost iPad (T5): if it is unlocked and marked, it can approve prompts; device
  revocation from the Mac (4.4) or removing the mark cuts this off immediately.

**Limits and settings.**

- `promptID` is 128-bit random, single-use, lives at most 60 s; at most 4 prompts are open at the
  same time, and any more get `none` at once.
- The feature is turned on with `settings.claudeApprovals` (a switch in Settings → Claude, off by default;
  it comes off on import, K4). When it is turned off, open prompts get `none` and `prompt.clear`
  (`cancelled`) goes to the iPad.
- If the script closes the socket (Claude Code killed the hook: answered from the terminal,
  interrupted turn), DeckHost closes the prompt and sends `prompt.clear` (`cancelled`) to the iPad.
- Log (Mac): time, device name (`.private`), tool, result (`allow`, `deny`, `expired`,
  `cancelled`, `none`). The command, path and folder name are not written to the log.
- The text that goes to the iPad: folder name, tool name, `summary`. The command text may contain
  secrets; Efe chose to see it on the iPad (2026-12-10). The iPad does not write this text to disk,
  does not show a notification, covers the card when it stops being active, and deletes it when it
  goes to the background (protocol.md 7.7).

**Known limits.**

- `folder` is only the last component of `cwd`; a repository can give itself a trust-inspiring
  name. What drives the decision is the `summary`.
- A Bash command is visible on screen, but understanding what it will do is up to the user; running
  a script that looks harmless (`./build.sh`) does not show the content of the script. This is the
  same as the prompt in the terminal.
- Claude Code also applies the `Bash` matcher to `Monitor` commands; these reach the iPad as
  `Bash`. Allowing has no effect on them (Claude Code continues its own behavior), denying works.
  This is accepted if the input does not distinguish the two.
- The hook also runs in runs without a terminal (`-p`, SDK). In such a run in `default` mode, the
  iPad is the only approver: if no answer is given, Claude Code's own behavior (denial) applies, and
  if approved, the command runs. Apart from the permission mode rule (above), these runs cannot be
  told apart.

**Open point ("done" condition in the implementation PR).** The documentation does not say whether
the prompt in the terminal is visible while the hook runs, or whether Claude Code kills the hook
when the prompt is answered from the terminal. This is measured on the Mac before implementation.
If the terminal prompt is not visible until the hook ends, the terminal waits at most 60 s while
the iPad is connected; then the time is shortened, or the prompt is routed only while the deck
screen is open.

### 5.6 Now Playing card

The `media.nowPlaying` tile (protocol.md 7.6) shows the song playing on the Mac and, with the
previous, play/pause and next buttons, controls that app from the iPad. Reading is done only while
the configuration has a `media.nowPlaying` tile; the song name in the summary of the `clock` tile
(protocol.md 7.6) comes from this reading and does not start the reading itself.

- The source is only the allow list in 5.1: Music (`com.apple.Music`) and Spotify
  (`com.spotify.client`). System-wide "Now Playing" (MediaRemote) is a private API and has been
  closed to third-party apps since macOS 15.4; it is not used. Audio in a browser is not shown.
- Reading is done with the fixed AppleScript texts in DeckCore (`PlaybackApp.nowPlayingScript`); no
  value from the network or a file enters the text (K3). DeckHost sends the script only if the app
  is already running (`tell application` would open a closed app); the script itself also checks
  `running`. It is read every 3 s while playing and every 15 s while paused; the apps' distributed
  notifications (`com.apple.Music.playerInfo`, `com.spotify.client.PlaybackStateChanged`) are only
  a "read now" trigger, their content is not read (any process can send them). The trigger starts
  at most one reading per second.
- An Apple event that reaches an app while it quits opens it again (the script's `running` check
  passes, the app exits between two events). So when a deckOS key quits Music or Spotify (app menu
  Quit, Quit All Apps), DeckHost first stops sending it scripts (`PlaybackQuitGuard`), waits for its
  scripts in flight to end (at most the 3 s script limit), then quits it. Scripts stay off until 2 s
  after the app ended, or 10 s if it never does.
- On the first reading, macOS asks for the "DeckHost wants to control Music" permission (Automation;
  the same permission is also needed for play/pause). If the permission is missing, the card says
  "Nothing playing" and the buttons are dimmed.
- The AppleScript result is untrusted input (another app cannot carry the same bundle ID, but
  anyone can write a song name): `NowPlayingSample.parse` takes only the expected types, strips
  control characters from the text and trims it to 80 characters, and clamps the duration and
  position to the range 0-24 hours.
- Cover: in Music, `raw data of artwork 1 of current track`; in Spotify, `artwork url`. The URL is
  downloaded only if it starts with `https://i.scdn.co/`, with an ephemeral session without cookies,
  with a 5 s and 2 MB limit; redirects are not followed. This is the only request DeckHost makes to
  the internet for this card, and it happens only while a Spotify track is shown on the card, once
  per track. After the cover is downloaded, the player is read again; if the track changed in the
  meantime, the cover is dropped. The cover is converted to a 256×256 PNG (256 KiB limit, 7.4) and
  at most 4 covers are kept in `IconStore`; the older one is deleted. Data that cannot be decoded is
  dropped.
- Buttons: the remote only adds `part` (`previous`, `playPause`, `next`) to `input`. The host
  chooses the target app from its own current state (the most recently read, running app) and sends
  the fixed text (`back track`/`previous track`, `playpause`, `next track`). If the card has no
  track (app closed, stopped or unreadable), `action_failed` is returned and the remote draws the
  buttons dimmed; DeckHost does not open a closed app and does not start a stopped player from the
  card. The key rate limit (section 7) applies. These are typed built-in actions; like play/pause
  in 5.1, they also work over VPN.
- What goes to the iPad: song, artist, album name, duration, position, cover image, app icon. It
  also goes over VPN; the music being listened to is not considered secret, but this document
  records it explicitly.

### 5.7 Weather tile

The `weather` tile (protocol.md 7.6) shows the weather of the city typed in Settings → Integrations. There is
no location permission; the Mac's location is not read (Efe's decision, 2026-12-10).

- Data comes from Open-Meteo (needs no key, non-commercial use). DeckHost goes only to two
  addresses, over https: `geocoding-api.open-meteo.com` (city name → coordinates, once per city)
  and `api.open-meteo.com` (forecast, every 30 minutes; after an error, 5 minutes later). The only
  personal data sent out is the city name and coordinates rounded to 2 digits. Requests are made
  only while a `weather` tile exists; there are no cookies, no cache and no redirects, and there is
  a 10 s and 256 KiB limit.
- The city name is in `settings.weatherCity`; Settings writes it, unprintable characters are
  dropped, at most 64 characters. No value from the network can change it. Import resets the city
  like all of `settings` (Istanbul).
- When the city changes, the old card is deleted at once ("Waiting for data"); a card older than 3
  hours is also deleted (so that "Now" and "Today" do not stay wrong). The refresh time follows the
  wall clock (it refreshes at once after sleep).
- The Open-Meteo response is untrusted input: `OpenMeteo.parseForecast` reads only the needed
  fields, typed, drops anything outside −100…100 °C, non-finite and missing values, and takes at
  most 6 hours and 7 days; the weather code is converted to an icon and text from a fixed table.
  The texts that go to the remote come from this table and the city name the user typed.
- The tile has no action. Weather data also goes over VPN; it is not considered secret.

### 5.8 Mac stats tiles

`mac.cpu`, `mac.gpu`, `mac.memory`, `mac.network` (protocol.md 7.6) are read every 2 s only while
such a tile exists. DeckHost only reads; it runs nothing, writes nothing and asks for no extra
permission.

- CPU is read with `host_processor_info`, memory with `host_statistics64` (app memory + wired +
  compressed, like Activity Monitor), network with `sysctl NET_RT_IFLIST2` (64-bit counters of
  non-loopback interfaces). All are calls in public header files that need no privilege (Apple's
  documentation for `NET_RT_IFLIST2` is sparse). For the network, only up (`IFF_UP`) interfaces are
  counted; tunnel interfaces (`utun`, `ipsec`, `ppp`, `gif`, `stf`: VPN traffic is counted again on
  the physical interface), bridge (`bridge`), AWDL/LLW (`awdl`, `llw`), `anpi` and personal hotspot
  (`ap`) interfaces are not counted.
- GPU usage is the `Device Utilization %` value in the GPU driver's `PerformanceStatistics`
  dictionary, from the IOKit registry. Reading it needs no privilege, but Apple has not documented
  it; it may disappear in a macOS version, and then the tile says "No data".
- There is no public API for temperature (CPU/GPU) and GPU power: the SMC and `IOHIDEventSystem`
  paths are private APIs or need root. deckOS does not show them. The only public thing is a coarse
  heat level (`ProcessInfo.thermalState`: nominal, fair, serious, critical); it is not used in this
  version.
- Only numbers go to the iPad (percentages, bytes); process name, interface name and address do not
  go. It also goes over VPN; it is not considered secret.
- **Exception, `mac.topApps`:** only while this tile exists, CPU time per process is read every 5 s
  with `proc_listallpids`, `proc_pid_rusage` and `proc_pidpath` (public `libproc`, processes of the
  same user; those of other users cannot be read and are skipped). A process is counted toward an
  app if its executable is inside the bundle of an app shown in the Dock (`NSRunningApplication`,
  `activationPolicy == .regular`) (for example Chrome's helpers); XPC services outside the bundle
  (for example Safari's WebKit processes) are not counted, so some apps may look low. Background
  processes and command line tools do not enter the list. The path is used only for this matching,
  on the Mac, in memory. To the iPad go the app's display name (at most 32 characters), its
  percentage and its icon (the 7.4 flow; no path or bundle ID goes); process id, path and arguments
  do not go. It also goes over VPN.

### 5.9 Calendar tile

The `calendar.next` tile (protocol.md 7.6) shows the next events from Calendar on the Mac.

- DeckHost uses EventKit only while a `calendar.next` tile exists; it asks for the permission
  (`full access`, the only level needed in macOS 14 even for reading only) at that moment, or
  earlier when the user presses "Allow…" in the setup window (section 10; nothing is read until a
  tile exists). For the
  hardened runtime there is the `com.apple.security.personal-information.calendars` entitlement. It
  only reads and writes nothing; it reads every 5 minutes and when Calendar changes.
- From events, only the title (control and line separator characters are dropped, at most 60
  characters and 240 Unicode scalars), start, end, the all-day flag and the calendar color (the
  nearest of five fixed colors) are taken. Location, notes, URL and calendar name are not read and
  do not go to the iPad; the attendee list is looked at only to check whether the user declined the
  invitation. Cancelled and declined events are not shown. At most 3 events, within 48 hours.
- When the last calendar tile is removed, the events that were read are deleted from memory.
- **VPN:** on a VPN connection, event titles are not sent; "Event" is written instead. The time,
  day and countdown are sent (Efe's decision, 2026-12-10). The rule is applied on the host, per
  connection.
- If the permission is missing, the tile says "Calendar permission needed"; DeckHost does not ask
  again (macOS does not either), and the user turns it on in System Settings.

### 5.10 Automatic Pages and night clock

- The rules (`autoPages`) are only in the configuration on the Mac (K2) and only change the page
  that a connection shows; they run no action. The iPad can only send `page.request` with swipes
  and page dots; that is not an action either and the host decides (K1). "Stay on This Page"
  (`pin`) stops automatic transitions only for that connection; the rules stay on the Mac. The
  rules of an imported configuration are not disabled either, because they can only change pages.
- For `app.front`, DeckHost reads the bundle id of the frontmost app from `NSWorkspace` (no extra
  permission needed); this id is not sent to the iPad and is not written to the log.
- The night clock is local on the iPad and sends nothing to the Mac. It is not shown while a
  permission prompt card is open, so that the prompt does not stay under the clock.

### 5.11 Pushed Values (webhook)

The `push` tile (protocol.md 7.6) shows a short value sent by a script on the Mac, by Shortcuts or
by another local tool (for example build status, coffee machine, queue length). Phase C,
2026-12-11.

- The endpoint is the same local listener as the tokens/min receiver (5.3): `127.0.0.1:4318`, this
  Mac only. No other machine, iPad or VPN can reach it. There is no setting that opens it to the
  local network or the internet; if needed, it requires a separate design.
- Only `POST /v1/push/<name>`; the header, `Host` (DNS rebinding), connection and time rules in 5.3
  apply as they are. The body is at most 4 KiB, `Content-Type: application/json`.
- Authentication: `Authorization: Bearer <token>` is required. The token is 32 random bytes
  (`SecRandomCopyBytes`, base64url); on first use it is written to the file
  `~/Library/Application Support/deckOS/push-auth` (0600, folder 0700) as a ready header line
  (`Authorization: Bearer …`); this way `curl -H @file` does not put the token on the command line
  (`ps`). "Copy Push Example" in Settings → Integrations puts a `curl` example on the clipboard, "Renew Token"
  writes a new one. The comparison is constant-time. Check order: method/path/headers, then the
  token (401 if wrong), then the name (404); someone without the token cannot learn which names are
  defined. The measurement endpoints in 5.3 do not need a token (they can only corrupt a number).
  The token makes it harder for a web page or a random process on the same Mac to fill the tile
  with a fake state; processes of the same user that can read the file are out of scope (section
  2).
- `<name>` is only lowercase letters, digits and `-`, 1-32 characters; if no `push` tile in the
  configuration shows that name, 404 is returned and the value is not stored. This way the number
  of names in memory is limited by the number of tiles.
- The body is untrusted input: `PushValue.parse` takes only typed fields: `text` (at most 48
  characters), `detail` (at most 48), `value` (0-1, finite), `tint` (the fixed colors in protocol.md
  7.6), `ttl` (seconds, 1-86,400). Control characters are dropped, the excess is trimmed, a field of
  the wrong type is dropped; an unknown field is ignored. The body must be a JSON object; `{}` (or
  all fields dropped) deletes the value.
- The value is only displayed: it triggers no action and does not enter any command or URL (K3).
  If the tile has its own `action`, that is a normal key, independent of the value.
- It is in memory only; it is deleted when DeckHost restarts. If there is no `ttl`, the value stays
  until the next push or restart; when `ttl` runs out it is deleted and the tile says "No data". At
  most 10 updates per second are accepted per name (more get 429).
- To the iPad go only `text`, `detail`, `value`, `tint`; it also goes over VPN. A user who wants to
  push a secret value writes `"vpn": "hide"` on the `push` tile (the field is valid only on
  `push`): then on a VPN connection the tile shows only its title and the text "Hidden" (per
  connection, like 5.9).

### 5.12 OBS Studio

The `obs.*` actions (config.md) use OBS's own WebSocket server (obs-websocket 5.x, shipped with OBS
28+). DeckHost is the client; no new listener is opened.

- The connection is only to `ws://127.0.0.1:<port>` (default 4455, `settings.obsPort`,
  1024-65535). OBS on another machine is not supported: obs-websocket does not offer TLS, and even
  if the password is not exposed on the network, the session is unencrypted.
- The password (in OBS under "WebSocket server settings") is taken with "Enter OBS Password…" in
  Settings → Integrations and, like the host key, is stored in the data protection Keychain
  (`kSecUseDataProtectionKeychain`, the same access group, generic password, service
  `com.efegunay.deckos.obs`, `WhenUnlockedThisDeviceOnly`; section 4.1); in an unentitled build the
  login Keychain is used; it does not go to config.json, the log or the iPad. Authentication is
  obs-websocket's challenge (`base64(sha256(base64(sha256(password + salt)) + challenge))`); the
  password does not go over the wire. The computation is in DeckCore (`OBSProtocol.authResponse`)
  and is tested with the example in the obs-websocket documentation.
- The requests sent are a fixed list: `SetCurrentProgramScene`, `ToggleRecord`,
  `ToggleRecordPause`, `ToggleStream`, `ToggleVirtualCam`, `ToggleInputMute`,
  `GetCurrentProgramScene`, `GetRecordStatus`, `GetStreamStatus`, `GetVirtualCamStatus`,
  `GetInputMute`. Scene and input names come from the configuration on the Mac; from the network
  (from the iPad) only "pressed" comes (K3). OBS's `CallVendorRequest`, script or setting-changing
  requests are not used.
- If authentication is off in OBS (no `authentication` in `Hello`), DeckHost still connects, but
  Settings shows an "OBS password off" warning: in that case every process on the Mac can already
  control OBS.
- While OBS is off, another process can hold 4455 and get a single challenge response; the response
  is a salted digest of the password and is open to offline guessing. This was accepted because the
  impact is limited to controlling OBS (T12); Settings recommends a strong password. The `obsPort`
  of an imported configuration carries the same risk (`127.0.0.1` only, password digest); the same
  acceptance applies.
- Scene and input names in the configuration are 1-256 bytes with no control characters
  (`OBSProtocol.isValidName`); a configuration that does not meet this is not loaded.
- Every message from OBS is untrusted input: 1 MiB limit, typed parsing (`OBSMessage`), unknown ops
  and events are ignored. Scene names are only compared with those in the configuration; no text
  from OBS goes to the iPad, only the key's on/off state (`active`) and its badge.
- If OBS is off, the keys are disabled with an "OBS off" badge; DeckHost retries every 5 s as long
  as the configuration has an `obs.*` action; if there is none, it does not connect. If the
  password is wrong, DeckHost says so, it does not retry (so as not to lock OBS), and the keys show
  a "Password" badge.
- Stopping the stream is not considered irreversible (it can be restarted); `confirmOnMac` is off
  by default and the user can turn it on per key (K8). It also works over VPN (typed action,
  section 9).

### 5.13 MIDI and OSC

Two outputs for driving DAW, lighting and video software. Both only send, with two exceptions:
FL Studio's, Ableton Live's and Logic Pro's mixer state ("From FL Studio", "From Ableton Live" and "Logic Pro" below).
deckOS does not listen for OSC.

- **MIDI:** DeckHost opens a virtual source named "deckOS" in CoreMIDI (only if the configuration
  has a `midi.*` action or the FL Studio or Ableton Live Mixer page). There is no network (network MIDI sessions are in macOS's Audio MIDI
  Setup; deckOS does not open them). Channel, note and control number are in the configuration on
  the Mac; the only value from the network is the fader/rotary number, clamped to 0...1 and
  converted to a 0-127 integer (K3). If a held note key disconnects or is cancelled, the note is
  closed (K7, no stuck notes). An FL Studio pad (protocol.md 7.5 "Pads") is held the same way: its note-off is bound
  at `down` to that channel and note and is sent on `up`, `cancel` or when the connection closes, however it closes. The source opens when such a configuration is loaded, with a fixed
  CoreMIDI ID, so a DAW lists it and remembers it before the first press.
- **FL Studio script:** only when the user presses "Add Page and Install Script" or "Install
  Script", DeckHost writes one fixed file (`FLStudioMixer.script`), `device_deckOS.py`, to
  `~/Documents/Image-Line/FL Studio/Settings/Hardware/deckOS/`. FL Studio runs it in its own
  Python; it has no text from the network or the configuration, handles only CC 20-52 on channels
  13 to 16, CC 102-108 and 110 on channel 13 and CC 20, 21, 30-54, 60-84 and 117-119 on channel 12, and can only select a
  track, set the volume, mute, solo, record arm, pan, stereo width, level of existing sends and the mix and on/off of effects of
  Master and mixer tracks 1-32, and, with CC 20-28, 52-60, 85-87, 102-119 on channel 11, set the value of a parameter of a
  plug-in that exists (a channel's instrument or a mixer effect, parameters 0-4095 the plug-in names), go to its next or
  previous preset, and choose which of its parameters the knobs show (kept in memory per plug-in name); with CC 88-91 on
  channel 11 set a field of an existing band of a plug-in that has an EQ template (Pro-Q 4: on, frequency, gain, Q, shape,
  slope, stereo placement, band solo, dynamics on/off, dynamic range), found by the parameter names in the fixed template, never "Used" (no band is
  added); with CC 92 set that plug-in's bypass, gain scale, output level or auto gain, again only by the template's
  names; solo the mixer track the EQ is on (the mixer's own solo, tracks 1-32); with CC
  118 and note on/off on channel 10 play a note on a channel that exists (`channels.midiNoteOn`: a channel rack channel
  at note 60, an FPC pad at its note; the Mac chooses the channel and note, the iPad only the pad and a velocity 1-127,
  protocol.md 6.1; CC 117 only asks for the pads' names and colours for 4 s; notes it started end when the script
  stops); and press seven transport keys (play, stop, record, pattern/song, metronome, count-in, loop
  recording). It cannot add or remove an effect or a send. A paired iPad can therefore start a recording in FL Studio: it is the user's own key press, and it
  records only the tracks armed and the input chosen in FL Studio. A different file already
  there is kept as `device_deckOS.py.bak` (then `.bak2` and so on). macOS asks for Documents access the first time.
- **From FL Studio:** if the configuration has the FL Studio Mixer page, DeckHost also opens a
  virtual MIDI destination named "deckOS". It is local to the Mac (no network), but any app on the
  Mac can write to it, so the data is untrusted: only CC 20-52 on channels 13 to 16 and eleven SysEx
  messages with a fixed size limit are read (a track's colour and name and an effect's name, at most 48 bytes, control and format
  characters removed; pan, stereo width, at most 25 effects and 16 sends of one track; levels of at most 33 tracks; transport flags, tempo, selected track and at most 16 printable ASCII characters of position; for the plug-in shown its name and
  number of parameters, for 9 knobs a parameter number, a 14-bit value and a name (at most 32 bytes) and value text (at most 16
  bytes), and at most 12 plug-in names, same cleaning; for a plug-in with an EQ template, bands 0-23 with two flags and six
  14-bit values, and its bypass flag, gain scale and output level, each message of a fixed length; for the Pads area at most
  64 pads, each a channel number, a note, a colour and a name of at most 32 bytes, same cleaning), everything else is dropped. The knobs a user puts on plug-ins are
  stored in DeckHost's preferences and checked when read back (at most 256 plug-ins, names of at most 32 bytes, parameters 0-4095). It changes only what that
  page shows on the iPad; it never runs an action.
- **Ableton Live script:** the same way, only on "Add Page and Install Script" or "Install Script", DeckHost writes
  one fixed file (`AbletonLive.script`), `__init__.py`, to `~/Music/Ableton/User Library/Remote Scripts/deckOS/`
  (a different file already there is kept as `__init__.py.bak`, `.bak2`...). Live runs it in its own Python as a control
  surface the user picks in Live's settings. It has no text from the network or the configuration, takes only CC 20-84
  on channels 5 to 8, CC 102-118 on channel 5 and CC 85-97, 100-115 and 119 on channel 6 (Live's MIDI mapping keeps
  every other message), and can only select a
  track, set the volume, mute (track activator), solo and record arm of the Main track and the first 64 tracks Live's mixer
  shows, and press nine transport keys (play/stop, stop, arrangement record, session record, loop, metronome, tap tempo,
  tempo -1 and +1), launch or stop a clip or scene of the first 64 scenes, stop all clips, and set the pan, the
  levels of the first 12 sends and the "Device On" switch of the first 16 devices of a track. It cannot add, delete,
  rename or move anything, or change any other device setting. As with FL Studio, an iPad can start a recording of the tracks armed in
  Live (an empty slot of an armed track records into it, as in Live). Channels 5-8 are apart from FL Studio's 12-16 (12 is its detail window), so one app's script never
  acts on the other's messages.
- **From Ableton Live:** if the configuration has the Ableton Live Mixer page, DeckHost opens the same "deckOS"
  destination. Only SysEx with Live's own header (`7D 64 41`, FL Studio's is `7D 64 4F`) and a fixed size limit is read:
  a track's colour and name (at most 48 bytes, control and format characters removed), its volume step, four flags and at
  most 16 printable ASCII characters of Live's volume text, transport flags, tempo, selected track and at most 16 printable
  ASCII characters of position, the levels of at most 65 tracks, and for the reported window of at most 8 tracks by 5
  scenes a clip's or scene's colour, name (same limit) and play/queued/record flags, plus the scene count and the
  window Live reports (a clip or scene outside the window asked for is dropped), and for the selected track its pan
  step and text, send levels and texts, device names (same limit) and on/off, the numbers of sends and devices (at
  most 12 and 16; a value for another track or past those numbers is dropped), and the return tracks' names and
  colours. Anything else, including CCs, is dropped. Like FL
  Studio's, it changes only what the page shows; it never runs an action.
- **Logic Pro (Mackie Control):** if the configuration has the Logic Pro Mixer page, DeckHost opens a second virtual
  source and destination, both named "deckOS Logic", with fixed CoreMIDI IDs. Logic has no script: deckOS is a Mackie
  Control surface that the user sets up in Logic (Control Surfaces → Setup) or that Logic finds by itself. deckOS sends
  only Mackie Control messages built in DeckCore (`MackieControl`): button presses on channel 1 (mute, solo, record
  arm and select of the eight strips Logic shows, Assign Pan, Bank Left/Right, Stop, Play, Record, Rewind, Forward,
  Cycle, Click), fader position and touch of those strips and Stereo Out, V-Pot turns (pan), and the fixed handshake
  answers. So a paired iPad can do what those keys of a hardware Mackie Control do and nothing more: it can start a
  recording of the armed tracks (the user's own press), but not open menus, plug-ins or files. From the destination,
  which any app on the Mac can write to and is therefore untrusted, only these are read: notes on channel 1 (lights),
  pitch bend on channels 1-9 (fader positions), CC 48-55 (V-Pot rings) and 64-73 (time display digits) on channel 1,
  channel pressure on channel 1 (meters 0-12 of strips 0-7) and SysEx with the Mackie Control header (`00 00 66 14`)
  of at most 118 bytes: device query, host reply, version request, offline and display text (at most 112
  characters, only printable ASCII shown). The only answers are the three fixed handshake replies and, once Logic is
  connected (after the handshake, or after "offline" and a next message), the fixed setup: Assign Pan and eight Bank
  Left presses, at most once every 5 s, so a local app writing "offline" again and again cannot make deckOS press keys
  in a loop. It changes only what the page shows; it never runs an action. A fader touch is let go when the drag ends, when the
  bank changes, when the page is removed (before the port closes), after 3 s without a move, and when the
  connection that holds it closes, unless another connection still holds the same fader (K7). Received words wait for the main queue with the same limit as the "deckOS"
  destination.
- **OSC:** over UDP, a single message in OSC 1.0 format. The target is in the configuration and is
  written only as an IP address (names are not resolved, no IPv6 zone `%en0`); only loopback,
  private IPv4 (`10/8`, `172.16/12`, `192.168/16`), IPv4 link-local (`169.254/16`) and IPv6 ULA
  (`fc00::/7`) are accepted. VPN ranges (`100.64/10`, `fd7a:115c:a1e0::/48`, section 7) are rejected
  even though they are inside ULA; IPv4-mapped IPv6 counts as IPv4. Anything else makes the
  configuration invalid (`OSC.isAllowedHost`; DeckHost checks again before sending). This way an
  imported configuration cannot make the Mac send packets to the internet. A private range (for
  example `10/8`) may be routed to a workplace or VPN network, depending on the user's network;
  this was accepted because the target is written on the Mac. The port is 1024-65535. The address
  starts with `/`, is only printable ASCII, without OSC's special characters (`#*,?[]{}` and
  space), at most 128 bytes.
- OSC arguments are fixed, typed values in the configuration (`i`, `f`, `s` at most 128 bytes and no
  NUL/control characters, `T`/`F`; at most 8 arguments); a fader and rotary add only a single `f`
  (0...1, or linear into a `min`-`max` range). A packet is at most 1 KiB; 30 packets per second per
  control (the fader limit, protocol.md 2).
- No reply is awaited and incoming UDP is not read. If there is no route to the target (the UDP flow
  is waiting or has closed), the press becomes "action_failed" on the key and the flow is set up
  again on the next press; a lost datagram is not noticed.

### 5.14 HomeKit (DeckHome helper)

On macOS, HomeKit is open only to Mac Catalyst apps. Because DeckHost is an AppKit app, it reaches
accessories through a small Catalyst helper named "DeckHome"; the architecture is the same as
Mixr's (section 8).

- **Signing:** Apple does not give the HomeKit entitlement to Developer ID profiles for Mac
  Catalyst (only App Store and development). So DeckHome is signed with the team's development
  profile, for this Mac registered in the profile (like DeckRemote, section 14);
  `scripts/install-home.sh` installs it. The profile expires in 1 year; the script warns if less
  than 30 days remain. DeckHost's Developer ID signature does not change.
- **Appearance and launch:** DeckHome does not appear in the Dock (`LSUIElement`) and has no window;
  on first launch it shows macOS's Home permission prompt (`NSHomeKitUsageDescription`). Because
  development-signed code cannot be placed inside the notarized DeckHost, it is a separate app
  (`/Applications/DeckHome.app`): it makes itself a login item with `SMAppService.mainApp`; and when
  the configuration has a `home.*` action and DeckHome is not running, DeckHost opens it with
  `NSWorkspace`.
- **App Sandbox is off:** the socket sits in `~/Library/Application Support/deckOS/home/` and
  DeckHost (without sandbox) connects to it. No entitlement other than HomeKit is requested.
- **Feasibility (verified in the first HomeKit PR):** on iOS, HomeKit serves only the foreground
  app. Whether a windowless `LSUIElement` Catalyst app can write and read characteristics is first
  tested with a small experiment on Efe's Mac. If it cannot, DeckHome stays visible in the menu bar
  with a small icon and this section is updated.
- **Local API:** DeckHome is the server, DeckHost is the client. Unix socket
  `~/Library/Application Support/deckOS/home/control.sock` (folder 0700, socket 0600); the `getpeereid`
  uid check, the `lstat` ownership check, the 64 KiB line, at most 4 clients and the dead socket
  rules in section 8 apply as they are. There is no network port. The messages are in protocol.md
  12.
- **Signature check:** because DeckHome controls physical devices, it does not rely on the "same
  user is out of scope" reasoning of section 8 (Mixr only changes audio): in addition to the uid
  check, it reads the peer process's audit token (`LOCAL_PEERTOKEN`) and, with
  `SecCodeCopyGuestWithAttributes`, verifies that the peer is DeckHost
  (`com.efegunay.deckos.host`, team id) carrying the team's signature; if it does not match, it
  closes the connection. Code of the same user can drive DeckHost in another way; this is the
  out-of-scope rule in section 2, and the check only closes a plain socket connection.
- **Scope (v1), allow list:** only the on/off (`PowerState`, `Active` for fans) of light, outlet,
  switch and fan services, and the brightness (`Brightness`) characteristic of lights. Control is
  per service, not per accessory. Everything not on the list (lock, garage door, door/window/curtain
  motor, security system, camera, thermostat, valve…) is not listed and cannot be changed. A scene
  (`HMActionSet`) is listed and run only if **all** of its actions write to service types and
  characteristics on the allow list (DeckHome checks again on every run). The fixed list is in
  DeckCore (`HomeServiceKind`), with Linux tests. HomeKit automations triggered by an allowed change
  (for example "unlock the lock when the light turns on") are the user's own rule in Home and are out
  of scope.
- Only the primary home in the Home app is used.
- **Identities:** the configuration writes the accessory and scene by name (`"Living room lamp"`;
  1-64 characters, no control characters); DeckHost resolves the name from DeckHome's list to the
  service's HomeKit UUID. If the name is not found or more than one matches, the key is disabled
  with a "Not found" badge. Neither the UUID nor a home/room/accessory list goes to the iPad; only
  the title in the configuration, on/off (`active`) and brightness (`value`).
- The only value from the network is the brightness number, clamped to 0...1 and converted to a
  0-100 integer (K3). Before writing the request to HomeKit, DeckHome checks the service type again
  against the allow list (it does not trust DeckHost either).
- HomeKit remote access (the Home hub) is independent of deckOS; DeckHome sees only the home in the
  Mac's Home account. It also works over VPN (typed action, section 9). "Ask for confirmation on
  Mac" is off by default.

### 5.15 Codex usage limits

The `codex.fiveHour` and `codex.sevenDay` tiles (protocol.md 7.6) show Codex's usage limits like
Claude's.

- The source is only OpenAI's documented interface: the Codex CLI's `codex app-server` command (one
  JSON-RPC message per line over stdio) and its `account/rateLimits/read` method and
  `account/rateLimits/updated` notification. Undocumented paths (reading the token in
  `~/.codex/auth.json` and calling ChatGPT's internal endpoint) are not used: DeckHost does not read
  Codex's session files and sees no token; Codex itself does the session and the network request.
- DeckHost starts the app-server only while the configuration has a `codex.fiveHour`, `codex.sevenDay`
  or `codex.rings` tile, and stops it
  when the last tile is gone. When DeckHost closes, the app-server sees stdin close and exits.
- The executable is searched for only in fixed paths (`CodexAppServer.executableCandidates`:
  Homebrew, `/usr/local/bin`, `~/.local/bin`, `~/.npm-global/bin`, `~/.bun/bin`,
  `~/.volta/bin`, `~/.local/share/mise/shims`, `~/.asdf/shims`, `~/Library/pnpm`, Codex.app); no
  shell, no PATH search, the only argument is `app-server`. `~/.codex` and `/Applications/Codex.app`
  are checked as fixed paths for Codex page detection only. The child's PATH is the file's folder
  and fixed system folders (the npm launcher looks for `node`). This is a program the user installed
  themselves; no value from the network or the iPad enters the path, the argument or the line
  written (K3).
- The lines DeckHost writes are fixed texts in DeckCore: `initialize`, `initialized` and
  `account/rateLimits/read` every 2 minutes. No conversation (`thread/*`, `turn/*`) is started, no
  file or command method is called, and requests coming from the server are not answered. If
  `initialize` is not answered within 20 s or the process exits, it is restarted with a wait that
  doubles from 30 s up to 10 minutes.
- The app-server output is untrusted input: a line longer than 256 KiB is dropped without being read,
  and stderr is not read. `CodexAppServer.parse` takes only the `usedPercent` (clamped to 0-100),
  `windowDurationMins` (1 min-31 days, outside is dropped) and `resetsAt` (positive Unix seconds)
  fields of the `primary`/`secondary` windows; fields such as plan, credits and email are not even
  decoded. A window of the wrong type is dropped; if `resetsAt` is missing (optional in the API), the
  window stays, and the tile shows only the percentage, not the reset or pace. A fake output only
  corrupts the number on screen.
- If the reading returns an error (most often Codex was signed in with an API key and not with
  ChatGPT), the tile says "Can't read limit"; if a limit was read before, this text appears on the
  third error in a row, and until then the last limits stay. If Codex is not found, it says "Codex
  not found" and DeckHost looks again every 10 minutes. If the app-server exits without ever
  answering (for example an old Codex CLI without `app-server`), it says "Codex did not start".
- Only the percentage, reset time and pace go to the iPad. It also goes over VPN; like the Claude
  limits, it is not considered secret.

**Codex page: sessions and tokens from Codex hooks.** The `codex.sessionList`, `codex.tokenRate`
and `codex.today` tiles (and the context ring of `codex.rings`) come from Codex's documented
command hooks, the same model as Claude's session list (5.4):

- Codex runs `~/Library/Application Support/deckOS/bin/deckos-codex-hook` (0700, text fixed in
  DeckCore `CodexHooks.script`) on `SessionStart`, `UserPromptSubmit`, `PermissionRequest`,
  `PostToolUse` and `PostModelRequest` (both async), `Stop`, `Interrupt` and `SessionEnd`. The script reads the hook
  input (at most 1 MiB), keeps only `session_id` ([A-Za-z0-9-], 1-64), `hook_event_name`, the last
  path component of `cwd`, the model name ([A-Za-z0-9._ -], 32 characters) and, for
  `PostModelRequest`, the digits of `token_usage.input_tokens`, `cached_input_tokens`,
  `output_tokens` and `model_context_window`, and posts them with the time it ran to
  `http://127.0.0.1:4318/v1/codex/hooks` (curl, 2 s limit). It never reads `prompt`, `tool_input`,
  `last_assistant_message` or `transcript_path`, prints nothing and always exits 0, so it never
  answers a `PermissionRequest` (Codex keeps its own approval prompt) and never blocks a turn.
- DeckHost's listener applies the same Host, method and content type checks as the Claude hooks
  route (5.3). `CodexHook.parse` decodes only those fields; anything of the wrong type or out of
  range is dropped. Any local process can post, so a fake post only changes what the Codex tiles
  show. Session ids stay on the Mac; the iPad gets the folder name, the state,
  durations, the model and token counts, like the Claude session list. Memory only.
- The hooks are added to `~/.codex/hooks.json` only from the setup window, after the diff is shown
  and the user presses the button, with the Claude settings rules (5.2): the file must still have
  the text shown, a 0600 backup first, the user's own hooks and keys stay, earlier deckOS entries
  (commands under `deckOS/bin/deckos-codex-`) are replaced. Codex itself runs a new or changed
  hook only after the user trusts it with `/hooks`.
- The Codex page is added to `config.json` once, when DeckHost finds Codex at one of the fixed
  paths above, with a backup first (config.md "Codex page"); it adds display tiles only, no action.
  Codex's hook input currently has no context window field, so the context ring stays off until
  Codex sends one.

### 5.16 Fixed reply from the iPad to Claude (Claude Code channels)

Pressing a key on the iPad sends a short, fixed message to a Claude Code session open on the Mac
(such as "Continue", "Run the tests"). The effect is the same as typing a prompt into that session:
Claude can use tools. So it is as sensitive as permission prompts (5.5). The design is built on
Claude Code channels by Efe's decision of 2026-12-11; whether to get a Codex review before merge is
asked of Efe. Free text typed on the device is the "Typed text" part below (Efe's decision
2026-12-12); it is the second exception in K1.

**Source: the documented channels interface.** Claude Code "channels" (research preview) is a stdio
MCP server pushing a message to a running session with `notifications/claude/channel`. Claude sees
the message with the `<channel source="deckos">` tag. Because our own channel is not on the allow
list, the session starts with `claude --dangerously-load-development-channels server:deckos`;
Claude Code asks for a confirmation at startup. Interactive sessions only: with `-p` the flag is
ignored. On Pro, Max and Ultra plans `channelsEnabled` is not needed; on Team/Enterprise an admin
turns it on. Because it is a preview, the flag or the contract may change; then only this feature
stops working. Typing keys into the terminal, typing with Accessibility, and writing to the
conversation file are not used.

**Channel helper.** The channel server is not a separate program but DeckHost itself:
`DeckHost.app/Contents/MacOS/DeckHost --claude-channel` runs only as a channel, without opening the
app UI (no Node or Bun is needed).

- In MCP `initialize` it declares only `experimental["claude/channel"]: {}`. It offers no tools
  (`tools`): Claude cannot write back, and no text comes to the iPad. It does not declare
  `claude/channel/permission`: permissions stay with the hook in 5.5, with its own rules; the
  channel does not grant permission and does not answer a permission prompt or Claude's question
  (`AskUserQuestion`).
- `instructions` is a fixed text: it says the message is a short reply that the user sent from the
  iPad and that was defined in advance on the Mac. The message is pushed as `content`, without
  `meta`.
- The helper connects to DeckHost over `~/Library/Application Support/deckOS/run/channel.sock`
  (folder 0700, socket 0600). Before connecting, it checks that the folder and the socket belong to
  its own user, are not a symbolic link, and that the socket really is a socket; once connected, it
  compares the peer's user id (`getpeereid`) with its own. The stale socket rule and the 104-byte
  `sun_path` rule are the same as in 5.5.
- DeckHost checks the user id of the connecting process (`LOCAL_PEERCRED`) and reads the process id
  itself (`LOCAL_PEERPID`); it does not trust the helper's claim. If the process's executable
  (`proc_pidpath`) is not DeckHost's own file, it closes the connection. The helper's parent process
  (`proc_pidinfo`) is the Claude Code session; DeckHost reads the last component of that process's
  working folder (control characters dropped, at most 32 characters, as in 5.4) only to show it on
  the key. The helper declares nothing.
- Frame: one JSON per line, at most 4 KiB. DeckHost sends only `{"text": "..."}`; the helper checks
  the text again with the same rule (below) and drops it if it does not hold. At most 16 helpers at
  the same time; the 17th connection is closed at once. Any byte coming from the helper closes the
  connection (the helper sends nothing). If a second helper comes from the same Claude Code process,
  neither can be the target.
- If DeckHost is closed, the helper tries to reconnect every 5 s; when stdin closes (Claude Code
  exited), it exits too. When `install-host.sh` updates, it closes only the menu bar app: it signals
  the process ids named DeckHost whose command line is not `.../Contents/MacOS/DeckHost --claude-channel`.
  The helpers of open sessions are not closed; they are expected to connect to the new copy through the
  5 s loop (to be verified on the Mac). The helper listens on no network and takes text from nowhere
  but DeckHost.
- While DeckHost is closed, another process of the same user can hold the socket path and give the
  helper text. Because processes of the same user can already change the `~/.claude` settings, this
  is outside the threat model (section 2); another user cannot write to the `run/` folder and cannot
  pass the uid check.

**Setup.** The "Set Up…" button on the "Allow Replies to Claude" row in Settings → Claude puts two lines on
the clipboard (a separate button so that the bridge does not get mixed into the `settings.json`
JSON, 5.2, 5.4): `claude mcp add --scope user deckos -- <DeckHost path>
--claude-channel` and `alias claude-deck='claude --dangerously-load-development-channels
server:deckos'`. DeckHost does not change `~/.claude.json` or shell files. `scripts/setup.sh`
runs the same two steps only after a y/N question each (5.2). A separate alias was
chosen on purpose: the flag is not added to every `claude` call.

**Action: `claude.reply`.** The reply text is only in the configuration on the Mac (K2):
`{ "type": "claude.reply", "text": "Continue" }`. The iPad only reports that the key was pressed
(`input`); K1 does not change, there is no new message. The text takes no value from the network
(K3).

- **Text rule** (when loading the configuration and in the helper): 1-500 Unicode scalars, at most 6
  lines. Only letters (L), digits (N), punctuation (P), symbols (S), U+0020 space and line break
  (U+000A). Format characters (Cf; zero-width, bidi, tag characters U+E0000-E007F), variation
  selectors, combining marks (M), other spaces, private use and unassigned characters are rejected;
  Unicode's `Default_Ignorable_Code_Point` characters and the blank-looking U+115F, U+1160, U+3164,
  U+FFA0, U+2800, U+1D159 are also rejected. This way invisible extra text cannot be carried.
  Turkish letters (L) are allowed; color emoji (containing U+FE0F, U+200D) are not loaded.
- **Global switch:** `settings.claudeReplies` (off by default, a switch in Settings → Claude). While it is
  off, every `claude.reply` and `claude.target` press returns `action_failed`. In an imported
  configuration this setting comes off (like `claudeApprovals` in 5.5).
- **Imported** `claude.reply` actions in a configuration come disabled like scripts (K4): they are
  listed on the Mac with their full text, and the user turns them on one by one.
- **Which device:** only devices marked on the Mac. The mark in 5.5 is widened and its name becomes
  "Can Reply to Claude": one mark covers both permission prompts and fixed replies. The device and
  VPN rules below also apply to `claude.target`: an unmarked device or one connected over VPN cannot
  change the target. A press from an unmarked device returns `action_failed`. The key state is the
  same for all connections (protocol.md 8); there is no per-device dimming.
- **VPN:** on a connection that comes over VPN, `action_failed` (same as 5.5); in v1 there is no
  setting that turns it on.
- **The target session is chosen on the host**, not sent from the iPad. Candidates are only
  connected helpers; hook data (5.4) is not used to choose a target, because another user can also
  write to 4318. The default target is the session of the most recently connected helper. If there
  is more than one session, the `claude.target` action (`{ "type": "claude.target" }`, only a press
  from the iPad) moves the target to the next session; the choice is kept on the host, and all
  devices see the same target. When the target session closes, the target returns to the most
  recently connected one. When DeckHost restarts, the helpers reconnect and the default target may
  be random; because the key shows the target and the press goes to what is shown, it does not go
  to the wrong session.
- **It goes to the target you see:** the key's `subtitle` shows the target (`→ deckOS`; for two
  sessions with the same folder name `→ deckOS (2)`); if there is no target, `No open session` and
  `enabled: false`. The host keeps the last target it sent to each connection; if the target has
  changed at the moment of the press, it is not sent, `action_failed` is returned and the new target
  goes out.
- **Timing:** channels give no delivery confirmation; success means "the helper wrote it". If Claude
  is working or waiting on a permission prompt, the message is queued in Claude Code and is read as
  a new instruction when the turn ends; it does not answer the permission prompt. This queue is
  kept by Claude Code, not deckOS; deckOS itself does not accumulate presses (K7). The key's `note`
  says this: "If Claude is busy, it reads this when the turn ends".
- **Rate:** at most one reply per 3 s per session; a press in between is ignored. Holding does not
  repeat. With a Mac confirmation (a key's `confirmOnMac` or "Confirm Typed Text on This Mac") the
  limit is checked when the request arrives and counted again when the text really goes, so
  several approved confirmations cannot burst; one that would exceed it is dropped, not queued.
- **Log:** only "claude.reply sent/failed" and the `controlID`; the text and folder name are not
  written to the log (same as 5.5 and section 11).

**Typed text (`claude.compose`, protocol.md 7.8).** A `claude.compose` key opens a "Write…" sheet on
the iPad or iPhone; the user types or dictates, and the text goes to the target session through the
same helper and frame as a fixed reply. Typing is as strong as sitting at the terminal: Claude reads
it as the user's message and may use tools (its own permission rules still ask, 5.5). So:

- **Two marks:** "Can Reply to Claude" (above) and a second per-device switch "Can Type to Claude"
  (`devices.json` `claudeCompose`), off for a new or re-paired device, shown only as usable while the
  first is on. `settings.claudeReplies` must be on. An imported configuration turns that off (K4).
- **Face ID or passcode on every send:** the remote asks `LocalAuthentication`
  (`deviceOwnerAuthentication`) before each `claude.compose`; without a passcode on the device it sends
  nothing. This covers an unlocked iPad picked up by someone else (section 2). It is enforced by the
  remote app, not by the Mac: a modified app with a stolen device key could skip it, which is T5
  (revoke the device).
- **Confirm on Mac (optional):** a per-device switch "Confirm Typed Text on This Mac"
  (`claudeComposeConfirm`, off by default) and the key's own `confirmOnMac` show the full text in the
  K8 prompt ("Send" / "Cancel", 30 s); after "Send" the device mark, the key and the target are checked
  again, and a changed target sends nothing.
- **Same rules as a fixed reply:** the host checks the key (`claude.compose`, enabled, a key), the
  device marks, not over VPN (no setting turns it on), a target exists and is the one last sent to
  this connection ("It goes to the target you see"), the text rule above, and one message per
  session per 3 s shared with fixed replies. The frame is at most 4 KiB and 1/s per connection. The
  helper checks the text rule again.
- **Answer:** every accepted `claude.compose` gets `claude.composeResult` (sent, or a reason). Success
  still only means "the helper wrote it". The remote keeps one open at a time, never queues or resends
  (K7), and keeps the draft only in memory.
- **Chips:** they are the controlIDs of fixed reply keys; a chip presses that key, so the device
  never sends fixed reply text. Once sent, that text appears in the chat view below like any prompt,
  only for devices that may see the chat. The channel still has no tools; what Claude says reaches the device
  only through the chat view below.
- **Log:** only "claude.compose sent/failed" and the `controlID`; the text and device name are not
  written to the log. The text is not kept on the Mac after it is written to the helper.
- The helper's fixed `instructions` say a message is either a reply defined on the Mac or text typed on
  the paired device.

**From a session (`claude.select`, protocol.md 7.8; Efe's decision 2026-12-12).** "Write to Claude"
in a Claude session's detail (the session list tile) opens the same sheet for that session, with no
`claude.compose` key. This is the one place a device names a target, so:

- **Only a host-given id:** a session row carries `TileRowInfo.channel`, the host's id of the
  session's channel helper, and only while that helper can be a target. DeckHost ties a session id
  to a helper only through the chat socket below (`SessionStart`, a prompt or an answer from a
  process under that helper's Claude Code); hook data on 4318 is still never used to choose. A
  `SessionStart` that arrives before its helper connected is kept in memory for 60 s (at most 8,
  only the peer's verified parent chain and the session id) and matched when a helper connects.
- **`claude.select`:** the host makes that helper the target only if it is still a candidate and the
  connection may type from a session (both device marks, `settings.claudeReplies`, not over VPN,
  `claudeSession.v1`); anything else gets `action_failed` and changes nothing. Like the
  `claude.target` key, the target is the same for every device, and every key and chat follows it.
- **`claude.compose` without `controlID`:** the same checks as typed text from a key, the key check
  replaced by `claudeSession.v1`; Face ID, the device's "Confirm Typed Text on This Mac", "It goes
  to the target you see", the text rule and the 3 s rate are unchanged. The text also names the
  picked helper (`channelID`) and is sent only while that helper is still the target, so another
  device's select or a helper that left never moves it to a different session (`target_changed`).
  A select over the 1/s rate is answered with `action_failed`. The log names "session detail"
  instead of a key.

**Chat view (`claude.chat`, protocol.md 7.9; Efe's decision 2026-12-12).** The "Write…" sheet shows
the target session like Claude Code in a terminal: prompts (typed in the terminal or sent from a
device) and Claude's end-of-turn answers. This sends Claude's words and the user's prompts to the
device, so:

- **Source:** the session hook script (5.4) passes the input of `UserPromptSubmit` (`prompt`),
  `Stop` (`last_assistant_message`) and `SessionStart` (only its session id is read) to
  `run/claude.sock`, the user-only Unix socket of 5.5 (folder
  0700, socket 0600, peer uid checked, the script checks folder and socket owner first), never to
  127.0.0.1:4318, which another user could hold while DeckHost is closed. The script prints nothing.
  Tool calls, tool output and the transcript are not read.
- **Which session:** DeckHost reads the sender's process id from the kernel (`LOCAL_PEERPID`) and
  walks at most 8 parent processes; the event counts only if one of them is the Claude Code process of
  a verified channel helper that can be a target. Others are dropped. A process of the same user
  could fake an event; that user can already change `~/.claude` (section 2).
- **Untrusted text:** the hook input is parsed as JSON; the session id must be letters, digits and
  `-`. Control characters other than line breaks, format characters (bidi, zero width, tags),
  default ignorables and private use are dropped, tabs become spaces, an entry is cut at 2000
  characters and 60 lines. The remote shows it as plain text (no Markdown, links or actions).
- **Kept:** in memory only, the last 20 entries per Claude Code process, deleted when its helper goes.
  Not written to disk or the log. A device's own message is shown at once with its source (`iPad`,
  `iPhone`); the hook's prompt with exactly the same text (or that text inside the channel's
  `<channel ...>` wrapper) within 2 minutes is not shown twice. A new session id for the same
  process (`/clear`, `/resume`) starts an empty chat.
- **Who sees it:** only connections that may type to Claude (both marks, not over VPN) and declared
  `claudeChat.v1`, and only the current target's chat. When a connection may no longer see it, the
  host sends an empty chat. The remote keeps it in memory only and drops it when the connection goes.
- **Setup:** after an update, "Set Up…" rewrites the hook script; `settings.json` does not change
  (the two events are already hooked).

**Known limits.** A session not started with the flag is not a candidate. The chat shows only the
prompt and the last answer of each turn, not tool steps; a turn stopped with Esc has no `Stop` and so
no answer, and "Working..." stays until the next prompt or answer. Any process Claude Code starts
(a tool, a hook) passes the parent check and could add a fake entry; it is display only and cannot
send anything. If channels leave
preview, or if being added to the channel allow list requires plugin packaging, the setup changes.

**Done condition (code PR).** To verify on the Mac: Claude Code starts the stdio MCP server directly
without a shell (the helper's parent process is Claude Code); `--dangerously-load-development-channels
server:deckos` loads the user-scope server; the message is read at once in an idle session and at the
end of the turn in a running session; a reply that arrives while a permission prompt or
`AskUserQuestion` is open is not counted as the answer to that question (the question stays open in
the terminal). If one does not hold, this section is updated before the code PR is opened.

### 5.17 Claude limits via `/usage` and off-Mac usage estimate

The Claude limit tiles (`claude.fiveHour`, `claude.sevenDay`, and `claude.rings`, which shows the
same limits and the session's context from 5.2 as rings) stay current even when no Claude Code
session is open on the Mac; the `claude.offMac` tile shows an estimate of usage outside the Mac
(cloud sessions, claude.ai chats, other computers) (protocol.md 7.6).

- The source is Claude Code's documented interface: the `usage_report` field of the assistant
  message in the output of `claude -p /usage --output-format stream-json` (Agent SDK
  `SDKUsageReport`). `/usage` is a local command: it makes no model request and spends no tokens
  (verified on the Mac on 2026-12-11: `total_cost_usd` 0, `num_turns` 0). An undocumented endpoint,
  cookies or Claude Code's session files are not used; Claude Code itself does the session and the
  network request.
- DeckHost runs the command every 10 minutes, only while the configuration has one of these three
  tiles (the usage endpoint has its own rate limit). If no report arrives, the wait doubles up to
  one hour; the tile shows the last value. A run is cut off at 60 s and at 1 MiB of output (first
  SIGTERM, 3 s later SIGKILL; even if the output pipe does not close, reading ends when the time is
  up); stderr is not read.
- The executable is searched for only in fixed paths (`ClaudeUsageCommand.executableCandidates`:
  `~/.local/bin`, `~/.claude/local`, Homebrew, `/usr/local/bin`, `~/.npm-global/bin`,
  `~/.bun/bin`); no shell, no PATH search, fixed arguments (K3). The working folder is DeckHost's
  Application Support folder (a project's settings are not read). `--no-session-persistence` does
  not write the transcript to disk; `--strict-mcp-config` starts no MCP server (including the
  `deckos` helper in 5.16); `DISABLE_AUTOUPDATER=1` is given to the child; `--settings
  {"disableAllHooks":true}` keeps this run from falling into the session list (5.4) and the
  permission hook (5.5).
- The output is untrusted input: `ClaudeUsageCommand.parse` takes only the `kind` (`session` = 5
  hours, `weekly_all` = weekly; others are dropped), `percent` (clamped to 0-100) and `resets_at`
  (ISO 8601, 2000-2100) fields of the `rate_limits.limits[]` rows; at most 16 rows. Session totals,
  credits and account information are not even decoded. A fake output only corrupts the number on
  screen.
- The tile shows whichever is newer, the status line bridge (5.2) or the `/usage` report.
- **Estimate.** From the rise of the 5-hour percentage between two reports, what the sessions on the
  Mac spent in the same interval (status line `cost.total_cost_usd`, rise per session) is
  subtracted. Dollars per percent are learned only from intervals in which only the Mac spent (at
  least 3% and $0.10); because an interval mixed with off-Mac usage lowers the ratio, the upper
  quartile of the last 24 ratios is used. The ratios (numbers only) are stored in UserDefaults. The
  token estimate is made with the Mac sessions' tokens-per-dollar ratio. All of it is a rough
  estimate at list prices; the plan's real token budget is not published, and percentages are
  integers.
- Only percentages, reset time, pace and estimate numbers go to the iPad; also over VPN.

### 5.18 New Claude Code session from the iPad

A key on the iPad or iPhone opens a new Terminal (or iTerm) window on the Mac, in a folder set on
the Mac, running Claude Code with the deckOS channel (`claude --dangerously-load-development-channels
server:deckos`, what `claude-deck` runs, 5.16), so the reply keys can reach it. Efe's request of
2026-12-12: it comes by default for those who set up replies. It starts a process on the Mac, so it
is a risky change; a Codex review is asked for before merge.

**Action: `claude.newSession`.** `{ "type": "claude.newSession", "folder": "~/Developer/deckOS",
"terminal": "iterm" }`; both fields are optional (no `folder`: the home folder; `terminal`:
`terminal`, the default, or `iterm`). Everything is in the configuration on the Mac (K2); the
iPad only reports the press with a normal `input` (K1 does not change, there is no new message) and
sends no folder, command or app (K3). The Mac page editor sets the folder with a folder chooser on
the Mac.

- **Folder rule** (when loading the configuration): an absolute path, `~` or `~/...`; 1-1024
  bytes; no control characters, so no line break can end the quoted text. At the press DeckHost
  expands `~` and checks that the folder exists and is a folder; otherwise `action_failed`.
- **Fixed command, no shell from the network.** DeckHost writes a new file
  `~/Library/Application Support/deckOS/run/new-session-<random>.command` (folder 0700 of this
  user, not a link; file created with `O_CREAT|O_EXCL|O_NOFOLLOW`, mode 0700) with fixed lines: delete
  itself, `cd -- '<folder>' || exit 1`, the fixed `claude` command, then `exec "$SHELL" -l` so a shell
  stays in the folder. The folder is the only value and is one single-quoted word (`'` written as
  `'\''`): nothing in it is expanded or run. Then Launch Services opens the file with the terminal
  app chosen by bundle ID (`com.apple.Terminal`, `com.googlecode.iterm2`); DeckHost runs no shell
  and sends no Apple Event, so no Automation permission is needed. A script the terminal never ran
  is removed a minute after it was opened (and stale ones at the next press). After "Confirm on
  Mac", the device mark is checked again before the window opens. `claude` is found on the user's
  own `PATH` in the new window, as when they type `claude-deck`.
- **Gates, the same as `claude.reply` (5.16):** `settings.claudeReplies` on (otherwise the key shows
  "Off on the Mac" and is disabled), the device marked "Can Reply to Claude", and not over VPN; else
  `action_failed`. No open session is needed.
- **Rate (K8):** at most one new session per 5 s from all devices together; a press in between is
  ignored. With "Confirm on Mac" the window opens only after "Run".
- **Imported** configurations: the key comes disabled like a reply (K4) and is turned on on the Mac;
  changing its folder or terminal in the page editor also turns it on, because the user then set it
  on the Mac.
- **Key state:** `subtitle` "in <folder name>" (last component of the configured folder, at most 32
  characters, "Home" for the home folder; from the file, no disk access), `note` "Confirm the channel
  prompt on the Mac". The same for all connections (protocol.md 8). No tile (`show`) on the key.
- **Log:** "claude.newSession opened/failed" and the terminal app; not the folder (section 11).

**Known limits.** Claude Code shows the "Development channels" confirmation (and folder trust for a
new folder) at startup; only the local terminal can answer them, and deckOS does not type into the
terminal (5.16), so someone at the Mac confirms once per session. Project settings and hooks in the
chosen folder run as they would if the user started `claude` there; that is why the folder is set
only on the Mac. Whether iTerm runs a `.command` file opened this way is to be verified on the Mac;
success means only that the app accepted the file (an iTerm that does not run it still counts as
sent, and the file is removed a minute later). Terminal stays the default.

**Layout update 3.** The default Claude page has the key (`claudeYeni`, "New Session"). A Claude page
that is still exactly version 2's default gets it at launch (config.md "Layouts after an update");
any other Claude page is left as it is, and the key can be added in the page editor.

### 5.19 Open URL keys (`url.open`)

- The address is in the Mac's `config.json`; the iPad only says "pressed" (K1, K3). DeckHost opens
  it with `NSWorkspace.open`, which hands it to the default browser or the app that owns the scheme.
- Allowed (`Action.openableURL`, checked by the page editor before it saves and again before every
  open): at most 2048 bytes, no spaces or control characters, a scheme of letters, digits, `+`, `-`,
  `.` starting with a letter, something after the colon, and never `file:`. A key never opens a
  local file or folder. An address that fails the rule does nothing and the key reports a failure.
- No permission is needed. "Confirm on Mac" (K8) can be turned on per key like other one-shot keys.
- Import (`preparedForImport`): a `url.open` key whose scheme is not `http`, `https` or `mailto`
  (for example `smb:`, `vnc:` or an app's own scheme) gets "Confirm on Mac" turned on, so a shared
  file cannot mount a share or call an app handler on a press from the iPad without the Mac asking.
- Hidden characters are refused too: C1 controls, no-break space, line and paragraph separators,
  and every Unicode format character (zero-width, bidirectional marks, soft hyphen, byte order mark).
- The Mac's confirm prompt always shows the key's scheme and host (`smb://host`, percent-encoded as
  written) next to its title, so a title cannot hide where the key goes.

### 5.20 Meeting keys (Zoom, Microsoft Teams, Google Meet, Discord)

Mic, camera, raise hand, stop sharing and leave for a call in Zoom, Teams or Meet in a browser,
with live on/off state (config.md "Meetings"). Code: `DeckCore/Meeting.swift` (tables, parsing,
key states), `Apps/DeckHost/MeetingMonitor.swift` (background Accessibility scan and press),
`Apps/DeckRemote/MeetingView.swift` (the page).

- **No local API.** Teams' local third-party control API (WebSocket on port 8124, "Manage API")
  was retired by Microsoft on 30 June 2026; deckOS does not use it or open any port for meetings.
  Zoom has no AppleScript dictionary. All three apps are driven the same way: fixed shortcuts
  (`Meeting.shortcut`) and, where none exists, the app's own button pressed through Accessibility.
  DeckHost already has that permission (section 10); no new permission is asked for.
- **Untrusted input.** The app's Accessibility labels (Zoom: the "Meeting" menu items; Teams and
  Meet: the call window's button titles/descriptions) and the browser window title are written by
  the app or a web page. They are bounded (title 512 bytes, label 200 bytes, at most 400 labels;
  longer ones are ignored, extra ones dropped), titles with control characters are refused, and
  both are only matched against fixed tables. A label that is not in the table, or both labels of
  a pair seen together, leaves the value unknown (nil).
- **What leaves the Mac.** Only `MeetingState`: the app id (`zoom`, `teams`, `meet`, `discord`) and
  five optional booleans (Discord: deafened instead of hand). Never a meeting title, label, URL, meeting code or participant name, so the
  iPad shows nothing a screen-share viewer or a VPN path could not already see (K1, section 9).
- **Meet detection.** Only in a known browser (`Meeting.browserBundleIDs`) whose window title is
  `Meet - abc-defg-hij` (3-4-3 lowercase code), optionally followed by the browser's suffix. A page
  can set any title, so a fake title only shows the meeting keys; the keys send fixed Meet
  shortcuts to that browser, which a web page can already receive from the keyboard.
- **Zoom and Teams in a browser.** A browser window whose title is `<name>'s Zoom Meeting` /
  `Zoom Meeting`, or ends in `| Microsoft Teams`, is read like the app's call window. No shortcut
  is ever sent there (`Meeting.isWeb`): the browser, not the meeting, would get it (Safari's ⌘⇧H
  opens the home page). Only the page's own buttons are pressed through Accessibility.
- **Reading web content.** Chromium browsers show page content to Accessibility only when asked:
  DeckHost sets `AXManualAccessibility` once per browser process, only after it saw a meeting
  window title there. The scan runs off the main queue, at most every second, with a 0.3 s
  per-call timeout, a 0.4 s budget, 4000 nodes and depth 60; it reads button roles only.
- **Never start a share.** There is no "start sharing" key: choosing what to share happens on the
  Mac. `Meeting.shortcut(.share, ...)` returns a shortcut only when the state says a share is
  running, because Zoom's ⌘⇧S both starts and stops one. DeckHost does not send that shortcut
  at all: bringing the app forward takes time, and a share that ends meanwhile would turn the
  stop into a start. It only presses the app's own "Stop Share" item or button, found by a fresh
  read right before the press; without one the key does nothing.
- **No talk hold yet (K7).** The mic key is a plain toggle. A hold-to-talk needs the host to
  end the hold itself (on lift, cancel or a dropped connection) against the same call; until
  that is designed, a hold is not offered, so a drop can never leave a talk mic open.
- **One press at a time.** DeckHost runs meeting presses one after another, each finished (a
  fallback shortcut posted, then 0.3 s) before the next reads the state; a press that never
  finishes frees the queue after 5 s, and more than 4 waiting presses are refused.
- **Leave** is a hold key on the remote (0.6 s) so a stray tap does not end a call. Zoom and Meet
  have no direct leave shortcut; the Mac presses the app's own Leave button.
- **In a call** only while an in-call label is seen (Zoom's audio menu item, Teams "Leave"/"Hang
  up", Meet "Leave call"); a lobby or a closed meeting shows nothing. The Mac reads the
  windows one by one and uses only the call window (and Zoom's menu bar): a Teams window counts
  only when its mic button is in the same window (`Meeting.callWindowState`), because chat and
  team windows also show "Leave"; labels and presses come from that one window.
- **Discord.** A voice channel in the Discord app (`Meeting.discordBundleIDs`) or discord.com in a
  known browser (title `Discord | …` or `… - Discord`). No RPC: Discord's local RPC needs a
  developer app and OAuth token per user and is limited to 50 testers without Discord's approval;
  deckOS opens no socket to Discord. In a voice channel only while "Disconnect" is seen (Mute and
  Deafen are always shown), and only in a window that also has the Mute and Deafen buttons
  (`Meeting.callWindowState`), so a "Disconnect" for a linked account in Settings never counts. Discord
  windows (the app and discord.com tabs) are read last, after every other meeting window, so their
  large tree cannot use up the scan budget. The `hand` key is Deafen there. Discord's Mute and Deafen may be
  switches with a fixed label: for those labels only (`switchTable`) the checkbox `AXValue` (0/1)
  gives the state; any other value is ignored. Menu items are not read in Discord windows, because
  member menus have "Mute" items for other people. Shortcuts: ⌘⇧M and ⌘⇧D, app only (never in a
  browser). Camera, Stop Streaming and Disconnect are AX presses only; there is no stream start.
  Discord's channel, server and member names are never read into the state. Checked on Efe's
  Discord (Turkish UI, December 2026): Mute and Deafen are switches with fixed labels, Disconnect is a
  labelled button; the camera and stream toggles carry no label, so the Camera key is off (Unknown)
  and Stop Streaming never lights in Discord until they do.
- **Language.** Labels are English only for now (Discord: English and Turkish); in another UI language the keys still work but
  the state shows as unknown. Meet's labels were checked on a real call (Safari, December 2026);
  the Zoom and Teams web labels are not yet, so they may show as unknown until checked.

### 5.21 Antigravity page

The Antigravity page shows `antigravity.rings` (from `agy usage --json`) alongside
`antigravity.sessionList`, `antigravity.today` and optional `antigravity.tokenRate` (protocol.md
7.6) from Antigravity's documented command hooks (`~/.gemini/config/hooks.json`), following the
same display-only model as the Codex page (5.15, K1):

- Usage limits for `antigravity.rings` come from the user's own `agy` CLI run as `agy usage --json`
  every 5 minutes (doubling on failure up to 1 hour), only while the configuration has an
  `antigravity.rings` tile. No credentials or auth files are read by DeckHost; `agy` handles its
  own session.
- The executable is searched for only in fixed paths (`AntigravityUsageCommand.executableCandidates`:
  `~/.local/bin/agy`, Homebrew, `/usr/local/bin/agy`, `~/.npm-global/bin/agy`, `~/.bun/bin/agy`);
  no shell, no PATH search, fixed arguments `["usage", "--json"]` (K3). The working folder is
  DeckHost's Application Support folder; a run is capped at 60 s (SIGTERM, 3 s later SIGKILL) and
  1 MiB of stdout, and stderr is not read.
- Output is untrusted input: `AntigravityUsageCommand.parse` decodes only `status`, `command.name`,
  `command.data.groups[].name`, and each bucket's `id`, `window`, `remaining_fraction` (clamped to
  `0...1` and converted to used percent) and `reset_time` (ISO 8601, 2000-2100); capped at 8 groups
  and 16 buckets per group. Response text, descriptions, conversation IDs and token totals are
  never decoded. Only percentages, reset times and pace go to the iPad, display only (K1).
- Antigravity runs `~/Library/Application Support/deckOS/bin/deckos-antigravity-hook` (0700, text
  fixed in DeckCore `AntigravityHooks.script`) on `SessionStart`, `PreInvocation`, `PostToolUse`,
  `PostInvocation` and `Stop`. The script reads the hook input (at most 1 MiB), keeps only
  `conversationId` (or `session_id`, `[A-Za-z0-9-]`, 1–64), the event name, the last path
  component of the first `workspacePaths` entry (or `cwd`), `modelName` (or `model`,
  `[A-Za-z0-9._ -]`, 32 characters) and, on `PostInvocation`, numeric token counts. When
  `PostInvocation` stdin carries no token fields, it reads only the first 512 bytes of the latest
  `PLANNER_RESPONSE` line from `transcriptPath` (only when it is a regular non-symlink file under
  `~/.gemini/` with no `..` segment and `step_index >= initialNumSteps`), extracting only `model`,
  `input_tokens`, `cache_read_tokens` and `output_tokens`. It posts those fields with the time it
  ran to `http://127.0.0.1:4318/v1/antigravity/hooks` (curl, 2 s limit). It never reads prompts,
  tool arguments, `content`, `thinking`, `tool_calls`, `lastUserInput` or `transcriptPath` itself
  into the output, prints `{}` and always exits 0, so it never blocks or steers a turn.
- DeckHost's listener applies the same Host, method and content type checks as the Claude and
  Codex hooks routes (5.3, 5.15). `AntigravityHook.parse` decodes only those fields; anything of
  the wrong type or out of range is dropped. Any local process can post, so a fake post only
  changes what the Antigravity tiles show. Session ids stay on the Mac; the iPad gets only the
  folder name, state, durations, model and token counts. Memory only.
- The `deckos` hook group is added to `~/.gemini/config/hooks.json` only from the setup window,
  after the diff is shown and the user presses the button, using `SafeFileWrite` (5.2, 5.15):
  the file must still have the text shown, a 0600 backup first, the user's own hook groups and
  keys stay, and earlier deckOS entries (commands under `deckOS/bin/deckos-antigravity-`) are
  replaced.
- The Antigravity page is added to `config.json` once, when DeckHost finds Antigravity at fixed
  install paths (`AntigravitySetup.installCandidates`: `/Applications/Antigravity.app`,
  `/Applications/Antigravity IDE.app`, `~/.gemini/antigravity`, Homebrew/local `agy`; no shell,
  no PATH search, K3), with a backup first (config.md "Antigravity page"); it adds display tiles
  only, no action. An untouched earlier Antigravity page (`antigravity.tokenRate`) is upgraded
  once to `antigravity.rings` with a backup first.

### 5.22 Final Cut Pro

Final Cut's editor keys are fixed Mac keyboard shortcuts (`FinalCutKey`), accepted only when the configured
Final Cut page is on screen, the Mac has already granted Accessibility, and Final Cut is frontmost.
DeckHost rechecks the frontmost bundle ID and posts both key events to that process ID. It never activates
or launches an app for one of these keys. The iPad chooses a control ID, including for jog steps, and
cannot choose the target, shortcut, or repeat count (K1, K3). Input uses the existing key down rate limit
(K8). No project data, files, or UI state are read.

## 6. Key and data storage

| Data | Place | Protection |
|---|---|---|
| Host private key | Mac Keychain (section 4.1) | Not synchronized; with the team signature (Developer ID, Xcode Run) the data protection Keychain, `keychain-access-groups` and `AfterFirstUnlockThisDeviceOnly`; in an unentitled build the login Keychain and an access list open only to DeckHost |
| Device list | `~/Library/Application Support/deckOS/devices.json` | File `0600`, folder `0700`; public keys and the per-device "Can Reply to Claude", "Can Type to Claude" and "Confirm Typed Text on This Mac" marks (sections 5.5, 5.16) |
| Configuration | `~/Library/Application Support/deckOS/config.json` | `0600`; `schemaVersion` field |
| Configuration backups (page editor) | `~/Library/Application Support/deckOS/backups/config-*.json` | Files `0600`, folder `0700`; the 10 newest are kept; made before the editor's first save of a run |
| Device private key | iPad Secure Enclave | Non-exportable, `ThisDeviceOnly` |
| Pinned fingerprint, `hostID`, address | iPad Keychain | `AfterFirstUnlockThisDeviceOnly` |
| Push token (section 5.11) | `~/Library/Application Support/deckOS/push-auth` (ready `Authorization` header line) | File `0600`, folder `0700`; only for scripts on this Mac |
| OBS WebSocket password (section 5.12) | Mac Keychain, service `com.efegunay.deckos.obs` | Like the host key (section 4.1): data protection Keychain, access group, `WhenUnlockedThisDeviceOnly`; login Keychain in an unentitled build; not written to config.json |
| Cache (layout, icons) | iPad Caches | Not secret; contains no action definition |

## 7. Network surface and limits

- The host listens only while there is at least one paired device or pairing mode is open.
- Source address filter (defense in depth, not a replacement for authentication): by default only
  loopback, link-local (`169.254/16`, `fe80::/10`) and addresses in a prefix directly attached to
  one of the host's physical network interfaces (Wi-Fi, Ethernet) are accepted. This way global IPv6
  addresses at home also work, but routed remote addresses do not get in. VPN interfaces (`utun*`)
  and the ranges that belong to them (for example `100.64.0.0/10`, `fd7a:115c:a1e0::/48`) are
  rejected by default. A rejected connection is closed before TLS. For VPN see section 9.
  Implementation (Phase 5): `SourceAddressFilter` (DeckCore, tested on Linux) decides on every
  connection by the Mac's current interface prefixes (`getifaddrs`). Physical interfaces are `en*`
  and `bridge*`; VPN interfaces are `utun*`, `ipsec*`, `ppp*`, `tun*`, `tap*`, `wg*`. An
  IPv4-mapped IPv6 address counts as IPv4. A VPN range takes precedence over a physical prefix that
  overlaps it: a VPN address is never counted as local. A source whose name is not resolved or that
  cannot be parsed is rejected. The listener also does not listen on cellular interfaces, and on
  VPN (`other`) interfaces while the setting is off.
- Connection, frame size, message rate and time limits are in the table in protocol.md section 2.
  Unauthenticated half-open connections are at most 8; any more are closed at once.
- The Bonjour TXT record carries only `hid` and `pv`.

## 8. Mixr local API

- Unix domain socket `~/Library/Application Support/Mixr/control.sock`; folder `0700`, socket
  `0600`. No network port.
- On every connection, Mixr reads the peer uid with `getpeereid` (`LOCAL_PEERCRED`); if it differs
  from its own uid, it closes. Other processes of the same user are out of scope (section 2): Mixr
  only changes the volume level and the output device anyway.
- Mixr is ad-hoc signed; so authentication by the peer process's signature is not reliable and is
  not used.
- The API contains only typed commands (protocol.md section 9); it takes no file path, command or
  script. Values are clamped with Mixr's existing `AppVolume.clampedVolume` rule.
- DeckHost connects only to a socket that belongs to its own user (`lstat`: a socket, and its owner
  is the same uid). The `appID`/`outputUID` it sends come from the configuration on the Mac (1...512
  bytes, no control characters); the only thing from the network is the number clamped to 0...1
  (K3).
- Mixr-side limits: line 64 KiB, at most 4 clients, a client that does not read is closed at 1 MiB,
  if `hello` does not come first the connection closes. Another live socket or a file that is not a
  socket is not deleted.
- Spectrum (2026-12-16, Efe): the API can return the spectrum of one playing app (protocol.md 9.2 `spectrum.*`).
  This is data derived from audio leaving Mixr, so it is kept narrow: only 48 band levels (one byte each), never
  samples; about 20 frames a second, only to the connection that holds the lease; a lease of at most 10 s that
  must be renewed, ends with the connection, and with none left the tap is removed (nothing runs while no iPad
  shows the page). Same gates as other taps: a playing app and the audio capture permission. DeckHost asks only
  for FL Studio (its app ID from Mixr's own list, matched by FL Studio's bundle ID, never a value from the
  network), only while a connection that shows the FL Studio page holds the EQ header (protocol.md 7.5), and
  never for a connection over VPN. On the iPad the levels are display only (K1); Mixr's frames are untrusted
  (count and range checked, else dropped).
- Microphone (2026-12-11): the API can mute and unmute the system input device. A process of the
  same user can do this; it cannot read the microphone's audio, only change its mute setting. A
  push-to-talk hold is a lease: at most 10 s; the microphone is muted again if it is not renewed,
  in every case at the end of 60 s, when the connection closes, on wake from sleep, or when the input
  device changes. Late renewals of the same press cannot reopen an ended hold (absolute mute, wake,
  device change); only a new press (`holdID`, protocol.md 9.2) opens it. The iPad
  triggers this action only with a key defined on the Mac (K2); no value comes from the network.

## 9. Remote access (VPN)

Added in Phase 5; the setting on the Mac is off by default:

- Only through the user's own VPN (for example Tailscale). Port forwarding, UPnP, NAT punching or a
  third-party relay server is not used and is not recommended.
- Authentication is independent of the network path (section 4); over VPN the same pinning and
  device key are used, and no extra security layer is needed.
- While the "Allow Access over VPN" setting on the Mac is off, connections coming from VPN
  interfaces are rejected (section 7). When it is turned on, the prefixes of `utun*` interfaces
  (`100.64.0.0/10` and `fd7a:115c:a1e0::/48` for Tailscale) are added to the source filter.
- On connections coming over VPN, shell and AppleScript actions do not run by default
  (`action_failed`, log entry on the Mac). Typed actions (Mixr, open app, shortcut, Shortcuts) run.
  The user can turn this on on the Mac with a separate "run scripts on remote connections" setting
  (decision 2026-12-10).
- Claude Code permission prompts are not shown to an iPad connected over VPN and an answer from
  there is not accepted; in v1 there is no setting that turns this on (section 5.5).
- Implementation (Phase 5): the settings are `settings.allowVPN` and `settings.allowScriptsOverVPN`
  in `config.json`; on import both come off (K4). "Allow Access over VPN" is turned on from the
  menu, "run scripts on remote connections" only from the file. The source filter marks the
  connection as VPN (`HostConnection.overVPN`); on this connection script controls appear disabled,
  and if pressed, `action_failed` is returned. When the setting is turned off, open VPN connections
  are closed at once.
- The host listens on fixed TCP 48590 (protocol.md 2). The port opens only on the Mac's own
  interfaces; opening it to the internet needs the user's router settings, deckOS does not do this,
  and the filter already rejects internet addresses.
- The remote address the remote stores (QR `a` or manual) only says where to connect. Even if a
  fake address or DNS response makes the remote open a connection to an attacker, pinning (4.1)
  cuts the TLS. Pairing over VPN is the same: seeing the QR and approval on the Mac are required.

## 10. Permissions

### macOS (DeckHost)

| Permission / setting | Why | How |
|---|---|---|
| Local Network (macOS 15+) | Listening and Bonjour; sending to an OSC target on the home network (section 5.13) | `NSLocalNetworkUsageDescription`, `NSBonjourServices` = `_deckos._tcp` |
| Accessibility | Sending shortcut and media key events, moving a window to another display (section 5.1) | TCC; if the setting is missing, the key shows a "Permission needed" badge |
| Automation (Apple Events) | AppleScript; play/pause in Music and Spotify (section 5.1), per target app | `NSAppleEventsUsageDescription` and the hardened runtime entitlement `com.apple.security.automation.apple-events` |
| Calendars | Calendar tile (section 5.9), read only | `NSCalendarsFullAccessUsageDescription`, entitlement `com.apple.security.personal-information.calendars` |
| Keychain | Host key | Its own items; no extra entitlement |
| Hardened runtime | Notarization and against code injection | On |
| App Sandbox | Off | Sending events with Accessibility, arbitrary Apple Events and shell actions do not work with the sandbox. This makes K1-K8 more important. |

The setup window (first launch with no paired device, or Settings → General → Setup Assistant → "Open…") shows each
permission's live state and asks for it only when the user presses its button. Automation is checked
against loginwindow with `AEDeterminePermissionToAutomateTarget` (asking only on the button).

DeckHost does not ask for audio capture permission; audio is in Mixr.

DeckHost does not ask for the Home (HomeKit) permission; that is in DeckHome (section 5.14):
`NSHomeKitUsageDescription`, the `com.apple.developer.homekit` entitlement, development profile.
MIDI and OSC ask for no extra permission (if OSC goes to a local network address, DeckHost already
has the macOS 15+ Local Network permission).

### iPadOS (DeckRemote)

| Permission | Why | How |
|---|---|---|
| Local Network | Bonjour and connection | `NSLocalNetworkUsageDescription`, `NSBonjourServices` = `_deckos._tcp` |
| Camera | Pairing QR | `NSCameraUsageDescription` |

## 11. Logs

- `os.Logger` is used. The pairing secret, QR content, `nonce`, signatures, `cb`, private keys and
  script content are never written to the log.
- Failed authentication, pairing rejection, limit violations and a connection attempt by a revoked
  device are written to the log with the source address (device name `privacy: .private`).

## 12. Implementation and review rules

- When pairing, authentication, listener, action runner, Keychain and Mixr socket client code is
  added, its paths are written under CLAUDE.md "Risky areas". Every PR that touches this code gets
  an extra Codex review before merge, per rule 4 of the project instructions
  (`.claude/lead-instructions.md`, rule 4).
- Claude Code permission prompts (section 5.5): the allow list, permission mode, `summary` and URL
  rule, character marking and `canAllow` rules are covered in DeckCore (`ClaudePermissionRequest`)
  with Linux tests; the socket server and script are written under CLAUDE.md "Risky areas".
- Fixed reply to Claude (section 5.16): the text rule, target choice and its order, the "target
  changed" check, and the setting/device/VPN gates are covered in DeckCore with Linux tests; the
  helper mode and the socket server are written under CLAUDE.md "Risky areas".
- Cryptography is done with CryptoKit; on Linux, `swift-crypto`, which gives the same API, is used
  for DeckCore tests (linked only on Linux). We do not write our own cryptographic primitives. The
  host certificate is built as DER in DeckCore (`HostCertificate`); the signature is made by the
  host key in the Keychain; the private key does not pass through DeckCore.
- Phase 2 (thin slice) status: pairing, authentication, pre-authentication limits, the `key` `down`
  rate limit and the held key record are implemented. Of the source address filter (section 7), only
  the part that does not listen on VPN and cellular interfaces exists (`prohibitedInterfaceTypes`);
  the prefix check was added in Phase 5, and the `icon.request` byte budget (32 MiB/min per
  connection) in Phase 7. The fader/rotary rate limit (30/s per control) and the record of a dragged
  fader were added in Phase 4. The WebSocket path (`/v1`) is not checked on the host. Because the
  WebSocket message limit is a single value per connection, frames up to 1 MiB are buffered before
  authentication too, then the connection closes with the 8 KiB check. The data protection Keychain
  for the host key needs the `keychain-access-groups` entitlement; it was added in Phase A (signed
  distribution) (sections 4.1, 14).
- Phase 3 (basic actions) status: the `app.open`, `keyboard.shortcut`, `shortcuts.run` and `system`
  actions work (`Apps/DeckHost/ActionRunner.swift`). Shortcuts and `pmset` follow K8's 30 s,
  single-run and at-most-4 limits (`RunningActions`). "Ask for confirmation on Mac" is a
  non-blocking alert window; the default button is "Cancel", and if there is no answer in 30 s, it
  is cancelled. The Accessibility permission is read every second; if it is missing, the related
  keys are disabled and have a "Permission needed" badge (section 10). The Automation permission
  cannot be read without asking, so it is counted as granted; macOS asks on first use. The
  configuration is reloaded from the panel or Settings; held keys whose action changed are cancelled (protocol.md
  6.4). Format: [config.md](config.md).
- Phase 5 (pages, media keys, remote access) status: page keys change the view per connection and run
  nothing on the Mac (section 5, protocol.md 7.3). Media keys (`media.key`: play/pause, next/previous,
  volume up/down/mute) send the Mac keyboard's system event and need the Accessibility permission;
  only "pressed" comes from the network (K3). The source address filter (section 7) and VPN access
  (section 9) are implemented.
- Phase 6 (dynamic pages) status: app and audio pages, menus, moving to a display, normal quit and
  Music/Spotify play/pause are implemented per section 5.1 (`DeckCore/DynamicPages.swift`,
  `Apps/DeckHost/DesktopMonitor.swift`, `WindowMover.swift`). The optional `display` field of
  `app.open` matches by display name; if there is no matching display, the app is only opened.
- In DeckCore (Linux CI) there are at least these tests: `enc` and `T_pair`/`T_auth` test vectors;
  a message that is not allowed before authentication closing the connection; size and rate limits
  (including `up`/`cancel`/`end` never being dropped); `cancel` being applied when the layout changes
  while a key is held; the source address filter;
  rejection of out-of-range and non-numeric values; unknown `controlID`; `stale_layout`;
  `cancel` on a dropped connection; imported script actions coming disabled.

## 13. Mapping of the security notes in the plan document

Source: "deckOS: brief review and development plan", Security and Permissions sections.

| Plan note | Where it is covered |
|---|---|
| Shell and AppleScript can be triggered from the network; "encrypted traffic" is not enough, a concrete design is needed | Section 3 (K3, K4, K8), section 5 |
| The Mac's certificate fingerprint inside the QR during pairing | Section 4.2 step 2 |
| Certificate pinning with TLS | Section 4.1 |
| A revocable key per device | Section 4.2 steps 3 and 8, section 4.4 |
| The iPad only sends "key X pressed", never command text; commands live on the Mac | K1, K2; protocol.md section 6. The one exception: yes/no to the Claude Code permission prompt that the Mac opens (section 5.5) |
| Code is under "Risky areas", extra review per project rule 4 | Section 12 |
| For AppleScript, Automation permission per target app and `com.apple.security.automation.apple-events` | Section 10, macOS |
| iOS Local Network permission (`NSLocalNetworkUsageDescription`, `NSBonjourServices`) | Section 10, iPadOS |
| Shortcut key needs Accessibility | Section 10, macOS |
| Remote access later, a design that can work with a VPN (like Tailscale) | Section 9; protocol.md section 10 |
| Mixr owns the audio, Deck sends commands | Section 8; protocol.md section 9 |

## 14. Decisions (2026-12-10, Efe)

- Distribution signing: DeckHost is signed with Developer ID and notarized; DeckRemote is signed
  with the same paid Apple Developer account (an app installed on the iPad with a free account
  expires in 7 days). So the host key is kept in the data protection Keychain (section 4.1); the
  ad-hoc fallback path is for local development only. macOS permissions are kept across updates.
- Implementation (2026-12-11): `scripts/install-host.sh` archives, exports with Developer ID, signs
  the .dmg, notarizes with `notarytool`, staples, and has Gatekeeper assess it; it does not install
  if the signature is not Developer ID or if there is no access group. Moving from an Apple
  Development copy needs `--new-identity` once: macOS permissions are reset only for DeckHost
  (`tccutil reset All com.efegunay.deckos.host`), and the iPad pairs again once (section 4.1
  migration). The notarization credentials live in the `notarytool` profile in the Mac's Keychain,
  not in the repo. Steps: [release.md](release.md). `scripts/install-remote.sh` installs DeckRemote:
  it signs with the team's development profile, and does not install if the profile's team is
  different or if it expires in less than 30 days (free account).
- TestFlight (2026-12-11): `scripts/testflight.sh` archives DeckRemote, exports it with App Store
  Connect signing (Apple Distribution, made by Xcode) and uploads it. Builds are marked internal
  testing only (`testFlightInternalTestingOnly`): only team members in App Store Connect can install
  them, with no public link. `--external` (2026-12-12) sets it to false, only when asked, so the
  build can also go to an external group or public link; Apple's Beta App Review checks the first
  build of each version, and the user adds it to the group by hand. It runs only on the Mac, in
  the user's session, with the Xcode account or an App Store Connect API key passed to `xcodebuild`
  by path; the key is never in the repo, in CI secrets or on the CI runner (the `deckci` user has
  no signing identity). The build keeps the
  bundle ID and team, so the iPad's Keychain items (device key, pinned fingerprint, section 6) stay.
  `ITSAppUsesNonExemptEncryption` is false: DeckRemote uses only the system's standard
  cryptography.
- "Ask for confirmation on Mac" (K8): off by default, on only for irreversible system actions.
- Script actions do not run on remote access by default (section 9).
- Claude Code permission from the iPad (section 5.5): the design is approved; the command text is
  visible on the iPad, off over VPN, prompt lifetime 60 s, allow for this one time only, Codex
  review before merge. Added after review (stricter): the tool allow list; file tools can only be
  denied from the iPad (Efe, 2026-12-10); no "Allow" for a truncated request or one that contains
  non-ASCII characters; routing only in `default` and `acceptEdits` modes; the devices that can
  answer are marked one by one on the Mac.
- Phase C (2026-12-11): Efe uses HomeKit; Home Assistant, Spotify Web API and Plex are outside the
  plan for now. Because HomeKit cannot be signed with Developer ID, DeckHome is signed with the
  development profile (section 5.14). Pushed Values, OBS and OSC connect only to this Mac or to local
  addresses; there is no new listener open to the local network.
- Fixed reply from the iPad to Claude (section 5.16, Efe 2026-12-11): through Claude Code channels;
  the replies are `claude.reply` actions defined on the Mac (K1 does not change), free text later and
  with a separate design.

### 14.1 Restart after a crash (2026-12-11)

- While "Open at Login" is on, DeckHost runs as a per-user launch agent (`SMAppService.agent`, the
  plist is in the app bundle at `Contents/Library/LaunchAgents`): `RunAtLoad`, `KeepAlive` =
  `SuccessfulExit: false`, `ThrottleInterval` 10 s, Aqua session only. If DeckHost crashes or is
  killed, launchd reopens it; a normal quit (menu, ⌘Q, SIGTERM) exits with 0 and stays closed. There
  is no root, no new entitlement and no new permission; the Keychain key and pairings do not change
  because they stay in the same signed binary. The previous `SMAppService.mainApp` registration is
  moved to the agent once.
- Single copy: when the installed copy is opened and another DeckHost is still running, it waits at
  most 5 s, and if that one keeps running, it exits with 0 (the agent copy too; launchd does not
  loop). A copy opened outside launchd while the agent is on (the switch was just turned on, or it
  was opened from Finder after ⌘Q) exits if, after it opens, launchd's copy is running or
  `/bin/launchctl kickstart gui/<uid>/com.efegunay.deckos.host.agent` starts it; if it cannot start
  it, it stays (DeckHost is never lost, only that session is unprotected). `launchctl` runs with
  fixed arguments, without a shell (K3). When the switch is turned off, the agent copy first opens a
  new plain copy with Launch Services, then deletes the registration. If an agent that was later
  approved in System Settings is opened while a plain copy is running, it exits; protection starts
  at the next launch. A copy run from Xcode does not fall under these rules.
- The `DECKOS_LAUNCH_AGENT` environment variable only chooses which copy stays; it grants no
  authority.
- A freeze (the main queue hangs but the process lives) is not restarted; a separate watcher is
  needed for that. The known source of freezes, window moving, was bounded in section 5.1.

### 14.2 Distribution as a .dmg and in-app updates (2026-12-11)

- `scripts/release-host.sh` (on Efe's Mac) builds with `install-host.sh` (Developer ID, notarized,
  stapled .dmg), signs the .dmg with an EdDSA (ed25519) Sparkle key and writes a one-item feed
  (`appcast.xml`) that is signed too. Both go to a release of this repo, which must be public
  (open source, Efe 2026-12-11): Sparkle cannot download from a private repo without a token, and a
  token in the app would be readable by anyone with the .dmg. The binary holds no secret (the team
  ID is public; keys are made on each Mac).
- DeckHost (Sparkle 2.10.1, pinned in `project.yml`) reads only
  `https://github.com/efegunay/deckOS/releases/latest/download/appcast.xml` (HTTPS,
  `SUFeedURL`). `SURequireSignedFeed` and `SUVerifyUpdateBeforeExtraction` are on: a feed or a .dmg
  that does not verify is refused before it is opened. Sparkle checks the download's EdDSA
  signature against the installed copy's `SUPublicEDKey`, not the new one's; the only other path
  it accepts is a download signed with the same Apple code signing identity as the installed app
  (its key rotation path), which needs our Developer ID private key. A GitHub account takeover
  alone can therefore not ship code.
- The private key lives only in Efe's login Keychain (Sparkle `generate_keys`), plus one offline
  backup in his password manager. It is never in the repo, CI or the app. The key is the trust
  anchor: Sparkle accepts an update with a valid EdDSA signature even if the new app is signed
  another way, so a leaked key plus write access to the release repo would ship any code. Installed
  copies check the signed feed only with their own key (the Developer ID path exists only for the
  archive), so a rotation release must be signed, feed and .dmg, with the OLD key while its app
  carries the NEW public key; only the release after it uses the new key. `release-host.sh` cannot
  do that (one key for both); it is a manual step, to be scripted when needed. If the key is lost,
  installed copies stop getting updates until a .dmg with a new key is installed by hand.
- The public key is put into the build from the Keychain by `install-host.sh`; `release-host.sh`
  stops if it cannot read it and checks that the app inside the .dmg carries it. A copy built
  without it (no key on that Mac), a Debug build, and a copy outside an Applications folder never
  update themselves (`AppUpdater.swift`).
- Sparkle checks once a day and asks before it installs (`SUAutomaticallyUpdate` and
  `SUAllowsAutomaticUpdates` off, so its alert has no "install automatically" box). A daily alert
  does not take focus; only "Check for Updates…" (Settings → General) brings it to the front. The update
  keeps the bundle ID and the Developer ID designated requirement, so the host key (keychain access
  group, section 4.1), the pairings and the macOS permissions stay; no re-pair. After the update
  Sparkle opens the app again; with "Open at Login" on, that copy hands over to launchd's
  (section 14.1).
- The build number is the commit count of `main`, so every release is newer than the last one.
