import SwiftUI
import PlexKit

/// Connects to Navidrome (or any Subsonic server): address, name and password.
/// The password is turned into a salted token straight away and never stored.
struct SubsonicSignInView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    /// The last address that answered, offered again next time.
    @AppStorage("subsonic.lastAddress") private var address = ""
    @AppStorage("subsonic.lastUser") private var user = ""
    @State private var password = ""
    @State private var working = false
    @State private var error: String?
    @FocusState private var focus: Field?

    private enum Field { case address, user, password }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://music.example.com", text: $address)
                        .textContentType(.URL)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        #endif
                        .focused($focus, equals: .address)
                        .onSubmit { focus = .user }
                } header: {
                    Text("Server Address")
                } footer: {
                    Text("Navidrome, or any server that speaks Subsonic.")
                }

                Section {
                    TextField("Name", text: $user)
                        .textContentType(.username)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .focused($focus, equals: .user)
                        .onSubmit { focus = .password }
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .focused($focus, equals: .password)
                        .onSubmit { Task { await signIn() } }
                } footer: {
                    Text("Melodica keeps a token made from your password, never the password itself.")
                }

                Section {
                    Button {
                        Task { await signIn() }
                    } label: {
                        HStack {
                            Text("Sign In")
                            if working { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(address.isEmpty || user.isEmpty || password.isEmpty)
                }

                if let error {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Navidrome")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
            .disabled(working)
            .onAppear { focus = address.isEmpty ? .address : (user.isEmpty ? .user : .password) }
        }
    }

    private func signIn() async {
        var text = address.trimmingCharacters(in: .whitespaces)
        if !text.contains("://") { text = "https://" + text }
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text), url.host() != nil else {
            error = String(localized: "That doesn't look like an address.")
            return
        }
        working = true
        defer { working = false }
        let credentials = SubsonicClient.Credentials(user: user.trimmingCharacters(in: .whitespaces), password: password)
        password = ""
        do {
            let response = try await SubsonicClient(baseURL: url, credentials: credentials).ping()
            address = url.absoluteString
            error = nil
            let name = response.type.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? url.host() ?? "Subsonic"
            dismiss()
            await app.openSubsonic(.init(url: url, serverName: name, credentials: credentials))
        } catch PlexError.unauthorized {
            error = String(localized: "Wrong name or password.")
        } catch let urlError as URLError {
            error = urlError.localizedDescription
        } catch {
            // A web page, a 404, JSON that isn't Subsonic's…
            self.error = String(localized: "No Subsonic server answers at this address.")
        }
    }
}
