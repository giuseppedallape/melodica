import PlexKit
import SwiftUI

extension Equalizer {
    func title(of profile: Profile) -> Text { Text(verbatim: name(of: profile)) }

    func title(of sound: Sound) -> Text { Text(verbatim: name(of: sound)) }

    func name(of sound: Sound) -> String {
        sound.isOn ? name(of: sound.profile) : String(localized: "Off")
    }

    func name(of profile: Profile) -> String {
        switch profile {
        case .preset(let preset): String(localized: preset.title)
        case .own(let id): own.first { $0.id == id }?.name ?? ""
        }
    }
}

extension EqualizerPreset {
    var title: LocalizedStringResource {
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
