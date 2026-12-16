import SwiftUI
import UIKit

@main
struct MarqueeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var app = AppState()
    @StateObject private var downloads = DownloadManager.shared

    init() {
        URLCache.shared = URLCache(memoryCapacity: 64 * 1024 * 1024, diskCapacity: 512 * 1024 * 1024, diskPath: "images")
        TabBarStyle.apply()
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

/// Tab bar from the wireframe: a near-black bar, the open tab in white, the others in grey.
enum TabBarStyle {
    static func apply() {
        let off = UIColor(white: 0.56, alpha: 1)
        let item = UITabBarItemAppearance(style: .stacked)
        item.normal.iconColor = off
        item.normal.titleTextAttributes = [.foregroundColor: off]
        item.selected.iconColor = .white
        item.selected.titleTextAttributes = [.foregroundColor: UIColor.white]

        let bar = UITabBarAppearance()
        bar.configureWithOpaqueBackground()
        bar.backgroundColor = UIColor(white: 0.08, alpha: 1)
        bar.shadowColor = UIColor(white: 0.15, alpha: 1)
        bar.stackedLayoutAppearance = item
        bar.inlineLayoutAppearance = item
        bar.compactInlineLayoutAppearance = item
        UITabBar.appearance().standardAppearance = bar
        UITabBar.appearance().scrollEdgeAppearance = bar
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
        TabView(selection: $app.selectedTab) {
            nav(HomeView()).tabItem { Label("Home", systemImage: "house") }.tag(0)
            nav(LiveTVView()).tabItem { Label("Live TV", systemImage: "antenna.radiowaves.left.and.right") }.tag(1)
            nav(SearchView()).tabItem { Label("Search", systemImage: "magnifyingglass") }.tag(2)
            nav(DownloadsView()).tabItem { Label("Downloads", systemImage: "arrow.down.circle") }.tag(3)
            nav(MoreView()).tabItem { Label("More", systemImage: "line.3.horizontal") }.tag(4)
        }
        .task {
            if let r = try? await Updates.latest(), r.build > Updates.currentBuild {
                app.update = r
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
