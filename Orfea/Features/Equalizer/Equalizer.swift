import Foundation
import PlexKit
import SwiftUI

/// The equalizer as the person left it: on or off, the profile in use, what they changed
/// in the ones the app comes with, and the ones they made.
///
/// Every profile can be adjusted. The app's own remember the change and can go back to how
/// they were; the person's are simply theirs, and change for good.
struct Equalizer: Codable, Equatable {
    var isOn = false
    private(set) var profile: Profile = .preset(.flat)
    private(set) var own: [OwnProfile] = []
    /// Presets adjusted by the person, by `EqualizerPreset.rawValue`.
    private var edits: [String: EqualizerCurve] = [:]

    enum Profile: Codable, Hashable {
        case preset(EqualizerPreset)
        case own(UUID)
    }

    struct OwnProfile: Codable, Hashable, Identifiable {
        let id: UUID
        var name: String
        var curve: EqualizerCurve
    }

    /// What the engine plays: `nil` when it's off.
    var output: EqualizerCurve? { isOn ? curve : nil }
    /// Whether the sound is really being changed (flat isn't).
    var isShaping: Bool { isOn && !curve.isFlat }

    /// The curve in use. Setting it adjusts the profile in use, and turns the equalizer on:
    /// whoever moves a band wants to hear it.
    var curve: EqualizerCurve {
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

    func curve(of profile: Profile) -> EqualizerCurve {
        switch profile {
        case .preset(let preset): edits[preset.rawValue] ?? preset.curve
        case .own(let id): own.first { $0.id == id }?.curve ?? .flat
        }
    }

    /// A preset the person adjusted.
    func isEdited(_ profile: Profile) -> Bool {
        if case .preset(let preset) = profile { edits[preset.rawValue] != nil } else { false }
    }

    var ownProfile: OwnProfile? {
        if case .own(let id) = profile { own.first { $0.id == id } } else { nil }
    }

    /// Choosing a profile turns the equalizer on.
    mutating func choose(_ profile: Profile) {
        self.profile = profile
        isOn = true
    }

    /// Back to the preset as it comes.
    mutating func reset() {
        if case .preset(let preset) = profile { edits[preset.rawValue] = nil }
    }

    /// Keeps the curve in use as a new profile, and gives the preset it came from back its
    /// own.
    mutating func save(as name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let new = OwnProfile(id: UUID(), name: name, curve: curve)
        reset()
        own.append(new)
        profile = .own(new.id)
    }

    mutating func rename(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = own.firstIndex(where: { $0.id == id }) else { return }
        own[index].name = name
    }

    mutating func delete(_ id: UUID) {
        own.removeAll { $0.id == id }
        if profile == .own(id) { profile = .preset(.flat) }
    }

    func title(of profile: Profile) -> Text {
        switch profile {
        case .preset(let preset): Text(preset.title)
        case .own(let id): Text(verbatim: own.first { $0.id == id }?.name ?? "")
        }
    }

    /// The person's first, then the app's.
    var allProfiles: [Profile] {
        own.map { .own($0.id) } + EqualizerPreset.allCases.map { .preset($0) }
    }
}

extension EqualizerPreset {
    var title: LocalizedStringKey {
        switch self {
        case .flat: "Flat"
        case .bassBoost: "Bass Boost"
        case .deepBass: "Deep Bass"
        case .bassCut: "Less Bass"
        case .trebleBoost: "Treble Boost"
        case .trebleCut: "Less Treble"
        case .vocals: "Vocals"
        case .loudness: "Loudness"
        case .acoustic: "Acoustic"
        case .classical: "Classical"
        case .electronic: "Electronic"
        case .hipHop: "Hip-Hop"
        case .jazz: "Jazz"
        case .pop: "Pop"
        case .rnb: "R&B"
        case .rock: "Rock"
        case .smallSpeakers: "Small Speakers"
        case .car: "In the Car"
        case .night: "Late Night"
        case .spoken: "Spoken Word"
        }
    }

    static let sound: [EqualizerPreset] = [.flat, .bassBoost, .deepBass, .bassCut, .trebleBoost, .trebleCut, .vocals, .loudness]
    static let music: [EqualizerPreset] = [.acoustic, .classical, .electronic, .hipHop, .jazz, .pop, .rnb, .rock]
    static let moment: [EqualizerPreset] = [.smallSpeakers, .car, .night, .spoken]
}
