# Handoff: Logic PR2, full names, exact dB and tempo via Accessibility

For Codex (or any agent). Read `AGENTS.md`, `CLAUDE.md`, `docs/integrations-design.md` and the Logic sections of
`docs/protocol.md` 7.5 and `docs/security.md` 5.13 first. Answer the owner (Efe) in Turkish.

## State (2026-12-13)
- PR1 (Mackie Control mixer, mockup B) merged as #124. Code: `Packages/DeckCore/Sources/DeckCore/LogicPro.swift`,
  remote `Apps/DeckRemote/LogicMixerStrip.swift`, `LogicTransportBar.swift`, `FLMixerView.swift` (`MixerSlots.logic`),
  host `Apps/DeckHost/OutputSender.swift` ("deckOS Logic" port pair), `HostServer.swift` (`onLogicReceive`,
  `broadcastLogic`, meter timer).
- PR #125 (open, branch `claude/logic-bundle-id-1797162006`): Logic Pro Creator Studio 13 runs as
  `com.apple.mobilelogic`; adds `LogicPro.bundleIDs` and `DynamicPageKind.appBundleIDs`. Merge it first.
- This branch (`claude/logic-accessibility-*`, based on #125) holds a started, compiling but UNTESTED and
  UNWIRED DeckCore part: `Packages/DeckCore/Sources/DeckCore/LogicAccessibility.swift` and
  `HostCore.logicAX` (in `HostSession.swift`). Review it; change freely.
- Efe chose: no track colours ("Renksiz, tek ton"): Logic's AX tree has no colour anywhere.

## Goal
While the Logic page is shown and Logic Pro's Mixer window is open, strips show Logic's full track names and the
exact dB Logic shows, Stereo Out its exact dB, and the transport bar Logic's tempo and time signature. Without
the Mixer window (or Accessibility) everything stays as PR1 (Mackie Control values).

## What Logic's AX tree looks like (dumped read-only on Efe's Mac, Logic 13.0.1, Turkish locale)
```
AXToolbar "Control Bar"
 AXGroup "Transport Display"
  AXSlider "Tempo" AXValue=120 AXValueDescription=120 Min=5 Max=990
  AXPopUpButton "Time Signature" AXValue=4/4
  AXPopUpButton "Key Signature" AXValue=C Major
AXLayoutArea "Mixer"
 AXLayoutItem (AXRoleDescription "channel strip group", AXDescription = full name, NO AXIdentifier)
  AXTextField "name" AXValue=Deluxe Classic          (full name, not shortened)
  AXButton/AXSwitch "mute" / "solo" AXValue=off
  AXSlider "volume fader" AXValue=173 AXValueDescription="0,0 dB" Min=0 Max=233
  AXTextField "volume fader level" AXTitle="volume fader level, 0,0 dB"
  AXSlider "pan" AXValue=0 Min=-64 Max=63
  AXButton "peak level meter" AXValue="signal clipping off"   (no live meter values anywhere)
 AXLayoutItem "Stereo Out": same, plus "bounce" switch and "channel mode"; no solo
 AXLayoutItem "Master": name, mute, "dim" switch, fader; no pan, no solo
```
The labels above are English although the Mac is Turkish; the decimal sign follows the locale ("0,0 dB").
Strip kind: has a "dim" switch = master, has a "bounce" switch = output (Stereo Out), else track.
The Mixer's track strips follow the Mixer view (Single/Tracks/All); Mackie Control banks follow the track list.

## Work left
1. DeckCore (`LogicAccessibility.swift`, `LogicPro.swift`):
   - In `logicControl`: use `logicName(i)` for `.logicVolume` title and `.logicSelected`, `logicDB(i)` for the
     subtitles (strips and `.logicMaster`), and put `logicAX?.tempoText` on `.logicTransport(.click)`'s subtitle
     (only while `view.showsLogicLevels`, like the position on `.play`).
   - `expireLogic` should also clear `logicAX`.
   - New test file `Packages/DeckCore/Tests/DeckCoreTests/LogicAccessibilityTests.swift`: dB parsing
     ("0,0 dB", "-6.2 dB", "\u{2212}12,5 dB", "-∞ dB", "+3,5 dB", junk, NaN, too long), tempo text (120, 98.25,
     out of range, NaN, bad signature), cleaning (control/format characters, length cut, 10 000 strips cut to
     `maxStrips`), name used only when the first letter matches the LCD name (or LCD empty), bank offset
     (`bank * 8 + i`), dB from AX unless the fader was moved/touched from deckOS since the reading, Stereo Out
     dB, `expireLogicAX` after `maxAge`, `receiveLogicAX(nil)` falls back to PR1 values.
2. DeckHost: new `Apps/DeckHost/LogicAXReader.swift`, modelled on `MeetingMonitor.swift` (AX off the main
   thread, `AXUIElementSetMessagingTimeout` 0.5 s, `AXIsProcessTrusted` check, never performs actions or sets
   values). Every `LogicAccessibility.interval` (1 s) while `core.wantsLogicAX` and a remote shows the Logic page:
   find the Logic pid (either bundle ID), walk its windows to the AXLayoutArea whose description/title is "Mixer"
   (limit depth and element count), build `LogicAXSnapshot`, then on the main actor call
   `core.receiveLogicAX(_:now:)` and broadcast (`broadcastLogic`) if it returns true. No Mixer found = nil.
   Call `core.expireLogicAX(now:)` from the host tick.
3. Remote: `LogicTransportBar.swift` shows the `.click` subtitle (tempo) next to the position; remove the
   "Mackie Control has no tempo" comment.
4. Docs: protocol.md 7.5 (names/dB/tempo from AX, subtitle on the metronome key) + changelog row; security.md
   5.13 (Logic's window via Accessibility: untrusted, bounded, display only); config.md "Logic Pro Mixer" (open
   the Mixer window for full names and exact dB); CLAUDE.md risky list: add `DeckCore/LogicAccessibility.swift`
   and `Apps/DeckHost/LogicAXReader.swift`.

## Rules
- Tests are locked: do not edit existing test files; add new ones.
- Acceptance: `swift test --package-path Packages/DeckCore` (in the cloud: the docker command in CLAUDE.md);
  CI `DeckCore (Linux)` and `Apps (macOS)` green. Risky area (untrusted UI input): needs a second review.
- Branch/commit/PR names: Conventional Commits (`feat: show Logic names, dB and tempo from its window`).
- Merge only on Efe's explicit OK.
- Not in scope: colours, meters from AX, sends/inserts (PR3), changing Logic through AX.

## Still to verify on real Logic (Efe's Mac, DeckHost now at main 69a4e57)
Logic > Control Surfaces > Setup > New > Install > Mackie Control, ports "deckOS Logic". Then check: MCU dB curve
(guess in `MackieControl.curve`; AX dB makes it matter less), V-Pot pan step, Go to Start (Stop twice), bank
clamp at the last track, upper LCD row = names, and that `bank*8+i` lines up with the Mixer's track strips.
