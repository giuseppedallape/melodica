import PlexKit
import SwiftUI
#if DEBUG
import notify
#endif
#if os(iOS)
import AVFoundation
#else
import CoreAudio
#endif

/// Follows where the sound goes. A new device is remembered, a known one gets its sound
/// back, and when the settings say so the person is told, or asked.
@Observable
final class OutputMonitor {
    /// What to say about the device just connected.
    struct Notice: Identifiable, Equatable {
        let id = UUID()
        let device: OutputDevice.ID
        let isNew: Bool
        let asks: Bool
        /// What was playing before: another answer to the question.
        let previous: Equalizer.Sound
    }

    /// On screen now.
    private(set) var notice: Notice?

    /// Music playing with the app in sight. Nothing is said before: headphones connected
    /// with the phone in a pocket are news when it comes out.
    var isListening = false {
        didSet { if isListening != oldValue { show() } }
    }
    /// The equalizer is open from the notice: it stays as long as that does.
    @ObservationIgnored var isHeld = false

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var waiting: Notice?
    @ObservationIgnored private var showing: Task<Void, Never>?

    init(settings: AppSettings) {
        self.settings = settings
        #if DEBUG
        if let test = UserDefaults.standard.string(forKey: "OutputTest") { play(test); return }
        #endif
        observe()
        refresh()
    }

    /// Looks at where the sound goes now.
    func refresh() {
        guard let output = Self.current() else { return }
        connected(output)
    }

    private func connected(_ output: AudioOutput) {
        let previous = settings.equalizer.sound
        var devices = settings.outputDevices
        let isFirst = devices.all.isEmpty
        let change = devices.connect(output, playing: settings.equalizer)
        settings.outputDevices = devices
        guard let change else { return }
        // Whatever was about the device before no longer matters.
        waiting = nil
        dismiss()
        // A new device is worth a word only to who uses the equalizer.
        let isUsed = devices.defaultSound.isOn || devices.all.contains { $0.sound?.isOn == true }
        guard devices.mode == .notify || devices.mode == .ask, !isFirst, change.sound != nil || (change.isNew && isUsed) else { return }
        waiting = Notice(device: change.device, isNew: change.isNew, asks: devices.mode == .ask, previous: previous)
        show()
    }

    // MARK: The notice

    private func show() {
        guard isListening, waiting != nil, notice == nil else { return }
        showing?.cancel()
        showing = Task {
            // After the system's own banner, which comes down for AirPods in the same place.
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, isListening, let next = waiting else { return }
            waiting = nil
            withAnimation(.spring(duration: 0.5, bounce: 0.2)) { notice = next }
            announce(next)
            // A question waits for its answer.
            guard !next.asks else { return }
            repeat {
                try? await Task.sleep(for: .seconds(4))
                if Task.isCancelled { return }
            } while isHeld
            hide()
        }
    }

    func dismiss() {
        showing?.cancel()
        hide()
    }

    private func hide() {
        isHeld = false
        guard notice != nil else { return }
        withAnimation(.smooth(duration: 0.35)) { notice = nil }
    }

    private func announce(_ notice: Notice) {
        guard let device = settings.outputDevices[notice.device] else { return }
        let sound = settings.equalizer.name(of: settings.outputDevices.sound(of: device))
        AccessibilityNotification.Announcement(device.name + ", " + String(localized: "Equalizer") + ", " + sound).post()
    }

    // MARK: The system

    #if os(iOS)
    private func observe() {
        let center = NotificationCenter.default
        // Changes made while the app was suspended may not be told.
        for name in [AVAudioSession.routeChangeNotification, UIApplication.willEnterForegroundNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
    }

    private static func current() -> AudioOutput? {
        let ports = AVAudioSession.sharedInstance().currentRoute.outputs
        guard let port = ports.first, !port.portName.isEmpty else { return nil }
        // Several AirPlay speakers together are a device of their own, whatever their order.
        if port.portType == .airPlay, ports.count > 1 {
            return AudioOutput(kind: .airPlay, name: ports.map(\.portName).sorted().formatted(.list(type: .and, width: .narrow)), uid: port.uid)
        }
        let kind: AudioOutput.Kind = switch port.portType {
        // A USB device can report itself as plain headphones (AirPods Max on the cable do):
        // its USB audio engine gives it away.
        case _ where port.portType == .usbAudio || port.uid.hasPrefix("AppleUSBAudioEngine"): .usb
        case .bluetoothA2DP, .bluetoothLE, .bluetoothHFP: .bluetooth
        case .airPlay: .airPlay
        case .headphones, .lineOut: .wired
        case .HDMI: .hdmi
        case .builtInSpeaker, .builtInReceiver: .builtIn
        case .carAudio: .carPlay
        default: .other
        }
        // "Speaker" is what the system calls it: here it's one of several devices.
        return AudioOutput(kind: kind, name: kind == .builtIn ? UIDevice.current.localizedModel : port.portName, uid: port.uid)
    }
    #else
    private func observe() {
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    private static func current() -> AudioOutput? {
        guard let device: AudioObjectID = value(kAudioHardwarePropertyDefaultOutputDevice, of: AudioObjectID(kAudioObjectSystemObject), or: 0),
              device != kAudioObjectUnknown,
              let name = string(kAudioObjectPropertyName, of: device), !name.isEmpty,
              let uid = string(kAudioDevicePropertyDeviceUID, of: device) else { return nil }
        let transport: UInt32 = value(kAudioDevicePropertyTransportType, of: device, or: 0) ?? 0
        let kind: AudioOutput.Kind = switch transport {
        // The jack is a device of its own.
        case kAudioDeviceTransportTypeBuiltIn: uid.localizedCaseInsensitiveContains("headphone") ? .wired : .builtIn
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: .bluetooth
        case kAudioDeviceTransportTypeUSB: .usb
        case kAudioDeviceTransportTypeAirPlay: .airPlay
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: .hdmi
        default: .other
        }
        return AudioOutput(kind: kind, name: name, uid: uid)
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private static func value<T: BitwiseCopyable>(_ selector: AudioObjectPropertySelector, of object: AudioObjectID, or start: T) -> T? {
        var address = address(selector), value = start, size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func string(_ selector: AudioObjectPropertySelector, of object: AudioObjectID) -> String? {
        var address = address(selector), text: Unmanaged<CFString>?, size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &text) == noErr else { return nil }
        return text?.takeRetainedValue() as String?
    }
    #endif

    #if DEBUG
    /// `-OutputTest "builtIn|iPhone|x;bluetooth|AirPods Max|A0:…"`: these devices in place
    /// of the real ones, the first at once and the next at every
    /// `notifyutil -p dev.orfea.nextOutput`, around again.
    private func play(_ test: String) {
        let outputs = test.components(separatedBy: ";").compactMap { step -> AudioOutput? in
            let parts = step.components(separatedBy: "|")
            guard parts.count == 3, let kind = AudioOutput.Kind(rawValue: parts[0]) else { return nil }
            return AudioOutput(kind: kind, name: parts[1], uid: parts[2])
        }
        guard let first = outputs.first else { return }
        connected(first)
        var step = 0, token: Int32 = 0
        notify_register_dispatch("dev.orfea.nextOutput", &token, .main) { [weak self] _ in
            MainActor.assumeIsolated {
                step = (step + 1) % outputs.count
                self?.connected(outputs[step])
            }
        }
    }
    #endif
}
