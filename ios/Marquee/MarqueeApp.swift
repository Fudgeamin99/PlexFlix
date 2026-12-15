import SwiftUI

@main
struct MarqueeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var app = AppState()
    @StateObject private var downloads = DownloadManager.shared

    init() {
        URLCache.shared = URLCache(memoryCapacity: 64 * 1024 * 1024, diskCapacity: 512 * 1024 * 1024, diskPath: "images")
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(downloads)
                .preferredColorScheme(.dark)
                .tint(.brand)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        switch app.phase {
        case .signedOut: SignInView()
        case .profiles: ProfilesView()
        case .ready: MainTabView()
        }
    }
}

struct MainTabView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var downloads: DownloadManager

    var body: some View {
        TabView {
            nav(HomeView()).tabItem { Label("Home", systemImage: "house") }
            nav(LiveTVView()).tabItem { Label("Live TV", systemImage: "antenna.radiowaves.left.and.right") }
            nav(SearchView()).tabItem { Label("Search", systemImage: "magnifyingglass") }
            nav(DownloadsView()).tabItem { Label("Downloads", systemImage: "arrow.down.circle") }
            nav(MoreView()).tabItem { Label("More", systemImage: "line.3.horizontal") }
        }
        .task {
            if let r = try? await Updates.latest(), r.build > Updates.currentBuild {
                app.banner = "PlexFlix build \(r.build) is available. Get it from More › Check for updates."
            }
        }
        .fullScreenCover(item: $app.nowPlaying) { req in
            PlayerScreen(request: req, model: app.playerModel(for: req))
                .environmentObject(app)
                .environmentObject(downloads)
        }
        .overlay(alignment: .top) {
            if let b = app.banner {
                Text(b)
                    .font(.footnote)
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(Color.red.opacity(0.85))
                    .onTapGesture { app.banner = nil }
                    .task(id: b) {
                        try? await Task.sleep(nanoseconds: 4_000_000_000)
                        if app.banner == b { app.banner = nil }
                    }
            }
        }
    }

    private func nav<V: View>(_ v: V) -> some View {
        NavigationView { v }.navigationViewStyle(.stack)
    }
}
