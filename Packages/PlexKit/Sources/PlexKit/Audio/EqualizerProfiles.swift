import Foundation

/// The equalizer as the person left it: on or off, the profile in use, what they changed
/// in the ones the app comes with, and the ones they made.
///
/// Every profile can be adjusted. The app's own remember the change and can go back to how
/// they were; the person's are simply theirs, and change for good.
public struct Equalizer: Codable, Equatable, Sendable {
    public var isOn = false
    public private(set) var profile: Profile = .preset(.flat)
    public private(set) var own: [OwnProfile] = []
    /// Presets adjusted by the person, by `EqualizerPreset.rawValue`.
    private var edits: [String: EqualizerCurve] = [:]

    public init() {}

    public enum Profile: Codable, Hashable, Sendable {
        case preset(EqualizerPreset)
        case own(UUID)
    }

    public struct OwnProfile: Codable, Hashable, Identifiable, Sendable {
        public let id: UUID
        public var name: String
        public var curve: EqualizerCurve
    }

    /// What the engine plays: `nil` when it's off.
    public var output: EqualizerCurve? { isOn ? curve : nil }
    /// Whether the sound is really being changed (flat isn't).
    public var isShaping: Bool { isOn && !curve.isFlat }

    /// The curve in use. Setting it adjusts the profile in use, and turns the equalizer on:
    /// whoever moves a band wants to hear it.
    public var curve: EqualizerCurve {
        get { curve(of: profile) }
        set {
            isOn = true
            switch profile {
            case .preset(let preset):
                edits[preset.rawValue] = newValue == preset.curve ? nil : newValue
            case .own(let id):
                guard let index = own.firstIndex(where: { $0.id == id }) else { return }
                own[index].curve = newValue
            }
        }
    }

    public func curve(of profile: Profile) -> EqualizerCurve {
        switch profile {
        case .preset(let preset): edits[preset.rawValue] ?? preset.curve
        case .own(let id): own.first { $0.id == id }?.curve ?? .flat
        }
    }

    /// A preset the person adjusted.
    public func isEdited(_ profile: Profile) -> Bool {
        if case .preset(let preset) = profile { edits[preset.rawValue] != nil } else { false }
    }

    public var ownProfile: OwnProfile? {
        if case .own(let id) = profile { own.first { $0.id == id } } else { nil }
    }

    /// Choosing a profile turns the equalizer on.
    public mutating func choose(_ profile: Profile) {
        self.profile = profile
        isOn = true
    }

    /// On or off, and with which profile: what a device remembers.
    public struct Sound: Codable, Hashable, Sendable {
        public var isOn: Bool
        public var profile: Profile

        public init(isOn: Bool, profile: Profile) {
            self.isOn = isOn
            self.profile = profile
        }

        public static let off = Sound(isOn: false, profile: .preset(.flat))
    }

    public var sound: Sound { Sound(isOn: isOn, profile: profile) }

    /// What the engine would play with this sound: `nil` when it changes nothing.
    public func output(of sound: Sound) -> EqualizerCurve? {
        let curve = curve(of: sound.profile)
        return sound.isOn && !curve.isFlat ? curve : nil
    }

    /// Goes over to a sound a device remembers.
    public mutating func play(_ sound: Sound) {
        profile = exists(sound.profile) ? sound.profile : .preset(.flat)
        isOn = sound.isOn
    }

    public func exists(_ profile: Profile) -> Bool {
        if case .own(let id) = profile { own.contains { $0.id == id } } else { true }
    }

    /// Back to the preset as it comes.
    public mutating func reset() {
        if case .preset(let preset) = profile { edits[preset.rawValue] = nil }
    }

    /// Keeps the curve in use as a new profile, and gives the preset it came from back its
    /// own.
    public mutating func save(as name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let new = OwnProfile(id: UUID(), name: name, curve: curve)
        reset()
        own.append(new)
        profile = .own(new.id)
    }

    public mutating func rename(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = own.firstIndex(where: { $0.id == id }) else { return }
        own[index].name = name
    }

    public mutating func delete(_ id: UUID) {
        own.removeAll { $0.id == id }
        if profile == .own(id) { profile = .preset(.flat) }
    }

    /// The person's first, then the app's.
    public var allProfiles: [Profile] {
        own.map { .own($0.id) } + EqualizerPreset.allCases.map { .preset($0) }
    }
}

