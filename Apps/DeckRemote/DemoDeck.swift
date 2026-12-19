#if DEBUG
import DeckCore
import Foundation

/// Sample pages for simulator screenshots without a Mac: launch with `-DeckDemo [pageID]`.
/// Debug builds only, so TestFlight and App Store builds never contain it. Nothing is sent
/// anywhere; the deck just shows these states (layout checks for the iPhone, protocol.md 7.1).
enum DemoDeck {
    static var requested: Bool { CommandLine.arguments.contains("-DeckDemo") }

    /// The page to open: the argument after `-DeckDemo`, if any.
    static var pageID: String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "-DeckDemo"), i + 1 < args.count,
              !args[i + 1].hasPrefix("-") else { return nil }
        return args[i + 1]
    }

    /// Opens FL Studio's Plugin area directly when launching `-DeckDemo fleq`.
    static var showsFLPlugin: Bool { pageID == "fleq" }

    static func snapshot() -> SnapshotBody? {
        guard var body = try? JSONDecoder().decode(SnapshotBody.self, from: Data(json.utf8)) else {
            return nil
        }
        addFLMixer(&body)
        let targetPage = pageID == "fleq" ? "flmixer" : pageID
        if let targetPage, body.layout.pages.contains(where: { $0.pageID == targetPage }) {
            body.layout.currentPageID = targetPage
        }
        return body
    }

    /// The FL Studio Mixer, shown in the App tab as if FL Studio were in front.
    private static func addFLMixer(_ body: inout SnapshotBody) {
        body.layout.pages.append(PageLayout(pageID: "flmixer", title: FLStudioMixer.pageTitle,
                                            controls: DynamicLayout.controls(.flStudio, grid: body.layout.grid),
                                            app: true))
        body.states[AppTab.stateID] = ControlState(title: AppTab.title, subtitle: "flmixer")
        body.states["\(AppTab.stateID).flmixer"] = ControlState(title: "FL Studio")
        let strips: [(String, UInt32?, Double, Double)] = [
            ("Master", nil, 0.8, 0.78), ("Kick Layered 808", 0xC8625A, 0.8, 0.72), ("Snare", 0xC98A4B, 0.75, 0.6),
            ("Hats", 0xBFAE55, 0.58, 0.43), ("Sub Bass Mono", 0x6F9F6C, 0.8, 0.69), ("Lead Synth Wide", 0x5B9D9C, 0.9, 0.925),
            ("Pad", 0x5F86BD, 0.68, 0.38), ("Vocal Double", 0x8A74B8, 0.8, 0), ("FX", 0xB0688F, 0.48, 0.25),
        ]
        for (i, s) in strips.enumerated() {
            let volume: DynamicSlot = i == 0 ? .flStudioMaster : .flStudioVolume(i - 1)
            body.states[volume.controlID] = ControlState(title: s.0, value: s.2, enabled: true,
                                                         levels: [s.3, max(0, s.3 - 0.03)], color: s.1)
            for (kind, names) in [(FLStudioSwitch.mute, ["Vocal Double"]), (.solo, ["Sub Bass Mono"]), (.arm, ["Lead Synth Wide", "Vocal Double"])] {
                let slot: DynamicSlot = i == 0 ? .flStudioMasterSwitch(kind) : .flStudioSwitch(kind, i - 1)
                body.states[slot.controlID] = ControlState(enabled: true, active: names.contains(s.0) ? true : nil)
            }
        }
        body.states[DynamicSlot.flStudioSelect(4).controlID] = ControlState(enabled: true, active: true)
        body.states[DynamicSlot.flStudioSelected.controlID] = ControlState(title: "Lead Synth Wide", enabled: false,
                                                                           levels: [0.925, 0.89], color: 0x5B9D9C)
        for key in FLStudioTransport.allCases {
            let on = [.play, .record, .songMode, .metronome].contains(key)
            body.states[DynamicSlot.flStudioTransport(key).controlID] = ControlState(
                title: key.title, enabled: true, subtitle: key == .play ? "12:03:00" : key == .record ? "Lead Synth Wide, Vocal Double" : nil,
                note: key == .play ? "128" : nil, active: on ? true : nil)
        }
        for slot in FLStudioDetailSlot.all {
            body.states[DynamicSlot.flStudioDetail(slot).controlID] = ControlState(enabled: false, hidden: true)
        }
        func detail(_ slot: FLStudioDetailSlot, _ state: ControlState) {
            body.states[DynamicSlot.flStudioDetail(slot).controlID] = state
        }
        detail(.volume, ControlState(value: 0.9, enabled: true))
        detail(.pan, ControlState(value: 0.56, enabled: true))
        detail(.width, ControlState(value: 0.5, enabled: true))
        let effects = [("Fruity Parametric EQ 2", 1.0), ("Fruity Limiter", 1), ("Fruity Chorus", 0.35), ("Fruity Reeverb 2", 0.22),
                       ("Fruity Delay 3", 0.18), ("Soundgoodizer", 0.4), ("Fruity Stereo Shaper", 1), ("Maximus", 0.6)]
        for (i, e) in effects.enumerated() {
            detail(.effect(i), ControlState(title: e.0, enabled: true, active: i == 4 ? nil : true))
            detail(.mix(i), ControlState(title: e.0, value: e.1, enabled: true))
        }
        let sends: [(String, Double, UInt32)] = [("Reverb", 0.52, 0x5F86BD), ("Delay", 0.28, 0x8A74B8), ("Drum Bus", 0.8, 0xC98A4B),
                                                 ("Parallel", 0.4, 0xC8625A), ("Vocal FX", 0.16, 0xB0688F)]
        for (i, s) in sends.enumerated() {
            detail(.send(i), ControlState(title: s.0, value: s.1, enabled: true, color: s.2))
        }
        for g in 0..<FLStudioMixer.groups {
            let title = "\(g * 8 + 1)-\(g * 8 + 8)"
            body.states[DynamicSlot.flStudioGroup(g).controlID] = ControlState(title: title, enabled: true,
                                                                               active: g == 0 ? true : nil)
        }
        addFLProQ(&body)
    }

    /// Sample FabFilter Pro-Q 4 state for simulator EQ layout checks (FLStudioEQ.swift, display only).
    private static func addFLProQ(_ body: inout SnapshotBody) {
        let t = FLEQTemplate.proQ4
        func eq(_ slot: FLPluginSlot, _ state: ControlState) {
            body.states[DynamicSlot.flStudioPlugin(slot).controlID] = state
        }
        eq(.header, ControlState(title: t.title, enabled: true, subtitle: "580", active: true))
        eq(.chip(0), ControlState(title: t.title, enabled: true, subtitle: "Insert 5 · Slot 1", active: true))
        let spectrum: [Double] = [
            0.28, 0.42, 0.56, 0.68, 0.74, 0.70, 0.65, 0.60, 0.58, 0.62, 0.66, 0.64, 0.59, 0.54, 0.57, 0.61,
            0.63, 0.58, 0.52, 0.48, 0.50, 0.53, 0.49, 0.44, 0.40, 0.36, 0.33, 0.30, 0.26, 0.22, 0.18, 0.14,
        ]
        eq(.eqHeader, ControlState(title: t.title, enabled: true, levels: spectrum))
        eq(.eqSolo, ControlState(title: "Solo", enabled: true, subtitle: "Lead Synth Wide"))
        eq(.eqBypass, ControlState(title: "Bypass", enabled: true))
        eq(.eqAutoGain, ControlState(title: "Auto Gain", enabled: true, active: true))
        eq(.eqScale, ControlState(title: t.gainScale.name, value: t.gainScale.scale.value(ofReal: 1),
                                  enabled: true, subtitle: "100 %"))
        eq(.eqOutput, ControlState(title: t.output.name, value: t.output.scale.value(ofReal: 0),
                                   enabled: true, subtitle: "+0.0 dB"))

        let samples: [(hz: Double, gain: Double, q: Double, shape: FLEQShape, slope: Int, stereo: Int,
                       on: Bool, dyn: Bool, dynRange: Double)] = [
            (1200, 3.5, 1.15, .bell, 2, 2, true, true, -4.5),
            (85, 0, 0.71, .lowCut, 4, 2, true, false, 0),
            (260, -3.0, 2.4, .bell, 2, 3, true, true, -3.5),
            (6500, 4.0, 0.85, .highShelf, 2, 4, true, false, 0),
            (3800, -2.5, 4.2, .notch, 2, 2, false, false, 0),
            (18000, 0, 0.71, .highCut, 10, 2, true, false, 0),
        ]
        for (i, s) in samples.enumerated() {
            eq(.eq(i, .used), ControlState(title: "\(i + 1)", enabled: false))
            eq(.eq(i, .enabled), ControlState(title: "\(i + 1)", enabled: true, active: s.on ? true : nil))
            eq(.eq(i, .solo), ControlState(title: "\(i + 1)", enabled: true))
            eq(.eq(i, .dynamics), ControlState(title: "\(i + 1)", enabled: true, active: s.dyn ? true : nil))
            let values: [(FLEQField, Double)] = [
                (.frequency, t.fields[.frequency]!.scale.value(ofReal: s.hz)),
                (.gain, t.fields[.gain]!.scale.value(ofReal: s.gain)),
                (.q, t.fields[.q]!.scale.value(ofReal: s.q)),
                (.shape, t.value(of: s.shape) ?? 0),
                (.slope, t.fields[.slope]!.scale.value(ofChoice: s.slope)),
                (.stereo, t.fields[.stereo]!.scale.value(ofChoice: s.stereo)),
                (.dynamicRange, t.fields[.dynamicRange]!.scale.value(ofReal: s.dynRange)),
            ]
            for (field, v) in values {
                eq(.eq(i, field), ControlState(title: t.fields[field]?.name, value: v, enabled: true,
                                               subtitle: FLStudioEQ.text(t, field, v)))
            }
        }
    }

    private static let json = #"""
{"epoch":"demo","revision":1,"layoutRevision":1,
"layout":{"grid":{"columns":5,"rows":3},"currentPageID":"ana","pages":[
 {"pageID":"ana","title":"Home","controls":[
  {"controlID":"anaSaat","kind":"key","col":0,"row":0,"colSpan":3,"rowSpan":2},
  {"controlID":"anaMuzik","kind":"key","col":3,"row":0,"colSpan":2,"rowSpan":2,"stack":"anaYigin"},
  {"controlID":"anaOturumlar","kind":"key","col":3,"row":0,"colSpan":2,"rowSpan":2,"stack":"anaYigin"},
  {"controlID":"d0","kind":"key","col":0,"row":2,"colSpan":1,"rowSpan":1,"tap":true},
  {"controlID":"d1","kind":"key","col":1,"row":2,"colSpan":1,"rowSpan":1,"tap":true},
  {"controlID":"d2","kind":"key","col":2,"row":2,"colSpan":1,"rowSpan":1,"tap":true},
  {"controlID":"d3","kind":"key","col":3,"row":2,"colSpan":1,"rowSpan":1,"tap":true},
  {"controlID":"d4","kind":"key","col":4,"row":2,"colSpan":1,"rowSpan":1}]},
 {"pageID":"claude","title":"Claude","controls":[
  {"controlID":"c5","kind":"key","col":0,"row":0,"colSpan":1,"rowSpan":1},
  {"controlID":"cw","kind":"key","col":1,"row":0,"colSpan":1,"rowSpan":1},
  {"controlID":"cc","kind":"key","col":2,"row":0,"colSpan":1,"rowSpan":1},
  {"controlID":"ct","kind":"key","col":3,"row":0,"colSpan":2,"rowSpan":2},
  {"controlID":"cs","kind":"key","col":0,"row":1,"colSpan":3,"rowSpan":2},
  {"controlID":"co","kind":"key","col":3,"row":2,"colSpan":2,"rowSpan":1}]},
 {"pageID":"durum","title":"Mac","controls":[
  {"controlID":"mc","kind":"key","col":0,"row":0,"colSpan":2,"rowSpan":2},
  {"controlID":"mm","kind":"key","col":2,"row":0,"colSpan":2,"rowSpan":2},
  {"controlID":"mt","kind":"key","col":4,"row":0,"colSpan":1,"rowSpan":3},
  {"controlID":"mg","kind":"key","col":0,"row":2,"colSpan":2,"rowSpan":1},
  {"controlID":"mn","kind":"key","col":2,"row":2,"colSpan":2,"rowSpan":1}]},
 {"pageID":"muzik","title":"Music","controls":[
  {"controlID":"np","kind":"key","col":0,"row":0,"colSpan":4,"rowSpan":3},
  {"controlID":"vol","kind":"fader","col":4,"row":0,"colSpan":1,"rowSpan":3}]},
 {"pageID":"deck","title":"Deck","controls":[
  {"controlID":"k0","kind":"key","col":0,"row":0,"colSpan":1,"rowSpan":1},
  {"controlID":"k1","kind":"key","col":1,"row":0,"colSpan":1,"rowSpan":1},
  {"controlID":"k2","kind":"key","col":2,"row":0,"colSpan":1,"rowSpan":1},
  {"controlID":"k3","kind":"key","col":3,"row":0,"colSpan":1,"rowSpan":1},
  {"controlID":"k4","kind":"key","col":4,"row":0,"colSpan":1,"rowSpan":1},
  {"controlID":"k5","kind":"key","col":0,"row":1,"colSpan":1,"rowSpan":1},
  {"controlID":"k6","kind":"key","col":1,"row":1,"colSpan":1,"rowSpan":1},
  {"controlID":"k7","kind":"key","col":2,"row":1,"colSpan":1,"rowSpan":1},
  {"controlID":"k8","kind":"key","col":3,"row":1,"colSpan":1,"rowSpan":1},
  {"controlID":"k9","kind":"key","col":4,"row":1,"colSpan":1,"rowSpan":1},
  {"controlID":"k10","kind":"key","col":0,"row":2,"colSpan":1,"rowSpan":1},
  {"controlID":"k11","kind":"key","col":1,"row":2,"colSpan":1,"rowSpan":1}]}]},
"states":{
 "anaSaat":{"enabled":true,"clock":{"summary":[{"symbol":"claude","text":"Claude 34%","tone":"normal"},{"symbol":"cpu","text":"CPU 14%","tone":"normal"}]}},
 "anaMuzik":{"enabled":true,"media":{"title":"Midnight City","artist":"M83","album":"Hurry Up","duration":243,"position":160,"playing":true,"controls":true}},
 "anaOturumlar":{"enabled":false,"title":"Sessions","subtitle":"Claude Code","rows":[{"label":"deckOS","status":"waiting","detail":"2 min"},{"label":"mixr","status":"running","detail":"4 min"},{"label":"blog","status":"idle","detail":"1 h"}]},
 "d0":{"enabled":true,"title":"Safari"},"d1":{"enabled":true,"title":"Mail"},"d2":{"enabled":true,"title":"Terminal"},"d3":{"enabled":true,"title":"Xcode"},"d4":{"enabled":true,"title":"Mute","active":true},
 "c5":{"enabled":false,"title":"5 hours","subtitle":"Claude","value":0.34,"mark":0.5,"note":"On pace"},
 "cw":{"enabled":false,"title":"Week","subtitle":"Claude","value":0.52,"mark":0.4,"note":"Full Sat 14:00"},
 "cc":{"enabled":false,"title":"Context","subtitle":"Claude","value":0.38,"note":"Opus"},
 "ct":{"enabled":false,"title":"18.4k","subtitle":"Tokens / min","series":[3,5,4,8,12,9,14,11,18,15,13,18],"tint":"orange"},
 "cs":{"enabled":false,"title":"Sessions","subtitle":"Claude Code","rows":[{"label":"deckOS","status":"waiting","detail":"2 min"},{"label":"mixr","status":"running","detail":"4 min"},{"label":"blog","status":"running","detail":"1 min"},{"label":"notes","status":"idle","detail":"1 h"}]},
 "co":{"enabled":false,"title":"$3.20","subtitle":"Off this Mac","note":"est. today"},
 "mc":{"enabled":false,"title":"14%","subtitle":"CPU","value":0.14,"series":[10,12,9,15,14,18,12,14,11,14],"tint":"green"},
 "mm":{"enabled":false,"title":"21.2 GB","subtitle":"Memory","value":0.66,"series":[20,20.5,21,21,21.2,21.1,21.2],"tint":"blue"},
 "mt":{"enabled":false,"title":"Top CPU","subtitle":"last minute","bars":[{"label":"Xcode","value":0.71,"text":"71%"},{"label":"Safari","value":0.32,"text":"32%"},{"label":"DeckHost","value":0.08,"text":"8%"}]},
 "mg":{"enabled":false,"title":"6%","subtitle":"GPU","value":0.06,"series":[4,6,5,8,6,7,6],"tint":"green"},
 "mn":{"enabled":false,"title":"7.9 MB/s","subtitle":"Network","series":[1,3,2,8,5,7,9,4],"tint":"orange"},
 "np":{"enabled":true,"media":{"title":"Midnight City","artist":"M83","album":"Hurry Up","duration":243,"position":160,"playing":true,"controls":true}},
 "vol":{"enabled":true,"title":"Volume","value":0.6},
 "k0":{"enabled":true,"title":"Safari"},"k1":{"enabled":true,"title":"Xcode"},"k2":{"enabled":true,"title":"Terminal"},"k3":{"enabled":true,"title":"Music"},
 "k4":{"enabled":true,"title":"Messages","badge":"3"},"k5":{"enabled":true,"title":"Claude"},"k6":{"enabled":true,"title":"Talk"},"k7":{"enabled":true,"title":"Mute"},
 "k8":{"enabled":true,"title":"Previous"},"k9":{"enabled":true,"title":"Pause"},"k10":{"enabled":true,"title":"Lock"},"k11":{"enabled":true,"title":"Focus"}}}
"""#
}
#endif
