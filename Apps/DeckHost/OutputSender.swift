import CoreMIDI
import DeckCore
import Foundation
import Network
import os

/// Sends MIDI and OSC messages that DeckCore built (security.md 5.13). MIDI goes out through a
/// CoreMIDI virtual source named "deckOS", opened once the config has a MIDI action; OSC is one UDP
/// datagram to an address the config gave, checked again here. Only FL Studio's script answers,
/// through a virtual destination also named "deckOS" (`FLStudioFeedback`); Ableton Live's script too
/// (`AbletonFeedback`). Logic Pro has a source and destination of its own, "deckOS Logic", for its Mackie
/// Control (`LogicFeedback`): Logic's control surface setup owns that pair.
/// Main queue only.
final class OutputSender {
    private let log = Logger(subsystem: "com.efegunay.deckos.host", category: "output")
    private var client = MIDIClientRef()
    private var source = MIDIEndpointRef()
    private var destination = MIDIEndpointRef()
    /// MIDI words FL Studio sent, on the main queue.
    var onReceive: (([UInt32]) -> Void)?
    /// Words that wait for the main queue. A full update of the script is under 4000.
    private let received = OSAllocatedUnfairLock(initialState: [UInt32]())
    private static let maxWaitingWords = 16_384
    private var udp: [String: NWConnection] = [:]
    private var logicSource = MIDIEndpointRef()
    private var logicDestination = MIDIEndpointRef()
    /// MIDI words Logic sent to its Mackie Control, on the main queue.
    var onLogicReceive: (([UInt32]) -> Void)?
    private let logicReceived = OSAllocatedUnfairLock(initialState: [UInt32]())

    /// Sends every message; false if any could not be sent. No messages is success.
    func send(_ messages: [OutputMessage]) -> Bool {
        var ok = true
        for message in messages {
            switch message {
            case .midi(let bytes): ok = sendMIDI(bytes) && ok
            case .osc(let host, let port, let packet): ok = sendOSC(host: host, port: port, packet: packet) && ok
            case .mcu(let bytes): ok = sendLogic(bytes) && ok
            }
        }
        return ok
    }

    // MARK: MIDI

    /// DAWs remember a source by its ID: the same one at every launch keeps their settings.
    private static let sourceID: MIDIUniqueID = 0x6465_636B  // "deck"

    /// Opens the source now, so a DAW can list it before anything is sent.
    func openMIDI() { _ = midiSource() }

    /// FL Studio's way back (security.md 5.13): a destination on this Mac, not on the network.
    private static let destinationID: MIDIUniqueID = 0x6465_636C
    func openFeedback() {
        guard destination == 0, midiSource() != nil else { return }
        let status = MIDIDestinationCreateWithProtocol(client, "deckOS" as CFString, ._1_0, &destination) {
            [weak self] list, _ in
            // CoreMIDI's own thread; the list is only valid during the call.
            var words: [UInt32] = []
            for packet in list.unsafeSequence() { words += Array(packet.words()) }
            guard !words.isEmpty, let self else { return }
            // One block on the main queue at a time; what a flood sends beyond the limit is dropped.
            let first = self.received.withLock { waiting in
                guard waiting.count + words.count <= Self.maxWaitingWords else { return false }
                defer { waiting += words }
                return waiting.isEmpty
            }
            guard first else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let words = self.received.withLock { waiting in
                    defer { waiting = [] }
                    return waiting
                }
                if self.destination != 0 { self.onReceive?(words) }
            }
        }
        guard status == noErr else {
            log.error("MIDI destination failed: \(status, privacy: .public)")
            destination = 0
            return
        }
        MIDIObjectSetIntegerProperty(destination, kMIDIPropertyUniqueID, Self.destinationID)
    }

    /// The FL Studio page is gone from the config: nothing listens any more.
    func closeFeedback() {
        guard destination != 0 else { return }
        MIDIEndpointDispose(destination)
        destination = 0
    }

    private func midiClient() -> Bool {
        guard client == 0 else { return true }
        let status = MIDIClientCreateWithBlock("deckOS" as CFString, &client) { _ in }
        guard status == noErr else {
            log.error("MIDI client failed: \(status, privacy: .public)")
            client = 0
            return false
        }
        return true
    }

    private func midiSource() -> MIDIEndpointRef? {
        if source != 0 { return source }
        guard midiClient() else { return nil }
        let status = MIDISourceCreateWithProtocol(client, "deckOS" as CFString, ._1_0, &source)
        guard status == noErr else {
            log.error("MIDI source failed: \(status, privacy: .public)")
            source = 0
            return nil
        }
        // Taken by another source: the one CoreMIDI chose works too.
        let idStatus = MIDIObjectSetIntegerProperty(source, kMIDIPropertyUniqueID, Self.sourceID)
        if idStatus != noErr { log.info("MIDI source ID not set: \(idStatus, privacy: .public)") }
        return source
    }

    /// One MIDI 1.0 channel voice message as a Universal MIDI Packet word (type 2, group 0).
    private func sendMIDI(_ bytes: [UInt8]) -> Bool {
        guard (2...3).contains(bytes.count), bytes[0] >= 0x80, let source = midiSource() else { return false }
        var word: UInt32 = 0x2000_0000 | UInt32(bytes[0]) << 16 | UInt32(bytes[1]) << 8
        if bytes.count == 3 { word |= UInt32(bytes[2]) }
        var list = MIDIEventList()
        let status: OSStatus = withUnsafeMutablePointer(to: &list) { listPointer in
            let packet = MIDIEventListInit(listPointer, ._1_0)
            _ = MIDIEventListAdd(listPointer, MemoryLayout<MIDIEventList>.size, packet, 0, 1, &word)
            return MIDIReceivedEventList(source, listPointer)
        }
        return status == noErr
    }

    // MARK: Logic Pro (Mackie Control)

    /// Fixed IDs, like the "deckOS" pair: Logic remembers its control surface's ports by them.
    private static let logicSourceID: MIDIUniqueID = 0x6465_636D
    private static let logicDestinationID: MIDIUniqueID = 0x6465_636E

    /// The "deckOS Logic" pair, while the config has the Logic Pro Mixer page (security.md 5.13).
    func openLogic() {
        guard logicDestination == 0, midiClient() else { return }
        let name = LogicPro.portName as CFString
        // A source made by an earlier try is kept; only what failed is made again.
        if logicSource == 0 {
            let status = MIDISourceCreateWithProtocol(client, name, ._1_0, &logicSource)
            guard status == noErr else {
                log.error("Logic MIDI source failed: \(status, privacy: .public)")
                logicSource = 0
                return
            }
            MIDIObjectSetIntegerProperty(logicSource, kMIDIPropertyUniqueID, Self.logicSourceID)
        }
        let status = MIDIDestinationCreateWithProtocol(client, name, ._1_0, &logicDestination) { [weak self] list, _ in
            // CoreMIDI's own thread; the list is only valid during the call.
            var words: [UInt32] = []
            for packet in list.unsafeSequence() { words += Array(packet.words()) }
            guard !words.isEmpty, let self else { return }
            // Same limit as the "deckOS" destination: a flood beyond it is dropped.
            let first = self.logicReceived.withLock { waiting in
                guard waiting.count + words.count <= Self.maxWaitingWords else { return false }
                defer { waiting += words }
                return waiting.isEmpty
            }
            guard first else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let words = self.logicReceived.withLock { waiting in
                    defer { waiting = [] }
                    return waiting
                }
                if self.logicDestination != 0 { self.onLogicReceive?(words) }
            }
        }
        guard status == noErr else {
            log.error("Logic MIDI destination failed: \(status, privacy: .public)")
            logicDestination = 0
            return
        }
        MIDIObjectSetIntegerProperty(logicDestination, kMIDIPropertyUniqueID, Self.logicDestinationID)
    }

    /// The Logic Pro Mixer page is gone from the config.
    func closeLogic() {
        if logicDestination != 0 { MIDIEndpointDispose(logicDestination) }
        if logicSource != 0 { MIDIEndpointDispose(logicSource) }
        logicDestination = 0
        logicSource = 0
    }

    /// One Mackie Control message (a channel message or a SysEx), each Universal MIDI Packet on its own.
    private func sendLogic(_ bytes: [UInt8]) -> Bool {
        let packets = MIDIPackets.packets(bytes)
        guard logicSource != 0, !packets.isEmpty else { return false }
        for var words in packets {
            var list = MIDIEventList()
            let status: OSStatus = withUnsafeMutablePointer(to: &list) { listPointer in
                let packet = MIDIEventListInit(listPointer, ._1_0)
                _ = MIDIEventListAdd(listPointer, MemoryLayout<MIDIEventList>.size, packet, 0, words.count, &words)
                return MIDIReceivedEventList(logicSource, listPointer)
            }
            guard status == noErr else { return false }
        }
        return true
    }

    // MARK: OSC

    private func sendOSC(host: String, port: Int, packet: Data) -> Bool {
        // Checked at config load too; checked again so no other path can widen it (5.13).
        guard OSC.isAllowedHost(host), (1024...65535).contains(port), packet.count <= OSC.maxPacketBytes,
              let nwPort = NWEndpoint.Port(rawValue: UInt16(port)) else { return false }
        let key = "\(host)|\(port)"
        let connection: NWConnection
        if let existing = udp[key] {
            // No route or refused earlier: report it as `action_failed` and try afresh next time.
            if case .waiting = existing.state {
                existing.cancel()
                udp[key] = nil
                return false
            }
            connection = existing
        } else {
            connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .udp)
            connection.stateUpdateHandler = { [weak self, weak connection] state in
                switch state {
                case .failed, .cancelled:
                    // Only forget this flow, not a newer one under the same key.
                    if let self, let connection, self.udp[key] === connection { self.udp[key] = nil }
                default: break
                }
            }
            connection.start(queue: .main)
            udp[key] = connection
        }
        connection.send(content: packet, completion: .contentProcessed { [weak self] error in
            guard let error else { return }
            self?.log.error("OSC send failed: \(error.localizedDescription, privacy: .public)")
        })
        return true
    }

    /// Closes UDP flows the config no longer uses.
    func keepOSC(targets: Set<String>) {
        for (key, connection) in udp where !targets.contains(key) {
            connection.cancel()
            udp[key] = nil
        }
    }
}
