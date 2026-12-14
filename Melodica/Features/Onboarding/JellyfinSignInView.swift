import SwiftUI
import PlexKit

/// Connects to a Jellyfin server: its address, then Quick Connect (a code approved from
/// another Jellyfin app, no password typed here) or a name and password, then the library.
struct JellyfinSignInView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    private enum Step {
        case address
        case quickConnect(code: String)
        case password
        case library([JellyfinClient.View])
    }

    @State private var step = Step.address
    /// The last address that answered, offered again next time.
    @AppStorage("jellyfin.lastAddress") private var address = ""
    @State private var user = ""
    @State private var password = ""
    @State private var working = false
    @State private var error: String?
    @State private var client: JellyfinClient?
    @State private var info: JellyfinClient.PublicInfo?
    @State private var session: JellyfinClient.Session?
    @State private var quickConnectTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            Form {
                content
                if let error {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Jellyfin")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
            .disabled(working)
        }
        .onDisappear { quickConnectTask?.cancel() }
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .address:
            Section {
                TextField("http://192.168.1.10:8096", text: $address)
                    .textContentType(.URL)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    #endif
                    .onSubmit { Task { await checkAddress() } }
            } header: {
                Text("Server Address")
            } footer: {
                Text("The address you open Jellyfin at in a browser.")
            }
            Section {
                Button {
                    Task { await checkAddress() }
                } label: {
                    HStack {
                        Text("Continue")
                        if working { Spacer(); ProgressView() }
                    }
                }
                .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty)
            }

        case .quickConnect(let code):
            Section {
                VStack(spacing: 14) {
                    Text(code)
                        .font(.system(size: 44, weight: .bold, design: .rounded).monospacedDigit())
                        .tracking(6)
                        .textSelection(.enabled)
                    ProgressView()
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            } header: {
                Text(info?.serverName ?? "Quick Connect")
            } footer: {
                Text("In Jellyfin on another device, open your profile, choose Quick Connect and enter this code.")
            }
            Section {
                Button("Sign In with Name and Password") {
                    quickConnectTask?.cancel()
                    step = .password
                }
            }

        case .password:
            Section {
                TextField("Name", text: $user)
                    .textContentType(.username)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                SecureField("Password", text: $password)
                    .textContentType(.password)
                    .onSubmit { Task { await signInWithPassword() } }
            } header: {
                Text(info?.serverName ?? "Jellyfin")
            }
            Section {
                Button {
                    Task { await signInWithPassword() }
                } label: {
                    HStack {
                        Text("Sign In")
                        if working { Spacer(); ProgressView() }
                    }
                }
                .disabled(user.isEmpty)
            }

        case .library(let libraries):
            Section("Choose a Library") {
                ForEach(libraries, id: \.id) { library in
                    Button(library.name) { Task { await open(library) } }
                }
            }
        }
    }

    // MARK: Steps

    private func checkAddress() async {
        var text = address.trimmingCharacters(in: .whitespaces)
        if !text.contains("://") { text = "http://" + text }
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text), url.host() != nil else {
            error = String(localized: "That doesn't look like an address.")
            return
        }
        working = true
        defer { working = false }
        let client = JellyfinClient(baseURL: url, deviceID: app.clientInfo.identifier)
        do {
            info = try await client.publicInfo()
            address = url.absoluteString
            self.client = client
            error = nil
            startQuickConnect(client)
        } catch {
            self.error = String(localized: "No Jellyfin server answers at this address.")
        }
    }

    private func startQuickConnect(_ client: JellyfinClient) {
        quickConnectTask = Task {
            do {
                let quickConnect = try await client.startQuickConnect()
                step = .quickConnect(code: quickConnect.code)
                let session = try await client.finishQuickConnect(quickConnect)
                await signedIn(session)
            } catch is CancellationError {
            } catch {
                // Quick Connect turned off on the server: name and password instead.
                guard !Task.isCancelled else { return }
                step = .password
            }
        }
    }

    private func signInWithPassword() async {
        guard let client, !user.isEmpty else { return }
        working = true
        defer { working = false }
        do {
            let session = try await client.signIn(user: user, password: password)
            password = ""
            await signedIn(session)
        } catch PlexError.unauthorized {
            error = String(localized: "Wrong name or password.")
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func signedIn(_ session: JellyfinClient.Session) async {
        guard let client else { return }
        self.session = session
        error = nil
        do {
            let libraries = try await client.signedIn(token: session.token).musicLibraries(userID: session.userID)
            switch libraries.count {
            case 0: error = String(localized: "This server has no music library.")
            case 1: await open(libraries[0])
            default: step = .library(libraries)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func open(_ library: JellyfinClient.View) async {
        guard let client, let info, let session else { return }
        dismiss()
        await app.openJellyfin(.init(url: client.baseURL, serverID: info.id, serverName: info.serverName,
                                     session: session, library: library))
    }
}
