# App integrations: design rule

Every integration with a Mac app (FL Studio now; Logic, Ableton, Final Cut and others later) follows
this page, so a new one is a list of blocks and commands, not a new design. The test for each control:
**is it faster or better here than with the mouse?** If not, it does not go on the screen.

Status: FL Studio's mixer is the first integration; Ableton Live's mixer the second, on the same strips
(`MixerSlots` in the remote); Logic Pro's the third, through Mackie Control, with the strip in Logic's own order
(`LogicMixerStrip`). "In use" below means it is built there; "planned"
means agreed but not built or tried yet. Change this page when trying it shows something else.

## Principles

| # | Principle | Status |
|---|---|---|
| 1 | **The screen follows the work.** The app in front chooses the page; the selected channel or plug-in comes forward by itself. The user does not look for things in menus, and the page never changes under a finger. | App in front: in use (App tab). Selected track: in use (large meter). Plug-in: planned |
| 2 | **Only what touch does better:** several faders at once, knobs, pads, transport with one hand. Plain menu commands stay on the Mac, except a few shortcuts used all the time. | Faders, transport: in use. Rest: planned |
| 3 | **At most 3-4 areas** per app (e.g. Mixer, Pads, Transport). Everything else is in "More", or the user adds it. | In use: FL Studio has Mixer, Plugin and Pads |
| 4 | **Show, do not only send:** levels, names and colours from the app, tempo, position, recording. A control always shows the app's real value. | In use |
| 5 | **Order learns from use:** keys used most come first, unused ones fade back. Never while the page is on screen, and faders, pads and transport keep their place: hands remember them. | Planned |
| 6 | **Ready at first open:** one "Connect <app>" step on the Mac, good defaults, editing is optional. | Partly: one button adds the page and script; FL Studio's MIDI settings are still by hand |

## Frame

1. **App tab** (protocol.md 7.3): one tab, with the app's icon, for all integrations. It opens the page of the app in front;
   "Stay on This Page" keeps it.
2. **Area tabs** inside the page, at most four, the last one "More" when needed. One area: no tabs.
3. **Blocks** fill the area (below).
4. **Transport bar** at the bottom, the same in every area, for apps that play or record.

## Blocks

| Block | For | Rules |
|---|---|---|
| Channel strip | Mixers | In use (`FLMixerView`, FL Studio and Ableton Live): name, value, colour, fader, stereo meter, mute, solo, record arm. Names run along the strip, always in one size. The default value has a notch; a drag is relative, a double tap resets. Eight and the master on an iPad, four and the master on an iPhone in portrait, more in groups of eight |
| Transport bar | Play, stop, record, loop | In use (`FLTransportBar`). Shows position, tempo and which tracks record; rarely used options go into its "More" menu on narrow screens |
| Detail window | One channel's other values | In use (`FLDetailView`): opens over the page from the selected channel, two columns on an iPad, a sheet on an iPhone. What the channel does not have is left out |
| Pad grid | Instruments, clips, scenes | In use (`FLPadView`, FL Studio): 4 x 4, pad 1 bottom left, names and colours from the app, sounds from touch down to lift, velocity from where the finger lands or fixed, banks of 16 |
| Knob / fader row | The selected plug-in or effect | In use (`FLPluginView`, FL Studio): eight knobs the user puts on each plug-in, the parameter moved last, names and values from the app |
| Shortcut keys | The few commands used all the time | The deck's normal keys and icons |

Blocks that show live data update about 20 times a second: work sizes out once from the page's width (no
`ViewThatFits`), and make the parts that rarely change `Equatable`.

A block becomes shared code when the second app needs it, not before.

## Look

The deckOS style everywhere: flat cards on the system background, no glows or borders, system colours,
SF Pro, light and dark. The app's own colours mark channels, pads and clips; they never paint the page.
Touch targets are at least 44 pt.

## Checklist for a new app

- The 3-4 areas, and for every control why it beats the mouse.
- How the app is controlled and how it reports back (API, script, MIDI, OSC). Without a way back, say so on
  the page instead of showing made-up values.
- Data from the app is untrusted: it changes what is shown and never runs an action (security.md 5.13 is the
  model). The iPad sends only control IDs and values (K1).
- What the page shows when the app is closed or not set up.
- Its bundle ID in `DynamicPageKind.appBundleID`, so the App tab finds it.
- A picture of each area for approval before it is coded.

## Plug-in templates (FL Studio Plugin area)

Efe (2026-12-16): a new plug-in must not reinvent the wheel. What every plug-in shares is written once; a
plug-in adds only what is its own.

Shared, written once:
- Finding the plug-in and its parameters by name, reading and writing 0...1 through the FL script, plain vs 0...1
  values, sending and receiving (CC / SysEx on channel 11), what the iPad may change (`FLStudioPlugin.swift`,
  `FLStudioEQ.swift`, the script in `FLStudioMixer.swift`; protocol.md 7.5, security.md 5.13).
- Value scales (`FLEQScale`: log2 Hz, linear, exponential, steps, choices) and their texts.
- The pages: knobs (`FLPluginView`, `FLKnobDial`), and for an equalizer the curve, its maths (`FLEQCurve`),
  dragging, band chips and band controls (`FLEQView`, `FLEQCurveView`).
- Any template's page (Efe 2026-12-16, "a better screen than the plug-in's own"): the compare bar (hold for the
  original, A/B, copy, undo/redo; `PluginCompareBar`, `PluginHoldKey`, with `PluginAB` / `PluginHistory` in
  DeckCore), large value fields that drag finer off the field, with steps and a frequency's note
  (`PluginValueField`, `PluginScrub`, `PluginNote`). A template adds only its keys and steps (`FLEQCompare`).

Per plug-in, one template value in its own file (the model: `FLEQProQ4.swift`):
- names it is matched by, band count and parameter name pattern, each parameter's name and plain range;
- its differences: order of its shapes, how its Q reads (`qToCurve`, curve Q 1 = Butterworth), which bands make
  up its main curve, its output level in dB;
- then add it to `FLEQTemplate.all` and a test from the plug-in's own display.

Templates are fixed tables in the code (the script is built from them), never read from a file or the network.
A new kind of plug-in (compressor, synth) gets its own shared layer the same way when the second one needs it.
