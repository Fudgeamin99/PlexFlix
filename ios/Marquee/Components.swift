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

/// Continue Watching card: a clean 16:9 thumbnail with the progress line, then title and "S2 · E4 · 23m left".
struct LandscapeCard: View {
    let item: PlexItem

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PlexImage(path: item.landscapePath, width: 336, height: 188)
                .frame(width: 168, height: 94)
                .clipped()
                .overlay(alignment: .bottom) {
                    if let f = item.progressFraction { ProgressBarView(fraction: f) }
                }
                .cornerRadius(8)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.displayTitle).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Text(item.cardSubtitle).font(.system(size: 12)).foregroundColor(.secondary).lineLimit(1)
            }
        }
        .frame(width: 168, alignment: .leading)
    }
}

/// Red bar at the top of Home when a newer build is out; tapping it opens More, where Install is waiting.
struct UpdateBanner: View {
    @EnvironmentObject var app: AppState
    let update: Updates.Release

    var body: some View {
        Button {
            app.selectedTab = 4
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "arrow.clockwise").font(.system(size: 17, weight: .semibold))
                VStack(alignment: .leading, spacing: 1) {
                    Text("PlexFlix build \(String(update.build)) is available").font(.system(size: 14, weight: .bold))
                    Text("Get it from More › Install update")
                        .font(.system(size: 13))
                        .foregroundColor(Color(red: 1, green: 0.89, blue: 0.89))
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(red: 0.70, green: 0.03, blue: 0.06))
        }
        .buttonStyle(.plain)
    }
}

/// The profile's initials in a small square, beside the server menu; tap to switch profile.
struct ProfileBadge: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        Button {
            app.switchProfile()
        } label: {
            Text(app.profileInitials)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.18)))
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel("Switch profile")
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
