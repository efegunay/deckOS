import Foundation
import XCTest
@testable import DeckCore

/// The script's band solo and whole plug-in settings (bypass, gain scale, output, auto gain) against stand-ins for
/// FL Studio's modules (FLStudioEQ.swift, security.md 5.13): set only by the template's names, never by number.
final class FLEQGlobalsScriptTests: XCTestCase {
    func testScriptSetsBandSoloAndGlobalsByName() throws {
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
            params = {0: ["Band 1 Used", 1.0], 1: ["Band 1 Enabled", 1.0], 2: ["Band 1 Frequency", 0.5],
                      3: ["Band 1 Gain", 0.5], 4: ["Band 1 Q", 0.5], 5: ["Band 1 Shape", 0.0], 6: ["Band 1 Slope", 0.2],
                      7: ["Band 1 Stereo Placement", 0.5], 22: ["Band 1 Solo", 0.0],
                      555: ["Gain Scale", 0.5], 556: ["Output Level", 0.5], 559: ["Bypass", 0.0],
                      561: ["Auto Gain", 0.0], 575: ["Solo Gain", 0.5]}
            names = {(1, 0): "Pro-Q 4"}
            calls = []
            def isValid(i, s=-1, g=False): return (i, s) in names
            def getPluginName(i, s=-1, user=False, g=False): return "" if user else names[(i, s)]
            def getParamCount(i, s=-1, g=False): return 4240
            def getParamName(p, i, s=-1, g=False): return params.get(p, [""])[0]
            def getParamValue(p, i, s=-1, g=False): return params.get(p, ["", 0.0])[1]
            def getParamValueString(p, i, s=-1, g=False): return "%.2f " % getParamValue(p, i, s)
            def setParamValue(v, p, i, s=-1, pickup=0, g=False):
                calls.append("set %d %.4f" % (p, v)); params[p][1] = v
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
            report()
            send(0xBA, 118, 1); send(0xBA, 119, 0)
            # Band 1 solo on: band, field 8, value.
            send(0xBA, 88, 0); send(0xBA, 89, 8); send(0xBA, 90, 127); send(0xBA, 91, 127)
            # Globals: bypass, gain scale to 0.75, output to 0.25, auto gain.
            for g, top, low in ((1, 127, 127), (2, 96, 0), (3, 32, 0), (4, 127, 127)):
                send(0xBA, 88, 127); send(0xBA, 92, g); send(0xBA, 90, top); send(0xBA, 91, low)
            print(plugins.calls)
            # An unknown global is not written; a band message after a global is for the band again.
            plugins.calls.clear()
            send(0xBA, 92, 9); send(0xBA, 90, 127); send(0xBA, 91, 127)
            send(0xBA, 88, 0); send(0xBA, 89, 3); send(0xBA, 90, 64); send(0xBA, 91, 0)
            print(plugins.calls)
            r = report()
            print(r[0][:10], r[-1][:10])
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
            "['set 22 1.0000', 'set 559 1.0000', 'set 555 0.7500', 'set 556 0.2500', 'set 561 1.0000']",
            "['set 3 0.5000']",
            // Band 1 flags 7 (used, on, solo); globals flags 3 (bypassed, auto gain).
            "0d01000007 0e01000301",
        ]
        XCTAssertEqual(lines.count, expected.count, text)
        for (line, want) in zip(lines, expected) { XCTAssertEqual(line, want) }
    }
}
