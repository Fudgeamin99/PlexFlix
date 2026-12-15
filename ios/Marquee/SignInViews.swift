import SwiftUI

struct SignInView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.openURL) private var openURL
    @State private var pin: PlexPin?
    @State private var waiting = false
    @State private var error: String?

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Text("PLEXFLIX")
                .font(.system(size: 44, weight: .heavy))
                .foregroundColor(.brand)
            Text("Your Plex libraries, Netflix-style.")
                .foregroundColor(.secondary)
            Spacer()
            if waiting {
                ProgressView("Waiting for you to sign in to Plex…")
                if let pin {
                    Text("Code: \(pin.code)").font(.footnote.monospaced()).foregroundColor(.secondary)
                }
            }
            Button {
                Task { await start() }
            } label: {
                Text(waiting ? "Open Plex sign-in again" : "Sign in with Plex")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.borderedProminent)
            if let error {
                Text(error).font(.footnote).foregroundColor(.red).multilineTextAlignment(.center)
            }
        }
        .padding(24)
    }

    private func start() async {
        error = nil
        do {
            let p: PlexPin
            if let existing = pin {
                p = existing
            } else {
                p = try await PlexTV.createPin()
                pin = p
            }
            if let url = PlexTV.authURL(code: p.code) { openURL(url) }
            if waiting { return }
            waiting = true
            for _ in 0..<150 {
                try await Task.sleep(nanoseconds: 2_000_000_000)
                let check = try await PlexTV.checkPin(p.id)
                if let token = check.authToken, !token.isEmpty {
                    app.signedIn(token: token)
                    return
                }
            }
            self.error = "Sign-in timed out. Try again."
            pin = nil
            waiting = false
        } catch {
            self.error = error.localizedDescription
            pin = nil
            waiting = false
        }
    }
}

struct ProfilesView: View {
    @EnvironmentObject var app: AppState
    @State private var users: [HomeUser] = []
    @State private var loading = true
    @State private var error: String?
    @State private var busyUser: String?
    @State private var pinUser: HomeUser?

    private let columns = [GridItem(.flexible(), spacing: 20), GridItem(.flexible(), spacing: 20)]

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                HStack {
                    Text("PLEXFLIX").font(.system(size: 20, weight: .heavy)).foregroundColor(.brand)
                    Spacer()
                    Button("Sign out") { app.signOut() }.font(.subheadline)
                }
                Text("Who's watching?").font(.title2.weight(.bold)).padding(.top, 16)
                if loading { ProgressView() }
                LazyVGrid(columns: columns, spacing: 24) {
                    ForEach(users) { u in
                        Button { select(u) } label: { avatar(u) }
                            .buttonStyle(.plain)
                            .disabled(busyUser != nil)
                    }
                }
                .padding(.horizontal, 16)
                if let error {
                    Text(error).font(.footnote).foregroundColor(.red).multilineTextAlignment(.center)
                }
            }
            .padding(24)
        }
        .task { await load() }
        .sheet(item: $pinUser) { u in
            PinSheet(user: u) { pin in
                pinUser = nil
                select(u, pin: pin)
            }
        }
    }

    private func avatar(_ u: HomeUser) -> some View {
        VStack(spacing: 10) {
            AsyncImage(url: u.thumb.flatMap { URL(string: $0) }) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    Color.card.overlay(Text(String(u.title.prefix(1))).font(.largeTitle.bold()))
                }
            }
            .frame(width: 120, height: 120)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(alignment: .bottomTrailing) {
                if u.protected {
                    Image(systemName: "lock.fill")
                        .font(.caption)
                        .padding(6)
                        .background(Circle().fill(Color.black))
                        .padding(6)
                }
            }
            .overlay {
                if busyUser == u.id { ProgressView() }
            }
            Text(u.title).font(.subheadline)
        }
    }

    private func select(_ u: HomeUser, pin: String? = nil) {
        if u.protected && pin == nil {
            pinUser = u
            return
        }
        busyUser = u.id
        error = nil
        Task {
            do {
                try await app.choose(user: u, pin: pin)
            } catch {
                self.error = error.localizedDescription
            }
            busyUser = nil
        }
    }

    private func load() async {
        guard let token = app.accountToken else { return }
        defer { loading = false }
        if let list = try? await PlexTV.homeUsers(token: token), !list.isEmpty {
            users = list
        } else if let acct = try? await PlexTV.account(token: token) {
            users = [HomeUser(id: acct.uuid, uuid: acct.uuid, title: acct.title ?? acct.username ?? "Me",
                              thumb: acct.thumb, protected: false, isAccountFallback: true)]
        } else {
            error = "Couldn't load your Plex account. Check your connection, or sign out and back in."
        }
    }
}

struct PinSheet: View {
    let user: HomeUser
    let onDone: (String) -> Void
    @State private var pin = ""
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            VStack(spacing: 20) {
                Text("Enter the PIN for \(user.title)").font(.headline)
                SecureField("4-digit PIN", text: $pin)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .font(.title2)
                    .frame(height: 50)
                    .background(Color.card)
                    .cornerRadius(8)
                    .focused($focused)
                Button {
                    onDone(pin)
                } label: {
                    Text("Continue").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(pin.count < 4)
                Spacer()
            }
            .padding(24)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onAppear { focused = true }
        }
    }
}
