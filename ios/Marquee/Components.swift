import SwiftUI

extension Color {
    static let brand = Color(red: 0.90, green: 0.04, blue: 0.08)
    static let card = Color(white: 0.15)
}

/// A Plex artwork image, resized by the server.
struct PlexImage: View {
    @EnvironmentObject var app: AppState
    let path: String?
    var width = 300
    var height = 450

    var body: some View {
        AsyncImage(url: app.api?.imageURL(path, width: width, height: height)) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                Rectangle().fill(Color.card)
            }
        }
    }
}

struct ProgressBarView: View {
    let fraction: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.white.opacity(0.25))
                Rectangle().fill(Color.brand).frame(width: g.size.width * CGFloat(min(max(fraction, 0), 1)))
            }
        }
        .frame(height: 3)
    }
}

struct PosterCard: View {
    let item: PlexItem
    var width: CGFloat = 110

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PlexImage(path: item.posterPath, width: 240, height: 360)
                .frame(width: width, height: width * 1.5)
                .clipped()
                .overlay(alignment: .bottom) {
                    if let f = item.progressFraction { ProgressBarView(fraction: f) }
                }
                .cornerRadius(6)
            Text(item.displayTitle)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .frame(width: width, alignment: .leading)
        }
    }
}

struct LandscapeCard: View {
    let item: PlexItem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PlexImage(path: item.landscapePath, width: 400, height: 224)
                .frame(width: 200, height: 112)
                .clipped()
                .overlay(Image(systemName: "play.circle").font(.title).foregroundColor(.white.opacity(0.9)))
                .overlay(alignment: .bottom) {
                    if let f = item.progressFraction { ProgressBarView(fraction: f) }
                }
                .cornerRadius(6)
            Text(item.displayTitle).font(.subheadline.weight(.semibold)).lineLimit(1)
            Text(item.cardSubtitle).font(.caption).foregroundColor(.secondary).lineLimit(1)
        }
        .frame(width: 200, alignment: .leading)
    }
}

struct ErrorBox: View {
    let message: String
    let retry: () async -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark").font(.title)
            Text(message).font(.subheadline).multilineTextAlignment(.center)
            Button("Try again") { Task { await retry() } }
                .buttonStyle(.bordered)
        }
        .foregroundColor(.secondary)
        .frame(maxWidth: .infinity)
        .padding(24)
    }
}

struct ServerMenu: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        Menu {
            Section("Servers") {
                ForEach(app.servers) { s in
                    Button {
                        Task { await app.use(s) }
                    } label: {
                        if s.clientIdentifier == app.server?.machineID {
                            Label(s.name, systemImage: "checkmark")
                        } else {
                            Text(s.name)
                        }
                    }
                }
            }
            Button {
                app.switchProfile()
            } label: {
                Label("Switch profile", systemImage: "person.2")
            }
        } label: {
            Image(systemName: "server.rack")
                .frame(width: 44, height: 44)
        }
        .task { if app.servers.isEmpty { try? await app.loadServers() } }
    }
}

struct DownloadButton: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var downloads: DownloadManager
    let item: PlexItem
    let wide: Bool

    var body: some View {
        let state = downloads.state(for: item)
        Button {
            tap(state)
        } label: {
            if wide {
                HStack(spacing: 8) {
                    icon(state)
                    Text(label(state)).fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Color.card)
                .cornerRadius(6)
            } else {
                icon(state).frame(width: 44, height: 44)
            }
        }
        .foregroundColor(state == .unsupported ? .secondary : .white)
        .disabled(state == .unsupported)
        .accessibilityLabel(label(state))
    }

    @ViewBuilder
    private func icon(_ state: DownloadManager.State) -> some View {
        switch state {
        case .downloading(let p):
            ZStack {
                Circle().stroke(Color.gray, lineWidth: 2)
                Circle().trim(from: 0, to: CGFloat(p)).stroke(Color.brand, lineWidth: 2).rotationEffect(.degrees(-90))
                Image(systemName: "stop.fill").font(.system(size: 7))
            }
            .frame(width: 20, height: 20)
        case .done:
            Image(systemName: "checkmark.circle.fill").foregroundColor(.brand)
        default:
            Image(systemName: "arrow.down.to.line")
        }
    }

    private func label(_ state: DownloadManager.State) -> String {
        switch state {
        case .none: return "Download"
        case .downloading(let p): return "Downloading \(Int(p * 100))%"
        case .done: return "Downloaded"
        case .unsupported: return "Download unavailable for this file type"
        }
    }

    private func tap(_ state: DownloadManager.State) {
        switch state {
        case .none:
            if let api = app.api { downloads.start(item, api: api) }
        case .downloading:
            downloads.cancel(item.ratingKey)
        case .done:
            Task { await app.play(item) }
        case .unsupported:
            break
        }
    }
}
