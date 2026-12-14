import SwiftUI

extension AppModel.ServerKind {
    var title: String {
        switch self {
        case .plex: "Plex"
        case .jellyfin: "Jellyfin"
        case .subsonic: "Navidrome"
        }
    }

    var blurb: LocalizedStringKey {
        switch self {
        case .plex: "Sign in with your Plex account."
        case .jellyfin: "The free, open-source media server."
        case .subsonic: "Or any server that speaks Subsonic."
        }
    }

    var symbol: String {
        switch self {
        case .plex: "chevron.right"
        case .jellyfin: "triangle.fill"
        case .subsonic: "music.note"
        }
    }

    /// Each project's own colours, so the choice reads at a glance.
    var gradient: Gradient {
        switch self {
        case .plex: Gradient(colors: [Color(red: 0.97, green: 0.71, blue: 0.13), Color(red: 0.90, green: 0.55, blue: 0.04)])
        case .jellyfin: Gradient(colors: [Color(red: 0.67, green: 0.36, blue: 0.76), Color(red: 0.00, green: 0.64, blue: 0.86)])
        case .subsonic: Gradient(colors: [Color(red: 0.25, green: 0.55, blue: 1.00), Color(red: 0.11, green: 0.33, blue: 0.85)])
        }
    }
}

/// A server's badge: its symbol, white, on its colours.
struct ServerKindIcon: View {
    let kind: AppModel.ServerKind
    var size: CGFloat = 44

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            .fill(LinearGradient(gradient: kind.gradient, startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: kind.symbol)
                    .font(.system(size: size * 0.44, weight: .heavy))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)
    }
}

/// The sheet that signs in to a Jellyfin or Subsonic server.
struct ServerSignInSheet: View {
    let kind: AppModel.ServerKind

    var body: some View {
        switch kind {
        case .jellyfin: JellyfinSignInView()
        case .subsonic: SubsonicSignInView()
        case .plex: EmptyView()
        }
    }
}
