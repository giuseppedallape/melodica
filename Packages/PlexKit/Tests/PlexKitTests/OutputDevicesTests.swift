import Foundation
import Testing
@testable import PlexKit

@Suite struct OutputDevicesTests {
    private let speaker = AudioOutput(kind: .builtIn, name: "Speaker", uid: "Speaker")
    private let airpods = AudioOutput(kind: .bluetooth, name: "AirPods Max", uid: "A0:B1:C2:D3:E4:F5-tacl")
    private let cable = AudioOutput(kind: .usb, name: "AirPods Max USB Audio", uid: "AppleUSBAudioEngine:Apple:AirPods Max:SERIAL:1")
    private let rock = Equalizer.Sound(isOn: true, profile: .preset(.rock))
    private let bass = Equalizer.Sound(isOn: true, profile: .preset(.bassBoost))

    private func equalizer(_ sound: Equalizer.Sound) -> Equalizer {
        var equalizer = Equalizer()
        equalizer.play(sound)
        return equalizer
    }

    /// The speaker first, then the headphones with their own sound.
    private func twoDevices() -> OutputDevices {
        var devices = OutputDevices()
        _ = devices.connect(speaker, playing: equalizer(.off))
        _ = devices.connect(airpods, playing: equalizer(.off))
        devices.remember(bass)
        return devices
    }

    @Test func aBluetoothDeviceIsItsAddress() {
        let call = AudioOutput(kind: .bluetooth, name: "Renamed", uid: "A0:B1:C2:D3:E4:F5-tsco")
        let onTheMac = AudioOutput(kind: .bluetooth, name: "AirPods Max", uid: "a0-b1-c2-d3-e4-f5:output")
        #expect(call.key == airpods.key)
        #expect(onTheMac.key == airpods.key)
        #expect(AudioOutput(kind: .bluetooth, name: "AirPods Max", uid: "A0:B1:C2:D3:E4:F6-tacl").key != airpods.key)
        // No address: the name.
        #expect(AudioOutput(kind: .bluetooth, name: "Aid", uid: "whatever-it-is-here").key == "bluetooth:aid")
    }

    @Test func otherOutputsGoByNameOrKind() {
        // The phone in another language, the cable in another port.
        #expect(AudioOutput(kind: .usb, name: "AirPods Max con audio USB", uid: "AppleUSBAudioEngine:Apple:AirPods Max:SERIAL:2").key == cable.key)
        #expect(AudioOutput(kind: .usb, name: "K3", uid: "AppleUSBAudioEngine:FiiO:K3:14200000:1").key
                == AudioOutput(kind: .usb, name: "K3", uid: "AppleUSBAudioEngine:FiiO:K3:01100000:1").key)
        #expect(AudioOutput(kind: .builtIn, name: "Altoparlante", uid: "Speaker").key == speaker.key)
        #expect(AudioOutput(kind: .airPlay, name: "Kitchen", uid: "x").key != AudioOutput(kind: .airPlay, name: "Bedroom", uid: "x").key)
    }

    @Test func theSoundFromBeforeDevicesStaysForAll() {
        var devices = OutputDevices()
        let change = devices.connect(speaker, playing: equalizer(rock))
        #expect(change?.isNew == true)
        #expect(change?.sound == nil)
        #expect(devices.defaultSound == rock)
        #expect(devices.connect(airpods, playing: equalizer(rock))?.sound == nil)
        #expect(devices.current.map(devices.sound) == rock)
    }

    @Test func eachDeviceComesBackWithItsSound() {
        var devices = twoDevices()
        #expect(devices.connect(speaker, playing: equalizer(bass))?.sound == .off)
        #expect(devices.all.map(\.kind) == [.builtIn, .bluetooth])
        let back = devices.connect(airpods, playing: equalizer(.off))
        #expect(back?.isNew == false)
        #expect(back?.sound == bass)
        #expect(devices.all.count == 2)
        #expect(devices.all.first?.id == devices.current?.id)
    }

    @Test func sameOutputAgainIsNoChange() {
        var devices = twoDevices()
        let renamed = AudioOutput(kind: .bluetooth, name: "My AirPods", uid: "A0:B1:C2:D3:E4:F5-tacl")
        #expect(devices.connect(renamed, playing: equalizer(bass)) == nil)
        #expect(devices.current?.systemName == "My AirPods")
    }

    @Test func newDevicesPlayWithTheDefault() {
        var devices = twoDevices()
        devices.defaultSound = rock
        let change = devices.connect(cable, playing: equalizer(bass))
        #expect(change?.isNew == true)
        #expect(change?.sound == rock)
        #expect(devices.current?.sound == nil)
    }

    @Test func oneSoundForAllLeavesEverythingAlone() {
        var devices = twoDevices()
        devices.mode = .same
        #expect(devices.connect(speaker, playing: equalizer(bass))?.sound == nil)
        devices.remember(rock)
        #expect(devices.current?.sound == nil)
    }

    @Test func combinedConnectionsAreOneDevice() throws {
        var devices = twoDevices()
        let headphones = try #require(devices.current?.id)
        _ = devices.connect(cable, playing: equalizer(bass))
        let wired = try #require(devices.current?.id)
        devices.update(wired) { $0.customSymbol = "star" }
        devices.combine(wired, into: headphones)
        #expect(devices.all.count == 2)
        // Still playing on the cable: that's the same device now, with its sound.
        #expect(devices.current?.id == headphones)
        #expect(devices.current?.sound == bass)
        #expect(devices.current?.kind == .usb)
        #expect(devices.current?.customSymbol == "star")
        #expect(devices.current?.customName == "AirPods Max")
        #expect(devices.connect(airpods, playing: equalizer(bass)) == nil)
        #expect(devices.current?.kind == .bluetooth)

        devices.separate(cable.key, from: headphones)
        #expect(devices.all.count == 3)
        let apart = devices.connect(cable, playing: equalizer(bass))
        #expect(apart?.isNew == false)
        #expect(devices.current?.id != headphones)
        #expect(devices.current?.sound == bass)
    }

    @Test func theDeviceInUseIsNotForgotten() throws {
        var devices = twoDevices()
        let current = try #require(devices.current?.id), other = try #require(devices.all.last?.id)
        devices.forget(current)
        #expect(devices.all.count == 2)
        devices.forget(other)
        #expect(devices.all.map(\.id) == [current])
    }

    @Test func aDeletedProfileGivesWayToTheDefault() throws {
        var own = Equalizer()
        own.save(as: "Mine")
        let mine = Equalizer.Sound(isOn: true, profile: own.profile)
        var devices = twoDevices()
        devices.remember(mine)
        devices.defaultSound = mine
        devices.profileDeleted(mine.profile)
        #expect(devices.current?.sound == nil)
        #expect(devices.defaultSound == .off)
        // A device restored with it anyway plays flat.
        var other = Equalizer()
        other.play(mine)
        #expect(other.output == .flat)
    }

    @Test func survivesBeingSaved() throws {
        let devices = twoDevices()
        #expect(try JSONDecoder().decode(OutputDevices.self, from: JSONEncoder().encode(devices)) == devices)
    }

    /// Saved by the version before devices had their own sound.
    @Test func readsTheEqualizerAlreadySaved() throws {
        let saved = #"{"own":[{"curve":[5,5,4,2,0,0,-9,0,0,0],"id":"F347B604-7E93-494E-A0A3-5305785369BA","name":"Mine"}],"edits":{},"profile":{"own":{"_0":"F347B604-7E93-494E-A0A3-5305785369BA"}},"isOn":true}"#
        let equalizer = try JSONDecoder().decode(Equalizer.self, from: Data(saved.utf8))
        #expect(equalizer.isOn)
        #expect(equalizer.ownProfile?.name == "Mine")
        #expect(equalizer.curve[6] == -9)
    }
}
