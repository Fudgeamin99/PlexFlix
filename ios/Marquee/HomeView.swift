import SwiftUI

struct HomeView: View {
    @EnvironmentObject var app: AppState
    @State private var sections: [PlexSection] = []
    @State private var selected: String?
    @State private var hubs: [PlexHub] = []
    @State private var error: String?
    @State private var loading = true
    @State private var sectionsServer: String?
    @StateObject private var libraries = HomeLibraries()

    private var videoSections: [PlexSection] { sections.filter { $0.type == "movie" || $0.type == "show" } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let u = app.update {
                    UpdateBanner(update: u)
                }
                chips
                if let error {
                    ErrorBox(message: error) {
                        await app.reconnect()
                        await load()
                    }
                }
                if loading && hubs.isEmpty {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 300)
                }
                if let hero {
                    HeroView(item: hero)
                }
                ForEach(hubs) { hub in
                    HubRow(hub: hub)
                }
                // Below the usual rows: every library on All, or the whole of the chosen one.
                if !hubs.isEmpty || (!loading && error == nil) {
                    if let s = videoSections.first(where: { $0.key == selected }) {
                        LibraryWall(pager: libraries.pager(s))
                    } else if selected == nil {
                        LazyVStack(alignment: .leading, spacing: 24) {
                            ForEach(videoSections) { s in
                                let pager = libraries.pager(s)
                                LibraryShelf(pager: pager).id(ObjectIdentifier(pager))
                            }
                        }
                    }
                }
            }
            .padding(.bottom, 24)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Text("PLEXFLIX").font(.system(size: 24, weight: .black)).foregroundColor(.brand)
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                HStack(spacing: 0) {
                    ServerMenu()
                    ProfileBadge()
                }
            }
        }
        .task(id: reloadKey) { await load() }
        .refreshable { await refresh() }
    }

    private func refresh() async {
        libraries.reset()
        await load()
    }

    private var reloadKey: String {
        (selected ?? "all") + "|" + (app.server?.baseURL.absoluteString ?? "") + "|" + app.refreshToken.uuidString
    }

    private var hero: PlexItem? {
        let pool = hubs.filter { !$0.isContinue }.flatMap { $0.items }
        return pool.first { $0.type == "movie" || $0.type == "show" } ?? pool.first
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("All", key: nil)
                ForEach(videoSections) { s in
                    chip(s.title, key: s.key)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func chip(_ title: String, key: String?) -> some View {
        let on = selected == key
        return Button {
            guard selected != key else { return }
            libraries.reset()
            selected = key
        } label: {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .padding(.horizontal, 16)
                .frame(height: 34)
                .foregroundColor(on ? .black : .white)
                .background(Capsule().fill(on ? Color.white : Color.clear))
                .overlay(Capsule().stroke(on ? Color.clear : Color(white: 0.23), lineWidth: 1))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
    }

    private func load() async {
        guard let api = app.api else { return }
        loading = true
        defer { loading = false }
        if sectionsServer != app.server?.machineID {
            // Another server: its libraries are different ones.
            sectionsServer = app.server?.machineID
            sections = []
            hubs = []
            libraries.reset()
            if selected != nil {
                selected = nil   // starts this again, for All
                return
            }
        }
        do {
            if sections.isEmpty { sections = try await api.sections() }
            hubs = try await api.homeHubs(section: selected)
            error = nil
        } catch is CancellationError {
            return
        } catch {
            if (error as? URLError)?.code == .cancelled { return }
            self.error = error.localizedDescription
        }
    }
}

/// One library, A to Z, fetched a page at a time as it is scrolled.
@MainActor
final class LibraryPager: ObservableObject {
    let section: PlexSection
    @Published private(set) var items: [PlexItem] = []
    @Published private(set) var failed = false
    @Published private(set) var done = false
    private var loading = false
    private var fetched = 0
    private var seen = Set<String>()

    init(section: PlexSection) { self.section = section }

    var isEmpty: Bool { done && items.isEmpty }

    /// Call as each poster appears; fetches the next page when the end is close.
    func appeared(_ item: PlexItem, api: PlexServer?) {
        let near = items.count > 12 ? items[items.count - 12].ratingKey : nil
        if !failed, item.ratingKey == near || item.ratingKey == items.last?.ratingKey { more(api) }
    }

    func more(_ api: PlexServer?) {
        guard let api, !loading, !done else { return }
        loading = true
        if failed { failed = false }
        Task {
            do {
                let page = try await api.sectionItems(section, start: fetched, size: 60)
                fetched += page.items.count
                // The list can shift between pages if the server adds something meanwhile.
                items += page.items.filter { seen.insert($0.ratingKey).inserted }
                done = page.items.isEmpty || fetched >= page.total
            } catch {
                failed = true
            }
            loading = false
        }
    }
}

/// Keeps each library's place while Home scrolls.
@MainActor
final class HomeLibraries: ObservableObject {
    private var pagers: [String: LibraryPager] = [:]

    func pager(_ s: PlexSection) -> LibraryPager {
        if let p = pagers[s.key] { return p }
        let p = LibraryPager(section: s)
        pagers[s.key] = p
        return p
    }

    func reset() {
        objectWillChange.send()
        pagers = [:]
    }
}

private struct LibraryTitle: View {
    let section: PlexSection
    let link: String

    var body: some View {
        HStack {
            Text("All \(section.title)").font(.headline).lineLimit(1)
            Spacer()
            NavigationLink(destination: LibraryGridView(section: section)) {
                HStack(spacing: 4) {
                    Text(link)
                    Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                }
                .font(.footnote.weight(.semibold))
                .foregroundColor(Color(white: 0.8))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("\(link), \(section.title)")
        }
        .padding(.horizontal, 16)
    }
}

private struct LoadingOrRetry: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var pager: LibraryPager

    var body: some View {
        if pager.failed {
            Button("Couldn't load. Try again") { pager.more(app.api) }
                .font(.footnote.weight(.semibold))
                .foregroundColor(.white)
                .frame(minHeight: 44)
        } else {
            ProgressView()
        }
    }
}

/// On All: one library as a row that scrolls sideways through everything in it.
struct LibraryShelf: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var pager: LibraryPager

    var body: some View {
        if !pager.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                LibraryTitle(section: pager.section, link: "See all")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 10) {
                        ForEach(pager.items) { item in
                            NavigationLink(destination: DetailView(ratingKey: item.detailKey)) {
                                PosterCard(item: item)
                            }
                            .buttonStyle(.plain)
                            .onAppear { pager.appeared(item, api: app.api) }
                        }
                        if !pager.done {
                            LoadingOrRetry(pager: pager).padding(.horizontal, 24).frame(height: 165)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .frame(minHeight: 190)
            }
            .onAppear { if pager.items.isEmpty { pager.more(app.api) } }
        }
    }
}

/// On one category: everything in that library, as a wall of posters.
struct LibraryWall: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var pager: LibraryPager

    var body: some View {
        if !pager.isEmpty {
            LazyVStack(alignment: .leading, spacing: 6) {
                LibraryTitle(section: pager.section, link: "Sort and filter")
                    .onAppear { if pager.items.isEmpty { pager.more(app.api) } }
                    .id(ObjectIdentifier(pager))   // a fresh pager starts loading again
                LazyVGrid(columns: posterColumns, spacing: 16) {
                    ForEach(pager.items) { item in
                        NavigationLink(destination: DetailView(ratingKey: item.detailKey)) {
                            PosterCard(item: item)
                        }
                        .buttonStyle(.plain)
                        .onAppear { pager.appeared(item, api: app.api) }
                    }
                }
                .padding(.horizontal, 16)
                if !pager.done {
                    LoadingOrRetry(pager: pager).padding().frame(maxWidth: .infinity)
                }
            }
        }
    }
}

struct HeroView: View {
    @EnvironmentObject var app: AppState
    let item: PlexItem

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.clear
                .overlay(PlexImage(path: item.posterPath, width: 760, height: 1140))
                .clipped()
            LinearGradient(
                gradient: Gradient(stops: [
                    .init(color: .clear, location: 0.42),
                    .init(color: Color(white: 0.08).opacity(0.94), location: 0.9),
                ]),
                startPoint: .top, endPoint: .bottom
            )
            VStack(spacing: 10) {
                Text(item.displayTitle)
                    .font(.system(size: 28, weight: .heavy))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                Text(item.metaLine).font(.system(size: 13)).foregroundColor(Color(white: 0.83))
                HStack(spacing: 10) {
                    Button {
                        Task { await app.play(item) }
                    } label: {
                        Label("Play", systemImage: "play.fill")
                            .font(.system(size: 16, weight: .bold))
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(Color.white)
                            .foregroundColor(.black)
                            .cornerRadius(8)
                    }
                    NavigationLink(destination: DetailView(ratingKey: item.detailKey)) {
                        Label("More info", systemImage: "info.circle")
                            .font(.system(size: 16, weight: .bold))
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(Color.white.opacity(0.18))
                            .foregroundColor(.white)
                            .cornerRadius(8)
                    }
                }
                .padding(.top, 4)
            }
            .padding(16)
        }
        .frame(height: 420)
        .cornerRadius(16)
        .padding(.horizontal, 16)
    }
}

struct HubRow: View {
    @EnvironmentObject var app: AppState
    let hub: PlexHub
    @State private var detailKey: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(hub.title).font(.headline).padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 10) {
                    ForEach(hub.items) { item in
                        if hub.isContinue {
                            Button {
                                Task { await app.play(item) }
                            } label: {
                                LandscapeCard(item: item)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button {
                                    detailKey = item.detailKey
                                } label: {
                                    Label("Details", systemImage: "info.circle")
                                }
                                Button {
                                    Task { await app.play(item, fromStart: true) }
                                } label: {
                                    Label("Play from beginning", systemImage: "backward.end")
                                }
                            }
                        } else {
                            NavigationLink(destination: DetailView(ratingKey: item.detailKey)) {
                                PosterCard(item: item)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            NavigationLink(
                isActive: Binding(get: { detailKey != nil }, set: { if !$0 { detailKey = nil } }),
                destination: { DetailView(ratingKey: detailKey ?? "") },
                label: { EmptyView() }
            )
            .hidden()
        }
    }
}
