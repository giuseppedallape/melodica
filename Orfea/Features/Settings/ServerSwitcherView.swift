import SwiftUI

/// Settings → Server: the servers Orfea knows, the open one ticked. Sign-ins are kept,
/// so switching back needs no new sign-in.
struct ServerSwitcherView: View {
    @Environment(AppModel.self) private var app
    @State private var signsIn: AppModel.ServerKind?
    @State private var confirmsSignOut: AppModel.ServerKind?

    var body: some View {
        Form {
            Section {
                ForEach(AppModel.ServerKind.allCases) { kind in
                    row(kind)
                }
            } footer: {
                Text("Orfea remembers your sign-ins, so you can switch back and forth without signing in again.")
            }

            if app.activeKind == .plex, app.library != nil {
                Section {
                    Button("Choose Another Plex Server") { app.chooseAnotherServer() }
                }
            }

            let signedIn = AppModel.ServerKind.allCases.filter { app.account(for: $0) != nil }
            if !signedIn.isEmpty {
                Section {
                    ForEach(signedIn) { kind in
                        Button("Sign Out of \(kind.title)", role: .destructive) { confirmsSignOut = kind }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Server")
        .sheet(item: $signsIn) { ServerSignInSheet(kind: $0).softTopEdge() }
        .confirmationDialog(
            confirmsSignOut.map { "Sign out of \($0.title)?" } ?? "",
            isPresented: Binding { confirmsSignOut != nil } set: { if !$0 { confirmsSignOut = nil } },
            titleVisibility: .visible,
            presenting: confirmsSignOut
        ) { kind in
            Button("Sign Out", role: .destructive) { Task { await app.forget(kind) } }
        } message: { kind in
            if kind == app.activeKind {
                Text("Orfea will open another server you're signed in to, if there is one.")
            }
        }
    }

    private func row(_ kind: AppModel.ServerKind) -> some View {
        let account = app.account(for: kind)
        let isOpen = kind == app.activeKind && app.library != nil
        return Button {
            guard !isOpen else { return }
            if account != nil || kind == .plex {
                Task { await app.switchTo(kind) }
            } else {
                signsIn = kind
            }
        } label: {
            HStack(spacing: 12) {
                ServerKindIcon(kind: kind, size: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(kind.title)
                        .foregroundStyle(.primary)
                    Text(account ?? String(localized: "Not signed in"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if isOpen {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.tint)
                        .accessibilityLabel("In Use")
                } else if account == nil {
                    Text("Sign In")
                        .foregroundStyle(.tint)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
