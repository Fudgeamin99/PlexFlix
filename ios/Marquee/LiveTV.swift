import SwiftUI

// MARK: - Models

struct Airing: Hashable {
    let title: String
    let thumb: String?
    let begins: Date
    let ends: Date

    func progress(at now: Date) -> Double {
        let total = ends.timeIntervalSince(begins)
        guard total > 0 else { return 0 }
        return min(max(now.timeIntervalSince(begins) / total, 0), 1)
    }

    var timeRange: String {
        let f = DateFormatter()
        f.timeStyle = .short
        return "\(f.string(from: begins)) – \(f.string(from: ends))"
    }
}

struct LiveChannel: Identifiable, Hashable {
    let id: String
    /// Every identifier Plex gave this channel; tuning tries them in order.
    let tuneIDs: [String]
    let dvrKey: String
    let number: String
    let title: String
    let thumb: String?
    var now: Airing?
    var next: Airing?

    /// What is on at this moment, even if the guide was loaded a while ago.
    func airing(at date: Date) -> Airing? {
        [now, next].compactMap { $0 }.first { $0.begins <= date && $0.ends > date }
    }
}

/// Starred channels, kept per server on this device.
final class Favourites: ObservableObject {
    static let shared = Favourites()

    @Published private var all: [String: [String]]

    private init() {
        all = UserDefaults.standard.dictionary(forKey: "favouriteChannels") as? [String: [String]] ?? [:]
    }

    func ids(_ server: String?) -> Set<String> { Set(server.flatMap { all[$0] } ?? []) }

    func toggle(_ id: String, _ server: String?) {
        guard let server else { return }
        var s = ids(server)
        if s.remove(id) == nil { s.insert(id) }
        all[server] = s.sorted()
        UserDefaults.standard.set(all, forKey: "favouriteChannels")
    }

    /// The channel `step` places away. With two or more favourites on the list, only those are visited.
    static func neighbour(of current: String?, in channels: [LiveChannel], favourites: Set<String>, step: Int) -> LiveChannel? {
        guard channels.count > 1, let at = channels.firstIndex(where: { $0.id == current }) else { return nil }
        let onlyFavourites = channels.filter { favourites.contains($0.id) }.count > 1
        var i = at
        for _ in channels {
            i = (i + step + channels.count) % channels.count
            if i != at, !onlyFavourites || favourites.contains(channels[i].id) { return channels[i] }
        }
        return nil
    }
}

struct FavouriteButton: View {
    let channel: LiveChannel
    let server: String?
    @ObservedObject private var favourites = Favourites.shared

    var body: some View {
        let on = favourites.ids(server).contains(channel.id)
        Button { favourites.toggle(channel.id, server) } label: {
            Image(systemName: on ? "star.fill" : "star")
                .foregroundColor(on ? .brand : .secondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? "Remove \(channel.title) from favourites" : "Add \(channel.title) to favourites")
    }
}

enum LiveError: LocalizedError {
    case notSetUp, busy, tuneFailed
    var errorDescription: String? {
        switch self {
        case .notSetUp: return "Live TV isn't set up on this server. Add a tuner in Plex under Settings › Live TV & DVR."
        case .busy: return "All tuners are busy. Stop another live stream or recording and try again."
        case .tuneFailed: return "Plex couldn't tune that channel."
        }
    }
}

// MARK: - API

private func str(_ d: [String: Any], _ keys: String...) -> String? {
    for k in keys {
        if let s = d[k] as? String, !s.isEmpty { return s }
        if let n = d[k] as? NSNumber { return n.stringValue }
    }
    return nil
}

private func num(_ d: [String: Any], _ key: String) -> Double? {
    if let n = d[key] as? NSNumber { return n.doubleValue }
    if let s = d[key] as? String { return Double(s) }
    return nil
}

private func dicts(_ d: [String: Any], _ key: String) -> [[String: Any]] {
    d[key] as? [[String: Any]] ?? []
}

struct LiveTuneError: LocalizedError {
    let details: [String]
    var errorDescription: String? {
        "Plex couldn't tune that channel.\n\n" + details.prefix(3).joined(separator: "\n")
    }
}

struct TuneResult {
    let sessionPath: String
    let partKey: String?
}

extension PlexServer {
    /// MediaContainer of a Live TV endpoint as a plain dictionary (these shapes vary between servers).
    func container(_ path: String, _ query: [URLQueryItem] = [], rawQuery: String? = nil,
                   method: String = "GET", session: String? = nil) async throws -> [String: Any] {
        guard var c = URLComponents(string: (url(path) ?? conn.baseURL).absoluteString) else { throw PlexError.invalidURL }
        if !query.isEmpty { c.queryItems = query }
        if let rawQuery { c.percentEncodedQuery = rawQuery }
        guard let u = c.url else { throw PlexError.invalidURL }
        var r = URLRequest(url: u)
        r.httpMethod = method
        r.timeoutInterval = 30
        PlexHeaders.apply(&r, token: conn.token)
        if let session { r.setValue(session, forHTTPHeaderField: "X-Plex-Session-Identifier") }
        let (d, resp) = try await URLSession.shared.data(for: r)
        if let h = resp as? HTTPURLResponse, !(200..<300).contains(h.statusCode) {
            throw PlexError.http(h.statusCode)
        }
        let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
        return obj?["MediaContainer"] as? [String: Any] ?? [:]
    }

    func liveChannels() async throws -> [LiveChannel] {
        let dvrs = dicts(try await container("/livetv/dvrs"), "Dvr")
        guard !dvrs.isEmpty else { throw LiveError.notSetUp }
        let now = Date()
        var all: [LiveChannel] = []
        var seen = Set<String>()

        for dvr in dvrs {
            guard let dvrKey = str(dvr, "key", "id") else { continue }
            let epg = str(dvr, "epgIdentifier") ?? "tv.plex.providers.epg.cloud:\(dvrKey)"
            var q: [URLQueryItem] = []
            if let lineup = str(dvr, "lineup") { q.append(URLQueryItem(name: "lineup", value: lineup)) }

            var channels: [LiveChannel] = []
            if let lineup = try? await container("/\(epg)/lineups/dvr/channels", q) {
                for ch in dicts(lineup, "Channel") {
                    let ids = ["identifier", "gridKey", "channelIdentifier", "id", "vcn", "channelVcn"]
                        .compactMap { str(ch, $0) }
                    guard let first = ids.first else { continue }
                    var unique: [String] = []
                    for i in ids where !unique.contains(i) { unique.append(i) }
                    channels.append(LiveChannel(
                        id: first, tuneIDs: unique, dvrKey: dvrKey,
                        number: str(ch, "channelVcn", "vcn") ?? "",
                        title: str(ch, "title", "callSign") ?? first,
                        thumb: str(ch, "thumb")))
                }
            }

            let airings = (try? await guide(epg: epg, from: now, hours: 4)) ?? []
            if channels.isEmpty {
                // No lineup answer: build the channel list from the guide instead.
                for a in airings where !channels.contains(where: { $0.id == a.channel }) {
                    channels.append(LiveChannel(id: a.channel, tuneIDs: [a.channel], dvrKey: dvrKey,
                                                number: a.channelNumber ?? "", title: a.channelTitle ?? a.channel,
                                                thumb: a.channelThumb))
                }
            }
            for i in channels.indices {
                let mine = airings.filter { channels[i].tuneIDs.contains($0.channel) }.sorted { $0.airing.begins < $1.airing.begins }
                channels[i].now = mine.first { $0.airing.begins <= now && $0.airing.ends > now }?.airing
                channels[i].next = mine.first { $0.airing.begins > now }?.airing
            }
            for c in channels where seen.insert(c.id).inserted { all.append(c) }
        }
        return all.sorted { (Double($0.number) ?? .greatestFiniteMagnitude, $0.title) < (Double($1.number) ?? .greatestFiniteMagnitude, $1.title) }
    }

    private struct GuideRow {
        let channel: String
        let channelTitle: String?
        let channelNumber: String?
        let channelThumb: String?
        let airing: Airing
    }

    private func guide(epg: String, from: Date, hours: Double) async throws -> [GuideRow] {
        let start = Int(from.timeIntervalSince1970)
        let end = start + Int(hours * 3600)
        // beginsAt<=end & endsAt>=start, written out so the comparison operators survive encoding.
        let raw = "type=1%2C4&beginsAt%3C=\(end)&endsAt%3E=\(start)"
        let mc = try await container("/\(epg)/grid", rawQuery: raw)
        var rows: [GuideRow] = []
        for m in dicts(mc, "Metadata") {
            let show = str(m, "grandparentTitle")
            let title = show ?? str(m, "title") ?? "Programme"
            let thumb = str(m, "grandparentThumb", "thumb")
            let medias = dicts(m, "Media")
            for media in medias.isEmpty ? [m] : medias {
                guard let ch = str(media, "channelIdentifier") ?? str(m, "channelIdentifier"),
                      let b = num(media, "beginsAt") ?? num(m, "beginsAt"),
                      let e = num(media, "endsAt") ?? num(m, "endsAt") else { continue }
                rows.append(GuideRow(
                    channel: ch,
                    channelTitle: str(media, "channelTitle", "channelCallSign"),
                    channelNumber: str(media, "channelVcn"),
                    channelThumb: str(media, "channelThumb"),
                    airing: Airing(title: title, thumb: thumb,
                                   begins: Date(timeIntervalSince1970: b), ends: Date(timeIntervalSince1970: e))))
            }
        }
        return rows
    }

    /// Raw response body of a Live TV request.
    func rawLive(_ path: String, _ query: [URLQueryItem] = [], method: String = "GET",
                 session: String? = nil) async throws -> (status: Int, body: String) {
        guard let u = url(path, query) else { throw PlexError.invalidURL }
        var r = URLRequest(url: u)
        r.httpMethod = method
        r.timeoutInterval = 45
        PlexHeaders.apply(&r, token: conn.token)
        if let session { r.setValue(session, forHTTPHeaderField: "X-Plex-Session-Identifier") }
        let (d, resp) = try await URLSession.shared.data(for: r)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        return (status, String(data: d, encoding: .utf8) ?? "")
    }

    /// Asks the server to tune a channel. Tries each of the channel's identifiers until one works.
    /// Plex nests the session differently between versions (Metadata, or MediaSubscription ›
    /// MediaGrabOperation › Metadata, JSON or XML), so the whole reply is searched for it.
    func tune(_ ch: LiveChannel, session: String) async throws -> TuneResult {
        var notes: [String] = []
        for id in ch.tuneIDs {
            let enc = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
            let path = "/livetv/dvrs/\(ch.dvrKey)/channels/\(enc)/tune"
            let reply: (status: Int, body: String)
            do {
                reply = try await rawLive(path, [URLQueryItem(name: "X-Plex-Session-Identifier", value: session)],
                                          method: "POST", session: session)
            } catch {
                notes.append("\(id): \(error.localizedDescription)")
                continue
            }
            if reply.status == 503 { throw LiveError.busy }
            let body = reply.body.replacingOccurrences(of: "\\/", with: "/")
            if (200..<300).contains(reply.status) {
                if let r = body.range(of: "/livetv/sessions/[^\"'\\s<>?]+", options: .regularExpression) {
                    let full = String(body[r])
                    let parts = full.split(separator: "/").map(String.init)   // livetv, sessions, uuid, consumer, index.m3u8
                    let sessionPath = parts.count >= 3 ? "/" + parts.prefix(3).joined(separator: "/") : full
                    let partKey = full.hasSuffix(".m3u8") ? full : nil
                    return TuneResult(sessionPath: sessionPath, partKey: partKey)
                }
                if let r = body.range(of: "\"uuid\"\\s*:\\s*\"[0-9a-fA-F-]{20,}\"", options: .regularExpression)
                    ?? body.range(of: "uuid=\"[0-9a-fA-F-]{20,}\"", options: .regularExpression) {
                    let uuid = String(body[r]).components(separatedBy: "\"").dropLast().last ?? ""
                    if !uuid.isEmpty { return TuneResult(sessionPath: "/livetv/sessions/\(uuid)", partKey: nil) }
                }
            }
            let snippet = body.prefix(160).replacingOccurrences(of: "\n", with: " ")
            notes.append("\(id): HTTP \(reply.status) \(snippet)")
        }
        throw LiveTuneError(details: notes)
    }

    /// The server converts the broadcast (often MPEG-2) into HLS the iPhone can play, starting at the live edge.
    func liveStreamURL(sessionPath: String, session: String) -> URL? {
        let q: [(String, String)] = [
            ("path", sessionPath), ("mediaIndex", "0"), ("partIndex", "0"),
            ("protocol", "hls"), ("offset", "-1"), ("fastSeek", "1"), ("hasMDE", "1"),
            ("directPlay", "0"), ("directStream", "1"), ("directStreamAudio", "1"),
            ("videoQuality", "100"), ("maxVideoBitrate", "8000"), ("videoResolution", "1920x1080"),
            ("subtitles", "none"), ("audioBoost", "100"),
            ("session", session), ("X-Plex-Session-Identifier", session),
            ("X-Plex-Client-Identifier", PlexHeaders.clientID), ("X-Plex-Product", PlexHeaders.product),
            ("X-Plex-Platform", "iOS"), ("X-Plex-Device", "iPhone"),
        ]
        return url("/video/:/transcode/universal/start.m3u8",
                   q.map { URLQueryItem(name: $0.0, value: $0.1) }, token: true)
    }

    func liveTimeline(sessionPath: String, session: String, state: String, timeMs: Int) async {
        _ = try? await container("/:/timeline", [
            URLQueryItem(name: "key", value: sessionPath),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "time", value: String(timeMs)),
            URLQueryItem(name: "duration", value: "0"),
            URLQueryItem(name: "continuing", value: "0"),
        ], session: session)
    }

    /// Frees the tuner.
    func endLive(sessionPath: String, session: String) async {
        await liveTimeline(sessionPath: sessionPath, session: session, state: "stopped", timeMs: 0)
        _ = try? await data("/video/:/transcode/universal/stop", [URLQueryItem(name: "session", value: session)])
        _ = try? await container(sessionPath, method: "DELETE", session: session)
    }
}

// MARK: - Screen

struct LiveTVView: View {
    @EnvironmentObject var app: AppState
    @State private var channels: [LiveChannel] = []
    @State private var loading = true
    @State private var error: String?
    @AppStorage("onlyFavourites") private var onlyFavourites = false
    @ObservedObject private var favourites = Favourites.shared

    private var shown: [LiveChannel] {
        guard onlyFavourites else { return channels }
        let f = favourites.ids(app.server?.machineID)
        return channels.filter { f.contains($0.id) }
    }

    var body: some View {
        List {
            Text("From your tuner · guide for the next 4 hours")
                .font(.footnote)
                .foregroundColor(.secondary)
                .listRowSeparator(.hidden)
            if loading && channels.isEmpty {
                ProgressView().frame(maxWidth: .infinity, minHeight: 200)
            }
            if let error {
                ErrorBox(message: error) { await load() }
            }
            if !channels.isEmpty {
                Toggle("Favourites only", isOn: $onlyFavourites).tint(.brand)
                if shown.isEmpty {
                    Text("No favourites yet. Turn this off and tap the star beside a channel.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            }
            ForEach(shown) { ch in
                HStack(spacing: 4) {
                    Button {
                        app.playLive(ch, lineup: channels)
                    } label: {
                        ChannelRow(channel: ch)
                    }
                    .buttonStyle(.plain)
                    FavouriteButton(channel: ch, server: app.server?.machineID)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Live TV")
        .refreshable { await load() }
        .task(id: (app.server?.machineID ?? "") + app.refreshToken.uuidString) { await load() }
    }

    private func load() async {
        guard let api = app.api else { return }
        loading = true
        defer { loading = false }
        do {
            channels = try await api.liveChannels()
            error = nil
        } catch is CancellationError {
            return
        } catch {
            if (error as? URLError)?.code == .cancelled { return }
            self.error = error.localizedDescription
        }
    }
}

struct ChannelRow: View {
    let channel: LiveChannel

    var body: some View {
        HStack(spacing: 14) {
            PlexImage(path: channel.thumb, width: 160, height: 110)
                .frame(width: 64, height: 44)
                .clipped()
                .cornerRadius(10)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if !channel.number.isEmpty {
                        Text(channel.number).font(.system(size: 12, design: .monospaced)).foregroundColor(.secondary)
                    }
                    Text(channel.title).font(.system(size: 15, weight: .bold)).lineLimit(1)
                }
                if let now = channel.now {
                    Text(now.title).font(.system(size: 14)).foregroundColor(Color(white: 0.9)).lineLimit(1)
                    ProgressBarView(fraction: now.progress(at: Date()))
                        .frame(maxWidth: 180)
                        .padding(.vertical, 2)
                    if let next = channel.next {
                        Text("Next: \(next.title)").font(.caption).foregroundColor(.secondary).lineLimit(1)
                    }
                } else {
                    Text("No guide information").font(.caption).foregroundColor(.secondary)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "play.fill")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color(white: 0.12)))
                .accessibilityLabel("Watch")
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}
