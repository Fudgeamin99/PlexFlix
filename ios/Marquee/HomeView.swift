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
