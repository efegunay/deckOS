import Foundation
import XCTest
@testable import DeckCore

/// Runs the script's EQ page against stand-ins for FL Studio's modules (FLStudioEQ.swift, security.md 5.13).
final class FLStudioEQScriptTests: XCTestCase {
    func testScriptReportsAndSetsBandsByName() throws {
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
            # Track 1 slot 0: "Pro-Q 4" with band 1 used and band 2 not; untouched values in Pro-Q's own units.
            params = {0: ["Band 1 Used", 1.0], 1: ["Band 1 Enabled", 1.0], 2: ["Band 1 Frequency", 9.965784],
                      3: ["Band 1 Gain", 0.0], 4: ["Band 1 Q", 0.5], 5: ["Band 1 Shape", 1.0], 6: ["Band 1 Slope", 0.2],
                      7: ["Band 1 Stereo Placement", 2.0], 8: ["Band 2 Used", 0.0], 9: ["Band 2 Frequency", 0.3],
                      552: ["Gain Scale", 1.0], 553: ["Output Level", 0.0], 554: ["Bypass", 0.0],
                      555: ["Display Range", 2.0]}
            texts = {0: "1.00", 1: "1.00", 2: "9.97", 3: "0.00", 4: "0.50", 5: "1.00", 6: "2.00", 7: "2.00",
                     552: "1.00", 553: "0.00", 554: "0.00", 555: "2.00"}
            names = {(1, 0): "Pro-Q 4"}
            calls = []
            def isValid(i, s=-1, g=False): return (i, s) in names
            def getPluginName(i, s=-1, user=False, g=False): return "" if user else names[(i, s)]
            def getParamCount(i, s=-1, g=False): return 4240
            def getParamName(p, i, s=-1, g=False): return params.get(p, [""])[0]
            def getParamValue(p, i, s=-1, g=False): return params.get(p, ["", 0.0])[1]
            def getParamValueString(p, i, s=-1, g=False): return texts.get(p, "%.2f" % getParamValue(p, i, s)) + " "
            def setParamValue(v, p, i, s=-1, pickup=0, g=False):
                calls.append("set %d %d %d %.4f" % (i, s, p, v)); params[p][1] = v
                if p == 3: texts[p] = "%.2f" % (v * 60 - 30)  # Pro-Q's text: its own units
            def getPresetCount(i, s=-1, g=False): return 0
            def nextPreset(i, s=-1, g=False): pass
            prevPreset = nextPreset
            """,
            "run.py": """
            import device_deckOS as d, device, plugins, mixer
            class E: pass
            def send(*b):
                e = E(); e.status = b[0]; e.midiId = b[0] & 0xF0; e.midiChan = b[0] & 0xF
                e.data1, e.data2, e.handled = b[1], b[2], False
                d.OnMidiMsg(e); return e.handled
            def report():
                device.out.clear(); d.send_plugin()
                return [m[4:-1].hex() for m in device.out if m[4] in (13, 14)]
            mixer.effect = (1, 0)
            r = report()
            print(len(r), r[0], r[1], r[-1])
            # Band 1 Gain to +6 dB: plug-in, band, field, then the value in two parts.
            print(send(0xBA, 118, 1), send(0xBA, 119, 0), send(0xBA, 88, 0), send(0xBA, 89, 3),
                  send(0xBA, 90, 76), send(0xBA, 91, 102), plugins.calls)
            # "Used" is never written; a band the plug-in does not name is not either.
            send(0xBA, 89, 0); send(0xBA, 90, 127); send(0xBA, 91, 127)
            send(0xBA, 88, 5); send(0xBA, 89, 2); send(0xBA, 90, 64); send(0xBA, 91, 0)
            print(len(plugins.calls))
            # Moved from deckOS: not "last moved" in FL Studio.
            print(d.touched, report()[0])
            # The same Pro-Q shown again: its bands are reported again at once, not only after the resend.
            d.choose((1, 0))
            print(len(report()))
            # Same name, other parameters: no EQ page.
            plugins.names[(1, 0)] = "Pro-Q 4"; del plugins.params[2]
            d.choose((1, 0))
            print(d.eq, report())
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
            // 24 bands and the globals. Band 1: used and on; 1 kHz (0.575), 0 dB, Q 1, Low Shelf (1/9), slope 0.2,
            // Stereo; untouched values in Pro-Q's own units come out 0...1.
            "25 0d0100000301494f014000014000010e1c01194d014000 0d01000100 0e01000001400001400001552a",
            "True True True True True True ['set 1 0 3 0.6000']",
            "1",
            "None 0d0100000301494f014c66014000010e1c01194d014000",
            "25",
            "None []",
        ]
        XCTAssertEqual(lines.count, expected.count)
        for (line, want) in zip(lines, expected) { XCTAssertEqual(line, want) }
    }
}
