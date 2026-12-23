import PlexKit
import SwiftUI

/// How a device shows: its name, its symbol, how it's connected.
extension OutputDevice {
    var name: String { customName ?? systemName }

    /// The person's symbol, else the one that suits it.
    var symbol: String { customSymbol ?? suggestedSymbol }

    /// The system tells no product model, only the device's name, so it goes by that; a
    /// device renamed past recognition gets the symbol of its kind.
    var suggestedSymbol: String {
        for connection in connections {
            if let named = Self.named(connection) { return named }
        }
        return kind.symbol
    }

    /// Most specific names first ("AirPods Pro" before "AirPods").
    private static let names: [(String, String)] = [
        ("airpods max", "airpods.max"),
        ("airpods pro", "airpods.pro"),
        ("airpods 4", "airpods.gen4"),
        ("airpods", "airpods"),
        ("powerbeats pro", "beats.powerbeats.pro"),
        ("beats fit pro", "beats.fitpro"),
        ("studio buds", "beats.studiobuds"),
        ("solo buds", "beats.solobuds"),
        ("beats", "beats.headphones"),
        ("homepod mini", "homepod.mini"),
        ("homepod", "homepod"),
        ("apple tv", "appletv"),
    ]

    private static let ownSpeakers: [(String, String)] = [
        ("iphone", "iphone"),
        ("ipad", "ipad"),
        ("macbook", "laptopcomputer"),
        ("mac studio", "macstudio"),
        ("mac mini", "macmini"),
    ]

    /// How it's connected; the device's own speaker looks like the device.
    static func symbol(of connection: AudioOutput) -> String {
        (connection.kind == .builtIn ? named(connection) : nil) ?? connection.kind.symbol
    }

    private static func named(_ output: AudioOutput) -> String? {
        let name = output.name.lowercased()
        return (output.kind == .builtIn ? ownSpeakers : names).first { name.contains($0.0) }?.1
    }

    /// The other ones most likely to be this same thing, connected another way, first.
    func likelyTwins(in others: [OutputDevice]) -> [OutputDevice] {
        func isAlike(_ other: OutputDevice) -> Bool {
            guard other.kind != kind else { return false }
            let names = [systemName.lowercased(), other.systemName.lowercased()]
            return names[0].contains(names[1]) || names[1].contains(names[0])
        }
        return others.filter(isAlike) + others.filter { !isAlike($0) }
    }
}

extension AudioOutput.Kind {
    var title: LocalizedStringResource {
        switch self {
        case .builtIn: "Speaker"
        case .wired: "Wired"
        case .bluetooth: "Bluetooth"
        case .usb: "USB"
        case .airPlay: "AirPlay"
        case .carPlay: "CarPlay"
        case .hdmi: "HDMI"
        case .other: "Audio Output"
        }
    }

    var symbol: String {
        switch self {
        #if os(macOS)
        case .builtIn: "desktopcomputer"
        #else
        case .builtIn: "iphone"
        #endif
        case .wired, .bluetooth: "headphones"
        case .usb: "cable.connector"
        case .airPlay: "hifispeaker"
        case .carPlay: "car"
        case .hdmi: "tv"
        case .other: "speaker.wave.2"
        }
    }
}

extension OutputDevices.ChangeMode {
    var title: LocalizedStringKey {
        switch self {
        case .silent: "Change Automatically"
        case .notify: "Change and Tell Me"
        case .ask: "Ask Me"
        case .same: "One Sound for All"
        }
    }

    var explanation: LocalizedStringKey {
        switch self {
        case .silent: "Each device plays with its own equalizer profile, without a word."
        case .notify: "Each device plays with its own equalizer profile, and a brief notice says which."
        case .ask: "Orfea asks which equalizer profile to use. Until you answer, the device plays with its last one."
        case .same: "The equalizer stays as it is, whatever you listen on."
        }
    }
}

/// The symbols to choose from for a device.
enum DeviceSymbols {
    struct Group: Identifiable {
        let title: LocalizedStringResource
        let symbols: [String]
        var id: String { symbols[0] }
    }

    static let groups = [
        Group(title: "Headphones", symbols: [
            "headphones", "headphones.over.ear", "earbuds", "earbuds.case", "airpods.max", "airpods.pro", "airpods.gen4", "airpods",
            "beats.headphones", "beats.earphones", "beats.fitpro", "beats.studiobuds", "beats.solobuds", "beats.powerbeats.pro", "hearingdevice.ear",
        ]),
        Group(title: "Speakers", symbols: [
            "hifispeaker", "hifispeaker.2", "homepod", "homepod.mini", "homepod.2", "homepod.and.homepod.mini", "hifireceiver", "speaker.wave.2",
            "radio", "megaphone", "airplayaudio", "cable.connector",
        ]),
        Group(title: "Screens and Computers", symbols: [
            "tv", "appletv", "display", "iphone", "ipad", "laptopcomputer", "desktopcomputer", "macmini", "macstudio", "visionpro", "gamecontroller",
        ]),
        Group(title: "On the Move", symbols: [
            "car", "suv.side", "bus", "tram", "airplane", "bicycle", "scooter", "sailboat", "figure.run", "figure.walk", "dumbbell", "backpack", "suitcase", "tent", "beach.umbrella",
        ]),
        Group(title: "Home", symbols: [
            "house", "sofa", "bed.double", "fork.knife", "bathtub", "lamp.desk", "building.2", "washer", "cup.and.saucer", "book",
        ]),
        Group(title: "Just Because", symbols: [
            "guitars", "pianokeys", "music.mic", "music.note", "opticaldisc", "recordingtape", "star", "heart", "bolt", "flame", "moon.stars", "sun.max", "sparkles", "party.popper", "leaf", "pawprint", "crown",
        ]),
    ]
}
