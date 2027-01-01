import SwiftUI

private let posterColumns = [GridItem(.adaptive(minimum: 110), spacing: 10)]

struct SearchView: View {
    @EnvironmentObject var app: AppState
    @State private var query = ""
    @State private var results: [PlexItem] = []
    @State private var searching = false

    var body: some View {
        ScrollView {
            if query.trimmingCharacters(in: .whitespaces).count < 2 {
                Text("Search your Plex libraries").foregroundColor(.secondary).padding(.top, 80)
            } else if results.isEmpty && !searching {
                Text("No results for “\(query)”").foregroundColor(.secondary).padding(.top, 80)
            }
            LazyVGrid(columns: posterColumns, spacing: 16) {
                ForEach(results) { item in
                    NavigationLink(destination: DetailView(ratingKey: item.detailKey)) {
                        PosterCard(item: item)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .navigationTitle("Search")
        .searchable(text: $query, prompt: Text("Movies, shows, episodes"))
        .task(id: query) {
            let q = query.trimmingCharacters(in: .whitespaces)
            guard q.count >= 2, let api = app.api else {
                results = []
                return
            }
            try? await Task.sleep(nanoseconds: 350_000_000)
            if Task.isCancelled { return }
            searching = true
            if let r = try? await api.search(q), !Task.isCancelled { results = r }
            searching = false
        }
    }
}

struct LibrariesView: View {
    @EnvironmentObject var app: AppState
    @State private var sections: [PlexSection] = []

    var body: some View {
        List(sections.filter { $0.type == "movie" || $0.type == "show" }) { s in
            NavigationLink(destination: LibraryGridView(section: s)) {
                Label(s.title, systemImage: s.type == "movie" ? "film" : "tv")
            }
        }
        .navigationTitle("Libraries")
        .task(id: app.server?.machineID) {
            if let s = try? await app.api?.sections() { sections = s }
        }
    }
}

struct LibraryGridView: View {
    @EnvironmentObject var app: AppState
    let section: PlexSection
    @State private var items: [PlexItem] = []
    @State private var total = Int.max
    @State private var loading = false
    @State private var query = LibraryQuery()
    @State private var genres: [Genre] = []
    @State private var loadID = 0

    /// Sort, genre and unwatched, above the posters.
    private var filterBar: some View {
        HStack(spacing: 8) {
            Menu {
                Picker("Sort by", selection: $query.sort) {
                    ForEach(LibraryQuery.sorts, id: \.key) { s in Text(s.label).tag(s.key) }
                }
            } label: {
                chip((LibraryQuery.sorts.first { $0.key == query.sort }?.label ?? "Sort") + " ▾", on: false)
            }
            if !genres.isEmpty {
                Menu {
                    Picker("Genre", selection: $query.genre) {
                        Text("All genres").tag(String?.none)
                        ForEach(genres) { g in Text(g.title).tag(String?.some(g.id)) }
                    }
                } label: {
                    chip((genres.first { $0.id == query.genre }?.title ?? "Genre") + " ▾", on: query.genre != nil)
                }
            }
            Button { query.unwatched.toggle() } label: { chip("Unwatched", on: query.unwatched) }
                .accessibilityAddTraits(query.unwatched ? .isSelected : [])
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private func chip(_ title: String, on: Bool) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .foregroundColor(on ? .black : .white)
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background(Capsule().fill(on ? Color.white : Color(white: 0.16)))
    }

    var body: some View {
        ScrollView {
            filterBar
            if items.isEmpty && !loading && total == 0 {
                Text("Nothing matches these filters.").foregroundColor(.secondary).padding(.top, 60)
            }
            LazyVGrid(columns: posterColumns, spacing: 16) {
                ForEach(items) { item in
                    NavigationLink(destination: DetailView(ratingKey: item.ratingKey)) {
                        PosterCard(item: item)
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        if item.id == items.last?.id { Task { await more() } }
                    }
                }
            }
            .padding(16)
            if loading { ProgressView().padding() }
        }
        .navigationTitle(section.title)
        .task { if items.isEmpty { await more() } }
        .task { if genres.isEmpty { genres = (try? await app.api?.genres(section)) ?? [] } }
        .onChange(of: query) { _ in
            loadID += 1
            loading = false
            items = []
            total = Int.max
            Task { await more() }
        }
    }

    private func more() async {
        guard !loading, items.count < total, let api = app.api else { return }
        loading = true
        let id = loadID
        defer { if id == loadID { loading = false } }
        if let page = try? await api.sectionItems(section, query, start: items.count, size: 60), id == loadID {
            items += page.items
            total = page.items.isEmpty ? items.count : page.total
        }
    }
}

struct DownloadsView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var downloads: DownloadManager

    var body: some View {
        List {
            Section {
                StorageBar(downloadsBytes: downloads.usedBytes)
            }
            if downloads.records.isEmpty {
                Text("Nothing downloaded yet. Tap the download icon on a movie or episode. MP4, M4V and MOV files can be downloaded; MKV files stream only.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            ForEach(downloads.records) { r in
                DownloadRow(record: r)
                    .swipeActions {
                        Button(role: .destructive) {
                            downloads.delete(r.id)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
            }
            if let e = downloads.lastError {
                Text(e).font(.footnote).foregroundColor(.red)
            }
        }
        .listStyle(.plain)
        .navigationTitle("Downloads")
    }
}

struct DownloadRow: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var downloads: DownloadManager
    let record: DownloadManager.Record

    var body: some View {
        let item = record.item
        let state = downloads.state(for: item)
        Button {
            if state == .done { Task { await app.play(item) } }
        } label: {
            HStack(spacing: 12) {
                PlexImage(path: item.landscapePath, width: 240, height: 136)
                    .frame(width: 120, height: 68)
                    .clipped()
                    .cornerRadius(4)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.type == "episode" ? "\(item.displayTitle) · \(item.episodeLabel)" : item.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(subtitle(state)).font(.caption).foregroundColor(.secondary)
                    if let p = progressValue(state) { ProgressBarView(fraction: p) }
                }
                Spacer(minLength: 0)
                if progressValue(state) != nil {
                    Button {
                        downloads.cancel(item.ratingKey)
                    } label: {
                        Image(systemName: "xmark.circle").frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Cancel download")
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func progressValue(_ state: DownloadManager.State) -> Double? {
        if case .downloading(let p) = state { return p }
        return nil
    }

    private func subtitle(_ state: DownloadManager.State) -> String {
        let size = record.bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? ""
        switch state {
        case .downloading(let p): return "Downloading \(Int(p * 100))% · \(size)"
        default: return [formatDuration(record.item.duration), size].filter { !$0.isEmpty }.joined(separator: " · ")
        }
    }
}

struct StorageBar: View {
    let downloadsBytes: Int64

    private var capacity: (total: Int64, free: Int64) {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        let v = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        return (Int64(v?.volumeTotalCapacity ?? 0), v?.volumeAvailableCapacityForImportantUsage ?? 0)
    }

    var body: some View {
        let c = capacity
        let total = Double(max(c.total, 1))
        let used = Double(c.total - c.free)
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { g in
                HStack(spacing: 0) {
                    Rectangle().fill(Color.brand).frame(width: g.size.width * CGFloat(Double(downloadsBytes) / total))
                    Rectangle().fill(Color.gray).frame(width: g.size.width * CGFloat(max(used - Double(downloadsBytes), 0) / total))
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 6)
            .background(Color.white.opacity(0.15))
            .clipShape(Capsule())
            HStack {
                Text("Downloads: \(ByteCountFormatter.string(fromByteCount: downloadsBytes, countStyle: .file))")
                Spacer()
                Text("\(ByteCountFormatter.string(fromByteCount: c.free, countStyle: .file)) free")
            }
            .font(.caption)
            .foregroundColor(.secondary)
        }
        .padding(.vertical, 4)
    }
}

struct MoreView: View {
    @AppStorage("levelBars") private var levelBars = true
    @EnvironmentObject var app: AppState
    @State private var connecting: String?
    @State private var sections: [PlexSection] = []

    var body: some View {
        List {
            Section("Libraries") {
                ForEach(sections.filter { $0.type == "movie" || $0.type == "show" }) { s in
                    NavigationLink(destination: LibraryGridView(section: s)) {
                        Label(s.title, systemImage: s.type == "movie" ? "film" : "tv")
                    }
                }
            }
            Section("Profile") {
                HStack(spacing: 12) {
                    Text(app.profileInitials)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.brand))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.profileName.isEmpty ? "Plex account" : app.profileName).font(.body.weight(.semibold))
                        Text("Current profile").font(.caption).foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 2)
                Button {
                    app.switchProfile()
                } label: {
                    HStack {
                        Label("Switch profile", systemImage: "person.2")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundColor(Color(white: 0.45))
                    }
                }
                .foregroundColor(.primary)
            }
            Section("Server") {
                ForEach(app.servers) { s in
                    Button {
                        Task {
                            connecting = s.clientIdentifier
                            await app.use(s)
                            connecting = nil
                        }
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "server.rack")
                            VStack(alignment: .leading, spacing: 3) {
                                Text(s.name)
                                if s.owned == false {
                                    Text("Shared with you").font(.caption).foregroundColor(.secondary)
                                }
                                if s.clientIdentifier == app.server?.machineID, let host = app.server?.baseURL.host {
                                    Text("Connected via \(host)")
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundColor(.secondary)
                                }
                            }
                            Spacer()
                            if connecting == s.clientIdentifier {
                                ProgressView()
                            } else if s.clientIdentifier == app.server?.machineID {
                                Image(systemName: "checkmark").foregroundColor(.green)
                            }
                        }
                    }
                    .foregroundColor(.primary)
                }
                if app.servers.isEmpty, let host = app.server?.baseURL.host {
                    Text("Connected via \(host)")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(.secondary)
                }
                Button {
                    Task { await app.reconnect() }
                } label: {
                    Label("Reconnect", systemImage: "arrow.clockwise")
                }
                .foregroundColor(.primary)
            }
            Section {
                Toggle("Brightness and volume bars", isOn: $levelBars).tint(.brand)
            } header: {
                Text("Player")
            } footer: {
                Text("Turn off if you keep touching them by accident.")
            }
            UpdateSection()
            Section {
                Button(role: .destructive) {
                    app.signOut()
                } label: {
                    Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")
                }
            } footer: {
                Text("PlexFlix · unofficial Plex client")
            }
        }
        .navigationTitle("More")
        .task(id: app.server?.machineID) {
            if let s = try? await app.api?.sections() { sections = s }
            try? await app.loadServers()
        }
    }
}
