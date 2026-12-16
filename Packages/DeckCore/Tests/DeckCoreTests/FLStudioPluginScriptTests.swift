import Foundation
import XCTest
@testable import DeckCore

/// Runs the script's Plugin area against stand-ins for FL Studio's modules (FLStudioPlugin.swift).
final class FLStudioPluginScriptTests: XCTestCase {
    func testScriptReadsAndMovesThePlugin() throws {
        guard let python = ["/usr/bin/python3", "/opt/homebrew/bin/python3", "/usr/local/bin/python3"]
            .first(where: FileManager.default.isExecutableFile) else { throw XCTSkip("no python3") }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data(FLStudioMixer.script.utf8).write(to: dir.appendingPathComponent("device_deckOS.py"))
        let modules: [String: String] = [
            "general.py": """
            def processRECEvent(i, v, f): pass
            """,
            "midi.py": """
            MIDI_CONTROLCHANGE, PEAK_L, PEAK_R = 0xB0, 0, 1
            FPT_Metronome, FPT_LoopRecord, FPT_CountDown = 110, 113, 115
            curfxScrollToMakeVisible = 1
            REC_Plug_Mute, REC_UpdateValue, REC_UpdateControl = 5, 1, 16
            widPluginEffect, widPluginGenerator = 6, 7
            """,
            "utils.py": """
            def ColorToRGB(c): return (c >> 16) & 0xFF, (c >> 8) & 0xFF, c & 0xFF
            """,
            "device.py": """
            out = []
            def isAssigned(): return True
            def midiOutMsg(m): pass
            def midiOutSysex(b): out.append(bytes(b))
            """,
            "transport.py": """
            def start(): pass
            stop = record = setLoopMode = start
            def globalTransport(c, v): pass
            def isPlaying(): return False
            def isRecording(): return False
            def getLoopMode(): return 0
            def getSongPosHint(): return "1:01:00"
            """,
            "ui.py": """
            focus = None
            def isMetronomeEnabled(): return 0
            def isPrecountEnabled(): return 0
            def isLoopRecEnabled(): return 0
            def getFocused(w): return focus is not None and focus[0] == w
            def getFocusedFormID(): return focus[1]
            """,
            "mixer.py": """
            effect = None
            def getActiveEffectIndex(): return effect
            def trackNumber(): return 1
            def trackCount(): return 4
            def getSlotCount(t): return 10
            def isTrackPluginValid(t, s): return (t, s) == (1, 0)
            def getTrackVolume(t): return 0.8
            def getTrackName(t): return "Insert %d" % t
            def getTrackColor(t): return 0
            def getTrackPeaks(t, s): return 0
            def isTrackMuted(t): return False
            def isTrackSolo(t): return False
            def isTrackArmed(t): return False
            def getCurrentTempo(): return 120000
            def getTrackPan(t): return 0.0
            def getTrackStereoSep(t): return 0.0
            def getRouteSendActive(t, d): return False
            def getPluginMixLevel(t, s): return 1.0
            def getPluginMuteState(t, s): return 1
            def getTrackPluginId(t, s): return 0
            def muteTrack(t): pass
            soloTrack = armTrack = muteTrack
            def setTrackVolume(t, v): pass
            def setTrackNumber(t, f): pass
            """,
            "channels.py": """
            def selectedChannel(): return 2
            """,
            "plugins.py": """
            # Channel 2: "3x Osc" with 3 named of 6; track 1 slot 0: "Pro-Q 4" (a VST: 0.5 stays 6.7 until moved).
            params = {(2, -1): {0: ["Osc 1 Vol", 0.5], 3: ["Osc 2 Vol", 0.25], 5: ["Filter Cut", 1.0]},
                      (1, 0): {0: ["Band 1 Freq", 6.7], 1: ["Band 1 Gain", 0.5]}}
            names = {(2, -1): "3x Osc", (1, 0): "FabFilter Pro-Q 4"}
            calls = []
            def isValid(i, s=-1, g=False): return (i, s) in names
            def getPluginName(i, s=-1, user=False, g=False): return ("Bas " if user and s < 0 else "") + names[(i, s)] if not user or s < 0 else ""
            def getParamCount(i, s=-1, g=False): return 6 if s < 0 else 4240
            def getParamName(p, i, s=-1, g=False): return params[(i, s)].get(p, [""])[0]
            def getParamValue(p, i, s=-1, g=False): return params[(i, s)].get(p, ["", 0.0])[1]
            def getParamValueString(p, i, s=-1, g=False): return "%d%%" % round(getParamValue(p, i, s) * 100)
            def setParamValue(v, p, i, s=-1, pickup=0, g=False):
                calls.append("set %d %d %d %.4f" % (i, s, p, v)); params[(i, s)][p][1] = v
            def getPresetCount(i, s=-1, g=False): return 5 if s < 0 else 0
            def nextPreset(i, s=-1, g=False): calls.append("next %d %d" % (i, s))
            def prevPreset(i, s=-1, g=False): calls.append("previous %d %d" % (i, s))
            """,
            "run.py": """
            import device_deckOS as d, device, plugins, mixer, ui
            class E: pass
            def send(*b):
                e = E(); e.status = b[0]; e.midiId = b[0] & 0xF0; e.midiChan = b[0] & 0xF
                e.data1, e.data2, e.handled = b[1], b[2], False
                d.OnMidiMsg(e); return e.handled
            def report():
                device.out.clear(); d.send_plugin()
                return [m[4:-1].hex() for m in device.out]
            print(d.HAS_PLUGINS, report())
            # Knob 0 to the middle: 14 bits after the plug-in.
            print(send(0xBA, 118, 2), send(0xBA, 119, 127), send(0xBA, 20, 64), send(0xBA, 52, 0), plugins.calls)
            # Knob 7 becomes parameter 5; 4 a parameter it does not name.
            send(0xBA, 109, 0); send(0xBA, 117, 5); send(0xBA, 105, 0); send(0xBA, 113, 4)
            print(d.knobs, d.saved)
            # Moved in FL Studio: the last moved.
            plugins.params[(2, -1)][3][1] = 0.75
            print(report()[-1])
            send(0xBA, 85, 127); send(0xBA, 85, 0)
            # Pro-Q's window in front.
            mixer.effect = (1, 0)
            print(report())
            plugins.params[(1, 0)][0][1] = 0.3   # from 6.7: unknown before, counts as a big move
            plugins.params[(1, 0)][1][1] = 0.55
            print(report()[-1])
            print(send(0xBA, 7, 1), send(0xBA, 28, 0), send(0xBA, 60, 1), plugins.calls[-3:])
            # A plug-in that is gone: its value does not land on the one shown.
            send(0xBA, 118, 1); send(0xBA, 119, 5); send(0xBA, 20, 64); send(0xBA, 52, 0)
            print(len(plugins.calls))
            # "Last moved" is bound to the parameter deckOS shows, not the one moved since in FL Studio.
            plugins.params[(1, 0)][0][1] = 0.9
            send(0xBA, 118, 1); send(0xBA, 119, 0); send(0xBA, 86, 0); send(0xBA, 87, 1)
            send(0xBA, 28, 0); send(0xBA, 60, 1)
            print(plugins.calls[-1])
            # Another plug-in in the same slot: its own name and parameters.
            plugins.names[(1, 0)] = "Pro-L 2"
            report()
            print(d.plugin_name)
            """,
        ]
        for (name, text) in modules {
            try Data(text.utf8).write(to: dir.appendingPathComponent(name))
        }
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: python)
        p.arguments = [dir.appendingPathComponent("run.py").path]
        p.standardOutput = pipe
        try p.run()
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0)
        let lines = text.split(separator: "\n").map(String.init)
        let expected: [String] = [
            #"True ['0c0200027f3432363137333230333337383230346637333633', '0c0201010034363631363234363639366337343635373232303530373236663264353132303334', '08027f000301333337383230346637333633', '09027f00000001400034663733363332303331323035363666366320333533303235', '09027f01000301200034663733363332303332323035363666366320333233353235', '09027f020005017f7f3436363936633734363537323230343337353734203331333033303235', '09027f037f7f000000', '09027f047f7f000000', '09027f057f7f000000', '09027f067f7f000000', '09027f077f7f000000', '09027f087f7f000000']"#,
            #"True True True True ['set 2 -1 0 0.5000']"#,
            #"[0, 3, 5, None, None, None, None, 5] {'3x Osc': [0, 3, 5, None, None, None, None, 5]}"#,
            #"09027f080003015f7f34663733363332303332323035363666366320333733353235"#,
            #"['08010000020234363631363234363639366337343635373232303530373236663264353132303334', '09010000000000000034323631366536343230333132303436373236353731203336333733303235', '0901000100010140003432363136653634323033313230343736313639366520333533303235', '090100027f7f000000', '090100037f7f000000', '090100047f7f000000', '090100057f7f000000', '090100067f7f000000', '090100077f7f000000', '090100087f7f000000']"#,
            #"0901000800000126333432363136653634323033313230343637323635373120333333303235"#,
            #"False True True ['next 2 -1', 'previous 2 -1', 'set 1 0 0 0.0001']"#,
            "4",
            "set 1 0 1 0.0001",
            "Pro-L 2",
        ]
        XCTAssertEqual(lines.count, expected.count)
        for (line, want) in zip(lines, expected) { XCTAssertEqual(line, want) }
    }
}
