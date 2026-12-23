import PlexKit
import SwiftUI

extension View {
    /// What there is to say when the music moves to another device, at the top. The
    /// equalizer it opens takes the background given, if any.
    func presentsDeviceNotices(panelBackground: Color? = nil) -> some View {
        modifier(DeviceNotices(panelBackground: panelBackground))
    }
}

private struct DeviceNotices: ViewModifier {
    @Environment(OutputMonitor.self) private var outputs: OutputMonitor?
    @Environment(AppSettings.self) private var settings
    let panelBackground: Color?

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if let outputs, let notice = outputs.notice, let device = settings.outputDevices[notice.device] {
                DeviceNoticeView(notice: notice, device: device, panelBackground: panelBackground)
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .id(notice.id)
                    .transition(.move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.9)))
            }
        }
    }
}

/// The device and the profile it plays with. A tap opens the equalizer; when Orfea asks,
/// the answers are under it.
private struct DeviceNoticeView: View {
    @Environment(OutputMonitor.self) private var outputs
    @Environment(AppSettings.self) private var settings
    @Environment(\.horizontalSizeClass) private var widthClass
    let notice: OutputMonitor.Notice
    let device: OutputDevice
    let panelBackground: Color?

    @State private var showsEqualizer = false
    @State private var drag: CGFloat = 0

    #if os(macOS)
    /// Under the notice: the Mac names the notice's edge, iOS the arrow's.
    private static let arrow: Edge = .bottom
    private static let nameFont = Font.body.weight(.semibold)
    private static let detailFont = Font.subheadline
    #else
    private static let arrow: Edge = .top
    private static let nameFont = Font.subheadline.weight(.semibold)
    private static let detailFont = Font.footnote
    #endif

    private var sound: Equalizer.Sound { settings.outputDevices.sound(of: device) }

    var body: some View {
        VStack(spacing: 14) {
            Button { openEqualizer() } label: { heading }
                .buttonStyle(.plain)
                .accessibilityHint(Text("Equalizer"))
            if notice.asks { answers }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, notice.asks ? 16 : 10)
        .frame(maxWidth: notice.asks ? 360 : nil)
        .glassEffect(glass, in: .rect(cornerRadius: notice.asks ? 30 : 28, style: .continuous))
        .popover(isPresented: $showsEqualizer, arrowEdge: Self.arrow) {
            EqualizerPopover(isSheet: widthClass == .compact)
                .modifier(PanelBackground(color: panelBackground))
        }
        .onChange(of: showsEqualizer) { _, isShown in
            outputs.isHeld = isShown
            if !isShown { outputs.dismiss() }
        }
        .offset(y: drag)
        // Up and away, as the system's banners.
        .simultaneousGesture(
            DragGesture(minimumDistance: 8)
                .onChanged { drag = min($0.translation.height, 0) + max($0.translation.height, 0) * 0.15 }
                .onEnded { value in
                    if value.translation.height < -20 || value.predictedEndTranslation.height < -60 {
                        outputs.dismiss()
                    } else {
                        withAnimation(.spring(duration: 0.3)) { drag = 0 }
                    }
                }
        )
    }

    /// Over the player, in its colour: white on glass would vanish over a light cover.
    private var glass: Glass {
        if let panelBackground { .regular.tint(panelBackground.opacity(0.7)).interactive() } else { .regular.interactive() }
    }

    private var heading: some View {
        HStack(spacing: 12) {
            Image(systemName: device.symbol)
                .font(.system(size: 22, weight: .medium))
                .frame(minWidth: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: device.name)
                    .font(Self.nameFont)
                HStack(spacing: 5) {
                    if notice.asks {
                        Text("Which equalizer profile?")
                    } else {
                        if notice.isNew { Text("New Device") }
                        Image(systemName: "slider.vertical.3")
                            .imageScale(.small)
                            .accessibilityHidden(true)
                        if sound.isOn { settings.equalizer.title(of: sound) } else { Text("Equalizer Off") }
                    }
                }
                .font(Self.detailFont)
                .foregroundStyle(panelBackground == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.white.opacity(0.75)))
            }
            .lineLimit(1)
            if notice.asks { Spacer(minLength: 0) }
        }
        .padding(.trailing, notice.asks ? 0 : 6)
        .contentShape(.rect)
    }

    /// Its own sound, what was playing before, or any other.
    private var answers: some View {
        HStack(spacing: 8) {
            answer(settings.equalizer.title(of: sound), isMain: true) { outputs.dismiss() }
            if notice.previous != sound {
                answer(settings.equalizer.title(of: notice.previous)) {
                    settings.outputDevices.update(device.id) { $0.sound = notice.previous }
                    outputs.dismiss()
                }
            }
            answer(Text("Other…")) { openEqualizer() }
        }
    }

    private func answer(_ title: Text, isMain: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            title
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(isMain ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(isMain ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.secondary), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }

    private func openEqualizer() {
        outputs.isHeld = true
        showsEqualizer = true
    }
}

private struct PanelBackground: ViewModifier {
    let color: Color?

    func body(content: Content) -> some View {
        if let color {
            // As the player's own button does.
            content.presentationBackground(color).preferredColorScheme(.dark)
        } else {
            #if os(iOS)
            // Readable over a colourful page.
            content.presentationBackground(.thickMaterial)
            #else
            content
            #endif
        }
    }
}
