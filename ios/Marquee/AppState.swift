import SwiftUI
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    static var orientationLock: UIInterfaceOrientationMask = .portrait
    static var backgroundCompletion: (() -> Void)?

    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.orientationLock
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                      completionHandler: @escaping () -> Void) {
        Self.backgroundCompletion = completionHandler
        _ = DownloadManager.shared
    }
}

@MainActor
enum Orientation {
    static func lock(_ mask: UIInterfaceOrientationMask, rotateTo orientation: UIInterfaceOrientation) {
        AppDelegate.orientationLock = mask
        UIDevice.current.setValue(orientation.rawValue, forKey: "orientation")
        UIViewController.attemptRotationToDeviceOrientation()
    }
}

struct PlayRequest: Identifiable {
    let id = UUID()
    let item: PlexItem?
    let localFile: URL?
    let fromStart: Bool
    var live: LiveChannel? = nil
    var channels: [LiveChannel] = []
}

@MainActor
final class AppState: ObservableObject {
    enum Phase { case signedOut, profiles, ready }

    @Published var phase: Phase = .signedOut
    @Published private(set) var server: ServerConnection?
    @Published var servers: [PlexResource] = []
    @Published var profileName = ""
    @Published var nowPlaying: PlayRequest?
    @Published var banner: String?
    /// Changes whenever watch state may have changed, so screens reload.
    @Published var refreshToken = UUID()
    /// A newer PlexFlix build found when the app opened; Home shows a banner for it and More offers to install it.
    @Published var update: Updates.Release?
    /// The open tab (0 Home … 4 More), so the update banner can jump to More.
    @Published var selectedTab = 0

    /// "Alex Brown" → "AB", for the profile badge on Home and More.
    var profileInitials: String {
        let letters = profileName.split(separator: " ").prefix(2).compactMap { $0.first }.map { String($0).uppercased() }
        return letters.isEmpty ? "?" : letters.joined()
    }

    private(set) var accountToken: String?
    private var userToken: String?

    var api: PlexServer? { server.map { PlexServer(conn: $0) } }

    init() {
        let d = UserDefaults.standard
        accountToken = d.string(forKey: "accountToken")
        userToken = d.string(forKey: "userToken")
        profileName = d.string(forKey: "profileName") ?? ""
        if let data = d.data(forKey: "server") {
            server = try? JSONDecoder().decode(ServerConnection.self, from: data)
        }
        if accountToken == nil {
            phase = .signedOut
        } else if userToken != nil && server != nil {
            phase = .ready
        } else {
            phase = .profiles
        }
    }

    private func persist() {
        let d = UserDefaults.standard
        d.set(accountToken, forKey: "accountToken")
        d.set(userToken, forKey: "userToken")
        d.set(profileName, forKey: "profileName")
        d.set(server.flatMap { try? JSONEncoder().encode($0) }, forKey: "server")
    }

    func signedIn(token: String) {
        accountToken = token
        persist()
        phase = .profiles
    }

    func choose(user: HomeUser, pin: String?) async throws {
        guard let acct = accountToken else { return }
        let token: String
        if user.isAccountFallback {
            token = acct
        } else {
            token = try await PlexTV.switchUser(uuid: user.uuid, pin: pin, token: acct)
        }
        userToken = token
        profileName = user.title
        try await loadServers()
        let preferred = servers.first { $0.clientIdentifier == server?.machineID }
            ?? servers.first { $0.owned == true }
            ?? servers.first
        guard let preferred else { throw PlexError.noServer }
        server = try await PlexTV.connect(preferred, fallbackToken: token)
        persist()
        phase = .ready
    }

    func loadServers() async throws {
        guard let t = userToken ?? accountToken else { return }
        servers = try await PlexTV.servers(token: t)
    }

    func use(_ res: PlexResource) async {
        do {
            server = try await PlexTV.connect(res, fallbackToken: userToken ?? accountToken ?? "")
            persist()
        } catch {
            banner = error.localizedDescription
        }
    }

    /// Re-finds the current server's best address (e.g. after leaving home Wi-Fi).
    func reconnect() async {
        do {
            try await loadServers()
            guard let r = servers.first(where: { $0.clientIdentifier == server?.machineID }) ?? servers.first else {
                throw PlexError.noServer
            }
            server = try await PlexTV.connect(r, fallbackToken: userToken ?? accountToken ?? "")
            persist()
        } catch {
            banner = error.localizedDescription
        }
    }

    func switchProfile() {
        phase = .profiles
    }

    func signOut() {
        accountToken = nil
        userToken = nil
        server = nil
        servers = []
        profileName = ""
        persist()
        phase = .signedOut
    }

    func play(_ item: PlexItem, fromStart: Bool = false) async {
        var target = item
        if item.type == "show" || item.type == "season" {
            guard let api else { return }
            do {
                let showKey = item.type == "season" ? (item.parentRatingKey ?? item.ratingKey) : item.ratingKey
                guard let ep = try await api.nextEpisode(show: showKey) else {
                    banner = "No episodes found."
                    return
                }
                target = ep
            } catch {
                banner = error.localizedDescription
                return
            }
        }
        nowPlaying = PlayRequest(item: target,
                                 localFile: DownloadManager.shared.localURL(for: target.ratingKey),
                                 fromStart: fromStart)
    }

    func playLive(_ channel: LiveChannel, lineup: [LiveChannel]) {
        nowPlaying = PlayRequest(item: nil, localFile: nil, fromStart: false, live: channel, channels: lineup)
    }

    /// The player that is on screen or in the mini player.
    private(set) var activePlayer: PlayerModel?

    func playerModel(for req: PlayRequest) -> PlayerModel {
        if let m = activePlayer, m.request?.id == req.id || m.request == nil { return m }
        activePlayer?.stop()
        let m = PlayerModel()
        m.onPiPStarted = { [weak self, weak m] in
            // Close the full-screen player so the app can be used while the mini player runs.
            guard let self, let m, self.activePlayer === m else { return }
            if self.nowPlaying != nil { self.nowPlaying = nil }
        }
        m.onPiPRestore = { [weak self, weak m] in
            guard let self, let m, self.activePlayer === m, let r = m.request else { return }
            if self.nowPlaying?.id != r.id { self.nowPlaying = r }
        }
        m.onPiPStopped = { [weak self, weak m] in
            // Mini player closed with its X: end playback.
            guard let self, let m, self.activePlayer === m, self.nowPlaying == nil else { return }
            m.stop()
            self.playerClosed(m)
        }
        activePlayer = m
        return m
    }

    func playerClosed(_ m: PlayerModel) {
        guard activePlayer === m else { return }
        activePlayer = nil
        playbackEnded()
    }

    func playbackEnded() {
        Task {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            refreshToken = UUID()
        }
    }
}
