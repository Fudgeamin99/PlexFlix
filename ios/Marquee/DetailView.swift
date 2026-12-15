import SwiftUI

struct DetailView: View {
    @EnvironmentObject var app: AppState
    let ratingKey: String

    @State private var item: PlexItem?
    @State private var episodes: [PlexItem] = []
    @State private var season: Int?
    @State private var error: String?

    private var isShow: Bool { item?.type == "show" }

    private var seasons: [Int] {
        Array(Set(episodes.compactMap { $0.parentIndex })).sorted()
    }

    private var nextUp: PlexItem? {
        guard let item else { return nil }
        guard isShow else { return item }
        return episodes.first { ($0.viewOffset ?? 0) > 0 && ($0.viewCount ?? 0) == 0 }
            ?? episodes.first { ($0.viewCount ?? 0) == 0 }
            ?? episodes.first
    }

    var body: some View {
        ScrollView {
            if let item {
                content(item)
            } else if let error {
                ErrorBox(message: error) { await load() }.padding(.top, 80)
            } else {
                ProgressView().padding(.top, 200)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { if item == nil { await load() } }
        .onChange(of: app.refreshToken) { _ in Task { await load() } }
    }

    private func load() async {
        guard let api = app.api, !ratingKey.isEmpty else { return }
        do {
            let loaded = try await api.metadata(ratingKey)
            if loaded.type == "show" {
                episodes = try await api.allLeaves(ratingKey)
            }
            item = loaded
            if season == nil || !seasons.contains(season ?? -1) {
                season = nextUp?.parentIndex ?? seasons.first
            }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    @ViewBuilder
    private func content(_ item: PlexItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Color.clear
                .frame(height: 232)
                .overlay(PlexImage(path: item.art ?? item.thumb, width: 828, height: 466))
                .clipped()
                .overlay(LinearGradient(gradient: Gradient(colors: [.clear, Color.black.opacity(0.7)]),
                                        startPoint: .center, endPoint: .bottom))

            VStack(alignment: .leading, spacing: 12) {
                Text(item.title).font(.title.weight(.heavy))
                Text(item.metaLine).font(.caption).foregroundColor(.secondary)

                if let target = nextUp {
                    playButton(target)
                    if let f = target.progressFraction { ProgressBarView(fraction: f) }
                    DownloadButton(item: target, wide: true)
                }
                if let s = item.summary, !s.isEmpty {
                    Text(s).font(.subheadline).foregroundColor(Color(white: 0.85))
                }
                if let cast = item.castLine {
                    Text(cast).font(.caption).foregroundColor(.secondary)
                }
                actions(item)
            }
            .padding(.horizontal, 16)

            if isShow { episodesSection }
        }
        .padding(.bottom, 32)
    }

    private func playButton(_ target: PlexItem) -> some View {
        Button {
            Task { await app.play(target) }
        } label: {
            Label(playLabel(target), systemImage: "play.fill")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Color.white)
                .foregroundColor(.black)
                .cornerRadius(6)
        }
    }

    private func playLabel(_ t: PlexItem) -> String {
        let base = (t.viewOffset ?? 0) > 0 ? "Resume" : "Play"
        return t.type == "episode" ? "\(base) \(t.episodeLabel)" : base
    }

    private func actions(_ item: PlexItem) -> some View {
        HStack {
            actionButton(item.isWatched ? "Mark unwatched" : "Mark watched",
                         icon: item.isWatched ? "eye.slash" : "checkmark") {
                try? await app.api?.setWatched(item.ratingKey, !item.isWatched)
                await load()
            }
            if let t = nextUp, (t.viewOffset ?? 0) > 0 {
                actionButton("Start over", icon: "backward.end") {
                    await app.play(t, fromStart: true)
                }
            }
            actionButton("Refresh", icon: "arrow.clockwise") {
                await load()
            }
        }
    }

    private func actionButton(_ title: String, icon: String, action: @escaping () async -> Void) -> some View {
        Button {
            Task { await action() }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.title3)
                Text(title).font(.caption2)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
        }
        .foregroundColor(Color(white: 0.85))
    }

    private var seasonTitle: String {
        guard let season else { return "Season" }
        return season == 0 ? "Specials" : "Season \(season)"
    }

    private var episodesSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Divider()
            Menu {
                ForEach(seasons, id: \.self) { s in
                    Button(s == 0 ? "Specials" : "Season \(s)") { season = s }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(seasonTitle).fontWeight(.semibold)
                    Image(systemName: "chevron.down").font(.caption)
                }
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .frame(height: 40)
                .background(Color.card)
                .cornerRadius(6)
            }
            ForEach(episodes.filter { $0.parentIndex == season }) { ep in
                EpisodeRow(ep: ep)
            }
        }
        .padding(.horizontal, 16)
    }
}

struct EpisodeRow: View {
    @EnvironmentObject var app: AppState
    let ep: PlexItem

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Button {
                    Task { await app.play(ep) }
                } label: {
                    PlexImage(path: ep.thumb, width: 260, height: 146)
                        .frame(width: 130, height: 73)
                        .clipped()
                        .overlay(Image(systemName: "play.circle").font(.title2).foregroundColor(.white))
                        .overlay(alignment: .bottom) {
                            if let f = ep.progressFraction { ProgressBarView(fraction: f) }
                        }
                        .cornerRadius(4)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Play episode \(ep.index ?? 0)")

                VStack(alignment: .leading, spacing: 2) {
                    Text("\(ep.index ?? 0). \(ep.title)").font(.subheadline.weight(.semibold)).lineLimit(2)
                    Text(formatDuration(ep.duration) + (ep.isWatched ? " · Watched" : ""))
                        .font(.caption).foregroundColor(.secondary)
                }
                Spacer(minLength: 0)
                DownloadButton(item: ep, wide: false)
            }
            if let s = ep.summary, !s.isEmpty {
                Text(s).font(.caption).foregroundColor(.secondary).lineLimit(3)
            }
        }
    }
}
