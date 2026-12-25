import SwiftUI

/// The welcome screen: where the music is (Plex, Jellyfin or Navidrome), then signing in.
struct SignInView: View {
    @Environment(AppModel.self) private var app
    @State private var signsIn: AppModel.ServerKind?

    var body: some View {
        ScrollView {
            VStack(spacing: 36) {
                VStack(spacing: 14) {
                    Image(systemName: "music.note.house.fill")
                        .font(.system(size: 72))
                        .foregroundStyle(.tint)
                        .symbolEffect(.bounce, options: .nonRepeating)
                        .padding(.bottom, 6)
                    Text("Welcome to Orfea")
                        .font(.largeTitle.bold())
                    Text("Your music, from your own server, on all your Apple devices.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)

                if case .awaitingApproval = app.phase {
                    approval
                } else {
                    choices
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 48)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .sheet(item: $signsIn) { ServerSignInSheet(kind: $0).softTopEdge() }
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Where's your music?")
                .font(.title3.bold())
                .padding(.leading, 4)

            ForEach(AppModel.ServerKind.allCases) { kind in
                Button {
                    if kind == .plex { app.signIn() } else { signsIn = kind }
                } label: {
                    HStack(spacing: 14) {
                        ServerKindIcon(kind: kind)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(kind.title)
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text(kind.blurb)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.forward")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(14)
                    .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))
                    .contentShape(.rect(cornerRadius: 22, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            Text("You can add more servers and switch between them any time in Settings.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
                .padding(.top, 4)
        }
    }

    private var approval: some View {
        VStack(spacing: 14) {
            ServerKindIcon(kind: .plex, size: 56)
            ProgressView()
            Text("Approve Orfea on plex.tv to continue.")
                .multilineTextAlignment(.center)
            Button("Open plex.tv Again") { app.reopenSignInPage() }
                .buttonStyle(.glass)
            Button("Cancel", role: .cancel) { app.cancelSignIn() }
        }
    }
}
