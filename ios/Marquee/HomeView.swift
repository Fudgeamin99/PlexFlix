import SwiftUI

struct HomeView: View {
    @EnvironmentObject var app: AppState
    @State private var sections: [PlexSection] = []
    @State private var selected: String?
    @State private var hubs: [PlexHub] = []
    @State private var error: String?
    @State private var loading = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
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
            }
            .padding(.bottom, 24)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Text("PLEXFLIX").font(.system(size: 20, weight: .heavy)).foregroundColor(.brand)
            }
            ToolbarItem(placement: .navigationBarTrailing) { ServerMenu() }
        }
        .task(id: reloadKey) { await load() }
        .refreshable { await load() }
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
                ForEach(sections.filter { $0.type == "movie" || $0.type == "show" }) { s in
                    chip(s.title, key: s.key)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func chip(_ title: String, key: String?) -> some View {
        let on = selected == key
        return Button {
            selected = key
        } label: {
            Text(title)
                .font(.subheadline.weight(on ? .semibold : .regular))
                .padding(.horizontal, 14)
                .frame(height: 32)
                .foregroundColor(on ? .black : .white)
                .background(Capsule().fill(on ? Color.white : Color.clear))
                .overlay(Capsule().stroke(Color.gray.opacity(on ? 0 : 0.6)))
        }
    }

    private func load() async {
        guard let api = app.api else { return }
        loading = true
        defer { loading = false }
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

struct HeroView: View {
    @EnvironmentObject var app: AppState
    let item: PlexItem

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.clear
                .overlay(PlexImage(path: item.posterPath, width: 760, height: 1140))
                .clipped()
            LinearGradient(gradient: Gradient(colors: [.clear, Color.black.opacity(0.9)]),
                           startPoint: .center, endPoint: .bottom)
            VStack(spacing: 10) {
                Text(item.displayTitle)
                    .font(.title2.weight(.heavy))
                    .multilineTextAlignment(.center)
                Text(item.metaLine).font(.caption).foregroundColor(Color(white: 0.8))
                HStack(spacing: 10) {
                    Button {
                        Task { await app.play(item) }
                    } label: {
                        Label("Play", systemImage: "play.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Color.white)
                            .foregroundColor(.black)
                            .cornerRadius(6)
                    }
                    NavigationLink(destination: DetailView(ratingKey: item.detailKey)) {
                        Label("More info", systemImage: "info.circle")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Color.white.opacity(0.2))
                            .foregroundColor(.white)
                            .cornerRadius(6)
                    }
                }
            }
            .padding(16)
        }
        .frame(height: 480)
        .cornerRadius(12)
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
