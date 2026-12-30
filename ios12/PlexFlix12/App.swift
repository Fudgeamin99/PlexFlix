import UIKit
import VideoToolbox

@UIApplicationMain
final class AppDelegate: UIResponder, UIApplicationDelegate {
    static var backgroundCompletion: (() -> Void)?
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        PlexHeaders.device = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        PlexServer.canPlayHEVC = VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC)
        URLCache.shared = URLCache(memoryCapacity: 8 * 1024 * 1024, diskCapacity: 200 * 1024 * 1024, diskPath: "images")

        UINavigationBar.appearance().barStyle = .black
        UINavigationBar.appearance().isTranslucent = false
        UINavigationBar.appearance().barTintColor = .black
        UINavigationBar.appearance().tintColor = .white
        UITabBar.appearance().barStyle = .black
        UITabBar.appearance().isTranslucent = false
        UITabBar.appearance().barTintColor = UIColor(white: 0.08, alpha: 1)
        UITabBar.appearance().tintColor = .white

        let w = UIWindow(frame: UIScreen.main.bounds)
        w.tintColor = .brand
        w.rootViewController = RootViewController()
        w.makeKeyAndVisible()
        window = w
        return true
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        Self.backgroundCompletion = completionHandler
        _ = DownloadManager.shared
    }
}

/// Shows sign-in, the profile picker or the main tabs.
final class RootViewController: UIViewController {
    private var shown: UIViewController?
    private let observers = Observers()

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        UIDevice.current.userInterfaceIdiom == .pad ? .all : .portrait
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .page
        observers.on(.phaseChanged) { [weak self] in self?.update() }
        update()
    }

    private func update() {
        let next: UIViewController
        switch App.shared.phase {
        case .signedOut: next = SignInViewController()
        case .profiles: next = ProfilesViewController()
        case .ready: next = TabsViewController()
        }
        shown?.willMove(toParent: nil)
        shown?.view.removeFromSuperview()
        shown?.removeFromParent()
        addChild(next)
        view.fill(with: next.view)
        next.didMove(toParent: self)
        shown = next
    }
}

final class TabsViewController: UITabBarController {
    override func viewDidLoad() {
        super.viewDidLoad()
        viewControllers = [
            tab(HomeViewController(), "Home", Icon.home),
            tab(LiveTVViewController(), "Live TV", Icon.tv),
            tab(SearchViewController(), "Search", Icon.search),
            tab(DownloadsViewController(), "Downloads", Icon.download),
            tab(MoreViewController(style: .grouped), "More", Icon.menu),
        ]
        Updates.latest { result in
            guard case .success(let found) = result, let r = found, r.build > Updates.currentBuild else { return }
            App.shared.update = r
        }
    }

    private func tab(_ vc: UIViewController, _ title: String, _ icon: UIImage) -> UIViewController {
        vc.title = title
        let nav = UINavigationController(rootViewController: vc)
        nav.tabBarItem = UITabBarItem(title: title, image: icon, selectedImage: icon)
        return nav
    }
}

struct PlayRequest {
    var item: PlexItem?
    var localFile: URL?
    var fromStart = false
    var live: LiveChannel?
    var channels: [LiveChannel] = []
}

/// The signed-in account, the chosen server and what to play.
final class App {
    static let shared = App()

    enum Phase { case signedOut, profiles, ready }

    private(set) var phase: Phase {
        didSet { NotificationCenter.default.post(name: .phaseChanged, object: nil) }
    }
    private(set) var server: ServerConnection? {
        didSet {
            persist()
            if server != oldValue { NotificationCenter.default.post(name: .serverChanged, object: nil) }
        }
    }
    private(set) var servers: [PlexResource] = []
    private(set) var profileName: String
    private(set) var accountToken: String?
    private var userToken: String?
    var update: Updates.Release? {
        didSet { NotificationCenter.default.post(name: .updateFound, object: nil) }
    }

    var api: PlexServer? { server.map { PlexServer(conn: $0) } }

    private init() {
        let d = UserDefaults.standard
        accountToken = d.string(forKey: "accountToken")
        userToken = d.string(forKey: "userToken")
        profileName = d.string(forKey: "profileName") ?? ""
        server = d.data(forKey: "server").flatMap { try? JSONDecoder().decode(ServerConnection.self, from: $0) }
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

    // MARK: Account

    func signedIn(token: String) {
        accountToken = token
        persist()
        phase = .profiles
    }

    func choose(user: HomeUser, pin: String?, done: @escaping Done<Void>) {
        guard let account = accountToken else { return }

        func use(_ token: String) {
            PlexTV.servers(token: token) { result in
                switch result {
                case .failure(let e):
                    done(.failure(e))
                case .success(let list):
                    let best = list.first { $0.clientIdentifier == self.server?.machineID }
                        ?? list.first { $0.owned == true }
                        ?? list.first
                    guard let pick = best else { return done(.failure(PlexError.noServer)) }
                    PlexTV.connect(pick, fallbackToken: token) { result in
                        switch result {
                        case .failure(let e):
                            done(.failure(e))
                        case .success(let conn):
                            self.userToken = token
                            self.profileName = user.title
                            self.servers = list
                            self.server = conn
                            done(.success(()))
                            self.phase = .ready
                        }
                    }
                }
            }
        }

        if user.isAccountFallback { return use(account) }
        PlexTV.switchUser(uuid: user.uuid, pin: pin, token: account) { result in
            switch result {
            case .failure(let e): done(.failure(e))
            case .success(let token): use(token)
            }
        }
    }

    func loadServers(done: @escaping Done<Void> = { _ in }) {
        guard let t = userToken ?? accountToken else { return }
        PlexTV.servers(token: t) { result in
            if let list = result.value { self.servers = list }
            done(result.map { _ in () })
        }
    }

    func use(_ res: PlexResource, done: @escaping Done<Void>) {
        PlexTV.connect(res, fallbackToken: userToken ?? accountToken ?? "") { result in
            if let conn = result.value { self.server = conn }
            done(result.map { _ in () })
        }
    }

    /// Re-finds the current server's best address (e.g. after leaving home Wi-Fi).
    func reconnect(done: @escaping Done<Void>) {
        loadServers { result in
            if case .failure = result { return done(result) }
            guard let r = self.servers.first(where: { $0.clientIdentifier == self.server?.machineID }) ?? self.servers.first else {
                return done(.failure(PlexError.noServer))
            }
            self.use(r, done: done)
        }
    }

    func switchProfile() { phase = .profiles }

    func signOut() {
        accountToken = nil
        userToken = nil
        servers = []
        profileName = ""
        server = nil
        phase = .signedOut
    }

    // MARK: Playing

    func play(_ item: PlexItem, fromStart: Bool = false, from vc: UIViewController) {
        guard item.type == "show" || item.type == "season" else {
            return present(PlayRequest(item: item, localFile: DownloadManager.shared.localURL(for: item.ratingKey),
                                       fromStart: fromStart), from: vc)
        }
        guard let api = api else { return }
        let show = item.type == "season" ? (item.parentRatingKey ?? item.ratingKey) : item.ratingKey
        api.allLeaves(show) { [weak vc] result in
            guard let vc = vc else { return }
            switch result {
            case .failure(let e): vc.alert(e.localizedDescription)
            case .success(let eps):
                guard let ep = PlexServer.nextUp(in: eps) else { return vc.alert("No episodes found.") }
                self.play(ep, fromStart: fromStart, from: vc)
            }
        }
    }

    func playLive(_ channel: LiveChannel, channels: [LiveChannel], from vc: UIViewController) {
        present(PlayRequest(live: channel, channels: channels), from: vc)
    }

    private func present(_ request: PlayRequest, from vc: UIViewController) {
        guard vc.view.window != nil, vc.presentedViewController == nil else { return }
        PlayerViewController.current?.close()   // e.g. still running in the mini player
        let p = PlayerViewController(request: request)
        p.modalPresentationStyle = .fullScreen
        vc.present(p, animated: true)
    }

    /// Screens reload shortly after playback, once the server has saved the new position.
    func playbackEnded() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            NotificationCenter.default.post(name: .watchStateChanged, object: nil)
        }
    }
}

/// Checks GitHub for a newer iOS 12 build.
enum Updates {
    /// "owner/name" of the repository this app was built from (filled in by the build).
    static var repo: String {
        Bundle.main.object(forInfoDictionaryKey: "PlexFlixUpdateRepo") as? String ?? ""
    }

    struct Release {
        let build: Int
        let page: URL
    }

    static var currentBuild: Int {
        Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0
    }

    static func latest(done: @escaping Done<Release?>) {
        guard repo.contains("/"), let url = URL(string: "https://api.github.com/repos/\(repo)/releases?per_page=50") else {
            return done(.success(nil))
        }
        var r = URLRequest(url: url)
        r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        r.timeoutInterval = 15
        Net.fetch(r, parse: { d, status in
            guard status == 200 else { throw PlexError.http(status) }
            return parse(d)
        }, done: done)
    }

    static func parse(_ d: Data) -> Release? {
        let list = (try? JSONSerialization.jsonObject(with: d)) as? [[String: Any]] ?? []
        return list.compactMap { rel -> Release? in
            guard let tag = rel["tag_name"] as? String, tag.hasPrefix("ios12-"), let n = Int(tag.dropFirst(6)),
                  let page = (rel["html_url"] as? String).flatMap({ URL(string: $0) }) else { return nil }
            return Release(build: n, page: page)
        }.max { $0.build < $1.build }
    }
}
