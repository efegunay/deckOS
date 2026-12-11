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

    static func snapshot() -> SnapshotBody? {
        guard var body = try? JSONDecoder().decode(SnapshotBody.self, from: Data(json.utf8)) else {
            return nil
        }
        if let pageID, body.layout.pages.contains(where: { $0.pageID == pageID }) {
            body.layout.currentPageID = pageID
        }
        return body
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
