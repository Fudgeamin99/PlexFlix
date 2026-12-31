import Foundation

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

struct LiveChannel: Hashable {
    let id: String
    /// Every identifier Plex gave this channel; tuning tries them in order.
    let tuneIDs: [String]
    let dvrKey: String
    let number: String
    let title: String
    let thumb: String?
    var now: Airing?
    var next: Airing?

    var name: String { (number.isEmpty ? "" : number + "  ") + title }

    /// What is on at this moment, even if the guide was loaded a while ago.
    func airing(at date: Date) -> Airing? {
        [now, next].compactMap { $0 }.first { $0.begins <= date && $0.ends > date }
    }
}

/// Starred channels, kept per server on this device.
enum Favourites {
    private static func key(_ server: String) -> String { "favouriteChannels." + server }

    static func ids(_ server: String?) -> Set<String> {
        guard let server = server else { return [] }
        return Set(UserDefaults.standard.stringArray(forKey: key(server)) ?? [])
    }

    static func toggle(_ id: String, _ server: String?) {
        guard let server = server else { return }
        var all = ids(server)
        if all.remove(id) == nil { all.insert(id) }
        UserDefaults.standard.set(all.sorted(), forKey: key(server))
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

enum LiveError: LocalizedError {
    case notSetUp, busy
    var errorDescription: String? {
        switch self {
        case .notSetUp: return "Live TV isn't set up on this server. Add a tuner in Plex under Settings › Live TV & DVR."
        case .busy: return "All tuners are busy. Stop another live stream or recording and try again."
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
    private func liveRequest(_ u: URL, method: String, timeout: TimeInterval, session: String?) -> URLRequest {
        var r = URLRequest(url: u)
        r.httpMethod = method
        r.timeoutInterval = timeout
        PlexHeaders.apply(&r, token: conn.token)
        if let session = session { r.setValue(session, forHTTPHeaderField: "X-Plex-Session-Identifier") }
        return r
    }

    /// MediaContainer of a Live TV endpoint as a plain dictionary (these shapes vary between servers).
    private func container(_ path: String, _ query: [URLQueryItem] = [], rawQuery: String? = nil,
                           method: String = "GET", session: String? = nil, done: @escaping Done<[String: Any]>) {
        guard var c = URLComponents(string: (url(path) ?? conn.baseURL).absoluteString) else {
            return done(.failure(PlexError.invalidURL))
        }
        if !query.isEmpty { c.queryItems = query }
        if let rawQuery = rawQuery { c.percentEncodedQuery = rawQuery }
        guard let u = c.url else { return done(.failure(PlexError.invalidURL)) }
        Net.fetch(liveRequest(u, method: method, timeout: 30, session: session), parse: { d, status in
            guard (200..<300).contains(status) else { throw PlexError.http(status) }
            let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
            return obj?["MediaContainer"] as? [String: Any] ?? [:]
        }, done: done)
    }

    func liveChannels(done: @escaping Done<[LiveChannel]>) {
        container("/livetv/dvrs") { result in
            switch result {
            case .failure(let e):
                done(.failure(e))
            case .success(let mc):
                let dvrs = dicts(mc, "Dvr")
                guard !dvrs.isEmpty else { return done(.failure(LiveError.notSetUp)) }
                let group = DispatchGroup()
                var found = [[LiveChannel]](repeating: [], count: dvrs.count)   // main thread only
                for (i, dvr) in dvrs.enumerated() {
                    group.enter()
                    self.channels(of: dvr) { found[i] = $0; group.leave() }
                }
                group.notify(queue: .main) {
                    var seen = Set<String>()
                    let all = found.flatMap { $0 }.filter { seen.insert($0.id).inserted }
                    done(.success(all.sorted {
                        (Double($0.number) ?? .greatestFiniteMagnitude, $0.title) < (Double($1.number) ?? .greatestFiniteMagnitude, $1.title)
                    }))
                }
            }
        }
    }

    private func channels(of dvr: [String: Any], done: @escaping ([LiveChannel]) -> Void) {
        guard let dvrKey = str(dvr, "key", "id") else { return done([]) }
        let epg = str(dvr, "epgIdentifier") ?? "tv.plex.providers.epg.cloud:\(dvrKey)"
        let q = str(dvr, "lineup").map { [URLQueryItem(name: "lineup", value: $0)] } ?? []
        let now = Date()
        container("/\(epg)/lineups/dvr/channels", q) { result in
            var channels: [LiveChannel] = []
            for ch in dicts(result.value ?? [:], "Channel") {
                let ids = ["identifier", "gridKey", "channelIdentifier", "id", "vcn", "channelVcn"].compactMap { str(ch, $0) }
                guard let first = ids.first else { continue }
                var unique: [String] = []
                for i in ids where !unique.contains(i) { unique.append(i) }
                channels.append(LiveChannel(id: first, tuneIDs: unique, dvrKey: dvrKey,
                                            number: str(ch, "channelVcn", "vcn") ?? "",
                                            title: str(ch, "title", "callSign") ?? first,
                                            thumb: str(ch, "thumb")))
            }
            self.guide(epg: epg, from: now, hours: 4) { airings in
                if channels.isEmpty {
                    // No lineup answer: build the channel list from the guide instead.
                    for a in airings where !channels.contains(where: { $0.id == a.channel }) {
                        channels.append(LiveChannel(id: a.channel, tuneIDs: [a.channel], dvrKey: dvrKey,
                                                    number: a.channelNumber ?? "", title: a.channelTitle ?? a.channel,
                                                    thumb: a.channelThumb))
                    }
                }
                for i in channels.indices {
                    let ids = channels[i].tuneIDs
                    let mine = airings.filter { ids.contains($0.channel) }.sorted { $0.airing.begins < $1.airing.begins }
                    channels[i].now = mine.first { $0.airing.begins <= now && $0.airing.ends > now }?.airing
                    channels[i].next = mine.first { $0.airing.begins > now }?.airing
                }
                done(channels)
            }
        }
    }

    private struct GuideRow {
        let channel: String
        let channelTitle: String?
        let channelNumber: String?
        let channelThumb: String?
        let airing: Airing
    }

    private func guide(epg: String, from: Date, hours: Double, done: @escaping ([GuideRow]) -> Void) {
        let start = Int(from.timeIntervalSince1970)
        let end = start + Int(hours * 3600)
        // beginsAt<=end & endsAt>=start, written out so the comparison operators survive encoding.
        let raw = "type=1%2C4&beginsAt%3C=\(end)&endsAt%3E=\(start)"
        container("/\(epg)/grid", rawQuery: raw) { result in
            var rows: [GuideRow] = []
            for m in dicts(result.value ?? [:], "Metadata") {
                let title = str(m, "grandparentTitle", "title") ?? "Programme"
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
            done(rows)
        }
    }

    /// Asks the server to tune a channel. Tries each of the channel's identifiers until one works.
    func tune(_ ch: LiveChannel, session: String, done: @escaping Done<TuneResult>) {
        tune(ch, ids: ch.tuneIDs[...], session: session, notes: [], done: done)
    }

    private func tune(_ ch: LiveChannel, ids: ArraySlice<String>, session: String, notes: [String], done: @escaping Done<TuneResult>) {
        guard let id = ids.first else { return done(.failure(LiveTuneError(details: notes))) }
        func next(_ note: String) {
            tune(ch, ids: ids.dropFirst(), session: session, notes: notes + ["\(id): \(note)"], done: done)
        }
        let enc = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        guard let u = url("/livetv/dvrs/\(ch.dvrKey)/channels/\(enc)/tune",
                          [URLQueryItem(name: "X-Plex-Session-Identifier", value: session)]) else { return next("bad address") }
        Net.fetch(liveRequest(u, method: "POST", timeout: 45, session: session),
                  parse: { (status: $1, body: String(data: $0, encoding: .utf8) ?? "") }) { result in
            switch result {
            case .failure(let e):
                next(e.localizedDescription)
            case .success(let reply):
                if reply.status == 503 { return done(.failure(LiveError.busy)) }
                if (200..<300).contains(reply.status), let t = Self.parseTune(reply.body) { return done(.success(t)) }
                next("HTTP \(reply.status) \(reply.body.prefix(160).replacingOccurrences(of: "\n", with: " "))")
            }
        }
    }

    /// Plex nests the session differently between versions (JSON or XML), so the whole reply is searched for it.
    static func parseTune(_ reply: String) -> TuneResult? {
        let body = reply.replacingOccurrences(of: "\\/", with: "/")
        if let r = body.range(of: "/livetv/sessions/[^\"'\\s<>?]+", options: .regularExpression) {
            let full = String(body[r])
            let parts = full.split(separator: "/").map(String.init)   // livetv, sessions, uuid, consumer, index.m3u8
            let sessionPath = parts.count >= 3 ? "/" + parts.prefix(3).joined(separator: "/") : full
            return TuneResult(sessionPath: sessionPath, partKey: full.hasSuffix(".m3u8") ? full : nil)
        }
        if let r = body.range(of: "\"uuid\"\\s*:\\s*\"[0-9a-fA-F-]{20,}\"", options: .regularExpression)
            ?? body.range(of: "uuid=\"[0-9a-fA-F-]{20,}\"", options: .regularExpression) {
            let uuid = String(body[r]).components(separatedBy: "\"").dropLast().last ?? ""
            if !uuid.isEmpty { return TuneResult(sessionPath: "/livetv/sessions/\(uuid)", partKey: nil) }
        }
        return nil
    }

    /// The server converts the broadcast (often MPEG-2) into HLS the device can play, starting at the live edge.
    func liveStreamURL(sessionPath: String, session: String) -> URL? {
        let q: [(String, String)] = [
            ("path", sessionPath), ("mediaIndex", "0"), ("partIndex", "0"),
            ("protocol", "hls"), ("offset", "-1"), ("fastSeek", "1"), ("hasMDE", "1"),
            ("directPlay", "0"), ("directStream", "1"), ("directStreamAudio", "1"),
            ("videoQuality", "100"), ("maxVideoBitrate", "8000"), ("videoResolution", "1920x1080"),
            ("subtitles", "none"), ("audioBoost", "100"),
            ("session", session), ("X-Plex-Session-Identifier", session),
            ("X-Plex-Client-Identifier", PlexHeaders.clientID), ("X-Plex-Product", PlexHeaders.product),
            ("X-Plex-Platform", "iOS"), ("X-Plex-Device", PlexHeaders.device),
        ]
        return url("/video/:/transcode/universal/start.m3u8",
                   q.map { URLQueryItem(name: $0.0, value: $0.1) }, token: true)
    }

    func liveTimeline(sessionPath: String, session: String, state: String, timeMs: Int, done: @escaping () -> Void = {}) {
        container("/:/timeline", [
            URLQueryItem(name: "key", value: sessionPath),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "time", value: String(timeMs)),
            URLQueryItem(name: "duration", value: "0"),
            URLQueryItem(name: "continuing", value: "0"),
        ], session: session) { _ in done() }
    }

    /// Frees the tuner.
    func endLive(sessionPath: String, session: String, done: @escaping () -> Void = {}) {
        liveTimeline(sessionPath: sessionPath, session: session, state: "stopped", timeMs: 0) {
            self.send("/video/:/transcode/universal/stop", [URLQueryItem(name: "session", value: session)]) { _ in
                self.container(sessionPath, method: "DELETE", session: session) { _ in done() }
            }
        }
    }
}
