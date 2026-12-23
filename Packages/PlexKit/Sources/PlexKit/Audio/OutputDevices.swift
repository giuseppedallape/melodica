import Foundation

/// Where the system says the sound is going right now.
public struct AudioOutput: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case builtIn, wired, bluetooth, usb, airPlay, carPlay, hdmi, other
    }

    public var kind: Kind
    /// As the system calls it, in its own language.
    public var name: String
    /// What tells this output from any other, the next time too.
    public var key: String

    /// `uid` is the system's own identifier. Bluetooth's has the device's address, the same
    /// in every profile and on the Mac; USB's has maker and product, then the port it's in,
    /// which doesn't matter here. The others change with the session, so there the name
    /// tells. The built-in speaker and the headphone jack are one each: what's plugged into
    /// the jack doesn't say what it is.
    public init(kind: Kind, name: String, uid: String) {
        self.kind = kind
        self.name = name
        key = switch kind {
        case .builtIn, .wired: kind.rawValue
        case .bluetooth: "bluetooth:" + (Self.address(in: uid) ?? name.lowercased())
        case .usb: "usb:" + (Self.product(in: uid) ?? name.lowercased())
        default: kind.rawValue + ":" + name.lowercased()
        }
    }

    /// "maker:product" out of "AppleUSBAudioEngine:maker:product:serial or port:interface".
    /// Better than the name, which the system translates.
    private static func product(in uid: String) -> String? {
        let parts = uid.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count >= 4, parts[0] == "AppleUSBAudioEngine", !parts[2].isEmpty else { return nil }
        return parts[1...2].joined(separator: ":").lowercased()
    }

    /// "A0:B1:…" out of "a0-b1-…:output" (the Mac's) or "A0:B1:…-tacl" (the iPhone's).
    private static func address(in uid: String) -> String? {
        let start = uid.prefix(17)
        let bytes = start.split(whereSeparator: { $0 == ":" || $0 == "-" })
        guard start.count == 17, bytes.count == 6, bytes.allSatisfy({ $0.count == 2 && UInt8($0, radix: 16) != nil }) else { return nil }
        return bytes.joined(separator: ":").uppercased()
    }
}

/// A device the music has been played on, as the person set it up.
public struct OutputDevice: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    /// The ways it has been connected, the last one first. More than one when the person
    /// said they're the same thing: headphones over Bluetooth and on the cable.
    public internal(set) var connections: [AudioOutput]
    public internal(set) var lastUsed: Date
    /// The person's name for it; the system's otherwise.
    public var customName: String?
    /// The person's symbol for it; one that suits it otherwise.
    public var customSymbol: String?
    /// Its own equalizer; `nil`: the default one.
    public var sound: Equalizer.Sound?

    public var kind: AudioOutput.Kind { connections.first?.kind ?? .other }
    public var systemName: String { connections.first?.name ?? "" }
}

/// Every device the music has been played on, and what to do when it changes.
public struct OutputDevices: Codable, Equatable, Sendable {
    public enum ChangeMode: String, Codable, Sendable, CaseIterable, Identifiable {
        /// The device's sound, without a word.
        case silent
        /// The device's sound, saying so.
        case notify
        /// Asks first.
        case ask
        /// One sound for every device.
        case same

        public var id: Self { self }
    }

    /// The last used first.
    public private(set) var all: [OutputDevice] = []
    private var currentKey: String?
    public var mode = ChangeMode.notify
    /// For the devices without one of their own.
    public var defaultSound = Equalizer.Sound.off

    public init() {}

    /// The one playing now (or the last one, before the first look at the system).
    public var current: OutputDevice? { currentKey.flatMap(device(connectedAs:)) }

    public subscript(id: OutputDevice.ID) -> OutputDevice? { all.first { $0.id == id } }

    /// The sound this device plays with.
    public func sound(of device: OutputDevice) -> Equalizer.Sound { device.sound ?? defaultSound }

    private func device(connectedAs key: String) -> OutputDevice? {
        all.first { $0.connections.contains { $0.key == key } }
    }

    // MARK: Changing device

    /// What there is to do when the sound goes somewhere else.
    public struct Change: Equatable, Sendable {
        public let device: OutputDevice.ID
        public let isNew: Bool
        /// Another sound than the one playing; `nil` when nothing would be heard changing.
        public let sound: Equalizer.Sound?
    }

    /// The sound goes here now. `nil` when it already did.
    public mutating func connect(_ output: AudioOutput, playing equalizer: Equalizer, at date: Date = .now) -> Change? {
        let isFirst = all.isEmpty
        let isNew = device(connectedAs: output.key) == nil
        let before = current?.id
        if isNew {
            all.append(OutputDevice(id: UUID(), connections: [output], lastUsed: date))
        }
        guard let index = all.firstIndex(where: { $0.connections.contains { $0.key == output.key } }) else { return nil }
        // Its name may have changed since.
        all[index].connections.removeAll { $0.key == output.key }
        all[index].connections.insert(output, at: 0)
        currentKey = output.key
        guard all[index].id != before else { return nil }
        all[index].lastUsed = date
        // Used until now.
        if let before { update(before) { $0.lastUsed = date } }
        sort()
        // Before there were devices, one sound was for all of them: it stays the default.
        if isFirst { defaultSound = equalizer.sound }
        guard let device = current else { return nil }
        guard mode != .same else { return Change(device: device.id, isNew: isNew, sound: nil) }
        let wanted = sound(of: device)
        return Change(device: device.id, isNew: isNew, sound: wanted == equalizer.sound ? nil : wanted)
    }

    /// The person changed the sound while listening on this device: it's this device's.
    public mutating func remember(_ sound: Equalizer.Sound) {
        guard mode != .same, let id = current?.id else { return }
        update(id) { $0.sound = sound }
    }

    // MARK: Setting them up

    public mutating func update(_ id: OutputDevice.ID, _ change: (inout OutputDevice) -> Void) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        change(&all[index])
    }

    /// `other` is this same device connected another way: from now on they're one, with
    /// what was set for `id` first.
    public mutating func combine(_ other: OutputDevice.ID, into id: OutputDevice.ID) {
        guard other != id, let old = self[other], self[id] != nil else { return }
        let playing = current?.id
        all.removeAll { $0.id == other }
        update(id) { device in
            // One name from now on, rather than the connection's of the moment.
            device.customName = device.customName ?? old.customName ?? device.systemName
            // The one in use first, or the last that was.
            let isOldFirst = old.id == playing || (device.id != playing && old.lastUsed > device.lastUsed)
            device.connections = isOldFirst ? old.connections + device.connections : device.connections + old.connections
            device.lastUsed = max(device.lastUsed, old.lastUsed)
            device.customSymbol = device.customSymbol ?? old.customSymbol
            device.sound = device.sound ?? old.sound
        }
        sort()
    }

    /// The one playing, then the last used.
    private mutating func sort() {
        let playing = current?.id
        all.sort { a, b in a.id == playing ? b.id != playing : b.id != playing && a.lastUsed > b.lastUsed }
    }

    /// One of its connections is a device of its own after all. It keeps the sound.
    public mutating func separate(_ key: String, from id: OutputDevice.ID) {
        guard let index = all.firstIndex(where: { $0.id == id }), all[index].connections.count > 1,
              let connection = all[index].connections.first(where: { $0.key == key }) else { return }
        all[index].connections.removeAll { $0.key == key }
        var new = OutputDevice(id: UUID(), connections: [connection], lastUsed: all[index].lastUsed)
        new.sound = all[index].sound
        all.insert(new, at: index + 1)
    }

    /// Not the one in use: it would be back at once.
    public mutating func forget(_ id: OutputDevice.ID) {
        guard id != current?.id else { return }
        all.removeAll { $0.id == id }
    }

    /// A profile of the person's that's gone: whoever had it plays with the default.
    public mutating func profileDeleted(_ profile: Equalizer.Profile) {
        if defaultSound.profile == profile { defaultSound = .off }
        for index in all.indices where all[index].sound?.profile == profile { all[index].sound = nil }
    }
}
