import Foundation

enum PlexError: LocalizedError {
    case http(Int)
    case unauthorized
    case invalidURL
    case noServer
    case unreachable(String)
    case notFound

    var errorDescription: String? {
        switch self {
        case .http(let code): return "Plex returned an error (HTTP \(code))."
        case .unauthorized: return "Plex rejected the sign-in or PIN."
        case .invalidURL: return "Bad server address."
        case .noServer: return "No Plex Media Server found on this account."
        case .unreachable(let name): return "Couldn't reach \(name). Check it's running and remote access is on."
        case .notFound: return "That item no longer exists on the server."
        }
    }
}

enum PlexHeaders {
    static let product = "PlexFlix"

    static let clientID: String = {
        let key = "plexClientID"
        if let s = UserDefaults.standard.string(forKey: key) { return s }
        let s = UUID().uuidString
        UserDefaults.standard.set(s, forKey: key)
        return s
    }()

    static func apply(_ r: inout URLRequest, token: String?, json: Bool = true) {
        let headers = [
            "X-Plex-Product": product,
            "X-Plex-Version": "1.0",
            "X-Plex-Client-Identifier": clientID,
            "X-Plex-Platform": "iOS",
            "X-Plex-Device": "iPhone",
            "X-Plex-Device-Name": "PlexFlix on iPhone",
            "Accept": json ? "application/json" : "application/xml",
        ]
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        if let token { r.setValue(token, forHTTPHeaderField: "X-Plex-Token") }
    }
}

/// Collects the attributes of every element with a given name (plex.tv still answers some calls in XML).
final class XMLAttributes: NSObject, XMLParserDelegate {
    private let element: String
    private var found: [[String: String]] = []

    private init(element: String) { self.element = element }

    static func parse(_ data: Data, element: String) -> [[String: String]] {
        let collector = XMLAttributes(element: element)
        let parser = XMLParser(data: data)
        parser.delegate = collector
        parser.parse()
        return collector.found
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == element { found.append(attributeDict) }
    }
}

// MARK: - plex.tv (account, sign-in, servers)

enum PlexTV {
    private static func call(_ path: String, method: String = "GET", token: String? = nil,
                             query: [URLQueryItem] = [], json: Bool = true) async throws -> Data {
        guard var c = URLComponents(string: "https://plex.tv" + path) else { throw PlexError.invalidURL }
        if !query.isEmpty { c.queryItems = query }
        guard let url = c.url else { throw PlexError.invalidURL }
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.timeoutInterval = 20
        PlexHeaders.apply(&r, token: token, json: json)
        let (data, resp) = try await URLSession.shared.data(for: r)
        if let h = resp as? HTTPURLResponse, !(200..<300).contains(h.statusCode) {
            if h.statusCode == 401 || h.statusCode == 403 { throw PlexError.unauthorized }
            throw PlexError.http(h.statusCode)
        }
        return data
    }

    static func createPin() async throws -> PlexPin {
        let d = try await call("/api/v2/pins", method: "POST", query: [URLQueryItem(name: "strong", value: "true")])
        return try JSONDecoder().decode(PlexPin.self, from: d)
    }

    static func checkPin(_ id: Int) async throws -> PlexPin {
        let d = try await call("/api/v2/pins/\(id)")
        return try JSONDecoder().decode(PlexPin.self, from: d)
    }

    static func authURL(code: String) -> URL? {
        URL(string: "https://app.plex.tv/auth#?clientID=\(PlexHeaders.clientID)&code=\(code)&context%5Bdevice%5D%5Bproduct%5D=\(PlexHeaders.product)")
    }

    static func account(token: String) async throws -> PlexAccount {
        let d = try await call("/api/v2/user", token: token)
        return try JSONDecoder().decode(PlexAccount.self, from: d)
    }

    static func homeUsers(token: String) async throws -> [HomeUser] {
        let d = try await call("/api/home/users", token: token, json: false)
        return XMLAttributes.parse(d, element: "User").compactMap { a in
            guard let uuid = a["uuid"] else { return nil }
            let p = a["protected"] ?? "0"
            return HomeUser(id: a["id"] ?? uuid, uuid: uuid, title: a["title"] ?? a["username"] ?? "User",
                            thumb: a["thumb"], protected: p == "1" || p == "true")
        }
    }

    /// Switches to a Plex Home user and returns that user's token.
    static func switchUser(uuid: String, pin: String?, token: String) async throws -> String {
        var q: [URLQueryItem] = []
        if let pin { q.append(URLQueryItem(name: "pin", value: pin)) }
        let d = try await call("/api/v2/home/users/\(uuid)/switch", method: "POST", token: token, query: q)
        if let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
           let t = (obj["authToken"] ?? obj["authenticationToken"]) as? String {
            return t
        }
        for name in ["user", "User"] {
            if let a = XMLAttributes.parse(d, element: name).first,
               let t = a["authToken"] ?? a["authenticationToken"] {
                return t
            }
        }
        throw PlexError.unauthorized
    }

    static func servers(token: String) async throws -> [PlexResource] {
        let d = try await call("/api/v2/resources", token: token, query: [
            URLQueryItem(name: "includeHttps", value: "1"),
            URLQueryItem(name: "includeRelay", value: "1"),
        ])
        return try JSONDecoder().decode([PlexResource].self, from: d).filter { $0.isServer }
    }

    /// Tries every advertised address at once and keeps the best one that answers (local > remote > relay).
    static func connect(_ res: PlexResource, fallbackToken: String) async throws -> ServerConnection {
        let token = res.accessToken ?? fallbackToken
        let conns = res.connections ?? []
        func rank(_ c: PlexConnection) -> Int { c.relay ? 2 : (c.local ? 0 : 1) }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 5
        let session = URLSession(configuration: cfg)

        let winners: [(Int, URL)] = await withTaskGroup(of: (Int, URL)?.self) { group in
            for c in conns {
                guard let url = URL(string: c.uri) else { continue }
                let r0 = rank(c)
                group.addTask {
                    var r = URLRequest(url: url.appendingPathComponent("identity"))
                    PlexHeaders.apply(&r, token: token)
                    guard let result = try? await session.data(for: r),
                          let h = result.1 as? HTTPURLResponse, h.statusCode == 200 else { return nil }
                    return (r0, url)
                }
            }
            var ok: [(Int, URL)] = []
            for await result in group { if let result { ok.append(result) } }
            return ok
        }
        guard let best = winners.min(by: { $0.0 < $1.0 }) else { throw PlexError.unreachable(res.name) }
        return ServerConnection(name: res.name, machineID: res.clientIdentifier, baseURL: best.1, token: token)
    }
}

// MARK: - Plex Media Server

struct PlexServer {
    let conn: ServerConnection

    func url(_ path: String, _ query: [URLQueryItem] = [], token: Bool = false) -> URL? {
        var base = conn.baseURL.absoluteString
        if base.hasSuffix("/") { base.removeLast() }
        guard var c = URLComponents(string: base + path) else { return nil }
        var q = query
        if token { q.append(URLQueryItem(name: "X-Plex-Token", value: conn.token)) }
        if !q.isEmpty { c.queryItems = (c.queryItems ?? []) + q }
        return c.url
    }

    @discardableResult
    func data(_ path: String, _ query: [URLQueryItem] = [], method: String = "GET") async throws -> Data {
        guard let u = url(path, query) else { throw PlexError.invalidURL }
        var r = URLRequest(url: u)
        r.httpMethod = method
        r.timeoutInterval = 20
        PlexHeaders.apply(&r, token: conn.token)
        let (d, resp) = try await URLSession.shared.data(for: r)
        if let h = resp as? HTTPURLResponse, !(200..<300).contains(h.statusCode) {
            if h.statusCode == 401 { throw PlexError.unauthorized }
            if h.statusCode == 404 { throw PlexError.notFound }
            throw PlexError.http(h.statusCode)
        }
        return d
    }

    func get<T: Decodable>(_ type: T.Type, _ path: String, _ query: [URLQueryItem] = []) async throws -> T {
        let d = try await data(path, query)
        return try JSONDecoder().decode(MC<T>.self, from: d).MediaContainer
    }

    // Browsing

    func sections() async throws -> [PlexSection] {
        try await get(SectionContainer.self, "/library/sections").sections
    }

    func homeHubs(section: String?) async throws -> [PlexHub] {
        let q = [URLQueryItem(name: "count", value: "15")]
        var hubs: [PlexHub]
        if let section {
            hubs = try await get(HubContainer.self, "/hubs/sections/\(section)", q).hubs
        } else {
            hubs = try await get(HubContainer.self, "/hubs", q).hubs
            if !hubs.contains(where: { $0.isContinue }),
               let cw = try? await get(MetadataContainer.self, "/hubs/continueWatching/items", q).items,
               !cw.isEmpty {
                hubs.insert(PlexHub(hubIdentifier: "home.continue", title: "Continue Watching", type: "mixed", items: cw), at: 0)
            }
        }
        // Continue Watching / On Deck first, like Netflix.
        let video = hubs.map { $0.videoOnly() }.filter { !$0.items.isEmpty }
        return video.filter { $0.isContinue } + video.filter { !$0.isContinue }
    }

    func sectionItems(_ section: PlexSection, _ query: LibraryQuery = LibraryQuery(), start: Int, size: Int) async throws -> (items: [PlexItem], total: Int) {
        var q = [URLQueryItem(name: "sort", value: query.sort)]
        if query.unwatched || query.genre != nil {
            q.append(URLQueryItem(name: "type", value: section.type == "show" ? "2" : "1"))
        }
        if query.unwatched { q.append(URLQueryItem(name: section.type == "show" ? "unwatchedLeaves" : "unwatched", value: "1")) }
        if let g = query.genre { q.append(URLQueryItem(name: "genre", value: g)) }
        let c = try await get(MetadataContainer.self, "/library/sections/\(section.key)/all", q + [
            URLQueryItem(name: "X-Plex-Container-Start", value: String(start)),
            URLQueryItem(name: "X-Plex-Container-Size", value: String(size)),
        ])
        let total = c.totalSize ?? (c.items.count < size ? start + c.items.count : Int.max)
        return (c.items, total)
    }

    private func dictionaries(_ d: Data, _ name: String) -> [[String: Any]] {
        let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
        return (obj?["MediaContainer"] as? [String: Any])?[name] as? [[String: Any]] ?? []
    }

    private func text(_ v: Any?) -> String? { (v as? String) ?? (v as? NSNumber)?.stringValue }

    func genres(_ section: PlexSection) async throws -> [Genre] {
        let d = try await data("/library/sections/\(section.key)/genre", [URLQueryItem(name: "type", value: section.type == "show" ? "2" : "1")])
        return dictionaries(d, "Directory").compactMap { g in
            guard let k = text(g["key"]), let t = g["title"] as? String else { return nil }
            return Genre(id: k, title: t)
        }
    }

    /// Searches online for subtitles, through the server.
    func findSubtitles(_ ratingKey: String, language: String) async throws -> [SubtitleHit] {
        let d = try await data("/library/metadata/\(ratingKey)/subtitles", [
            URLQueryItem(name: "language", value: language),
            URLQueryItem(name: "hearingImpaired", value: "0"),
            URLQueryItem(name: "forced", value: "0"),
        ])
        return dictionaries(d, "Stream").compactMap { s in
            guard let key = text(s["key"]) else { return nil }
            return SubtitleHit(key: key, label: text(s["title"]) ?? text(s["extendedDisplayTitle"]) ?? text(s["displayTitle"]) ?? "Subtitles")
        }
    }

    /// The server fetches the subtitle in the background; it shows up among the item's tracks a little later.
    func addSubtitle(_ ratingKey: String, _ hit: SubtitleHit) async throws {
        _ = try await data("/library/metadata/\(ratingKey)/subtitles", [URLQueryItem(name: "key", value: hit.key)], method: "PUT")
    }

    /// A small picture of the video at this moment, if the server has made them.
    func previewURL(_ part: PlexPart, ms: Int) -> URL? {
        guard let id = part.id, let kind = part.indexes, !kind.isEmpty else { return nil }
        return url("/library/parts/\(id)/indexes/\(kind.lowercased())/\(ms)", [], token: true)
    }

    func metadata(_ ratingKey: String, markers: Bool = false) async throws -> PlexItem {
        let q = markers ? [URLQueryItem(name: "includeMarkers", value: "1")] : []
        guard let item = try await get(MetadataContainer.self, "/library/metadata/\(ratingKey)", q).items.first else {
            throw PlexError.notFound
        }
        return item
    }

    func allLeaves(_ ratingKey: String) async throws -> [PlexItem] {
        try await get(MetadataContainer.self, "/library/metadata/\(ratingKey)/allLeaves").items
    }

    func nextEpisode(show ratingKey: String) async throws -> PlexItem? {
        let eps = try await allLeaves(ratingKey)
        return eps.first { ($0.viewOffset ?? 0) > 0 && ($0.viewCount ?? 0) == 0 }
            ?? eps.first { ($0.viewCount ?? 0) == 0 }
            ?? eps.first
    }

    func search(_ query: String) async throws -> [PlexItem] {
        let hubs = try await get(HubContainer.self, "/hubs/search", [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "limit", value: "20"),
        ]).hubs
        var seen = Set<String>()
        return hubs.flatMap { $0.videoOnly().items }.filter { seen.insert($0.detailKey).inserted }
    }

    // Playback state

    func timeline(ratingKey: String, state: String, timeMs: Int, durationMs: Int) async throws {
        try await data("/:/timeline", [
            URLQueryItem(name: "ratingKey", value: ratingKey),
            URLQueryItem(name: "key", value: "/library/metadata/\(ratingKey)"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "time", value: String(timeMs)),
            URLQueryItem(name: "duration", value: String(durationMs)),
        ])
    }

    func setWatched(_ ratingKey: String, _ watched: Bool) async throws {
        try await data(watched ? "/:/scrobble" : "/:/unscrobble", [
            URLQueryItem(name: "identifier", value: "com.plexapp.plugins.library"),
            URLQueryItem(name: "key", value: ratingKey),
        ])
    }

    func stopTranscode(session: String) async throws {
        try await data("/video/:/transcode/universal/stop", [URLQueryItem(name: "session", value: session)])
    }

    // URLs handed to AVPlayer / AsyncImage / downloads (token goes in the query string)

    func imageURL(_ path: String?, width: Int, height: Int) -> URL? {
        guard let path, !path.isEmpty else { return nil }
        if path.hasPrefix("http") { return URL(string: path) }
        return url("/photo/:/transcode", [
            URLQueryItem(name: "width", value: String(width)),
            URLQueryItem(name: "height", value: String(height)),
            URLQueryItem(name: "minSize", value: "1"),
            URLQueryItem(name: "upscale", value: "1"),
            URLQueryItem(name: "url", value: path),
        ], token: true)
    }

    /// Direct-plays files the iPhone can decode natively, otherwise asks the server for an HLS stream.
    /// Subtitles are burned in when transcoding, so whatever track is selected in Plex shows up.
    func streamURL(for item: PlexItem, session: String, forceTranscode: Bool = false,
                   maxKbps: Int? = nil, resolution: String? = nil) -> (url: URL, transcode: Bool)? {
        guard let media = item.Media?.first, let part = media.Part?.first, let key = part.key else { return nil }
        let container = (part.container ?? media.container ?? "").lowercased()
        let video = (media.videoCodec ?? "").lowercased()
        let audio = (media.audioCodec ?? "").lowercased()
        let subtitleOn = part.Stream?.contains { $0.streamType == 3 && $0.selected == true } ?? false
        let direct = ["mp4", "m4v", "mov"].contains(container)
            && ["h264", "hevc"].contains(video)
            && ["aac", "ac3", "eac3", "mp3", "alac", "flac"].contains(audio)
            && !subtitleOn && !forceTranscode && maxKbps == nil
        if direct, let u = url(key, [], token: true) { return (u, false) }

        let q: [(String, String)] = [
            ("path", "/library/metadata/\(item.ratingKey)"),
            ("mediaIndex", "0"), ("partIndex", "0"),
            ("protocol", "hls"), ("fastSeek", "1"),
            ("directPlay", "0"), ("directStream", maxKbps == nil ? "1" : "0"), ("directStreamAudio", "1"),
            ("videoQuality", "100"),
            ("maxVideoBitrate", String(maxKbps ?? 20000)),
            ("videoResolution", resolution ?? "1920x1080"),
            ("subtitleSize", "100"), ("audioBoost", "100"), ("subtitles", "burn"), ("copyts", "1"),
            ("session", session), ("X-Plex-Session-Identifier", session),
            ("X-Plex-Client-Identifier", PlexHeaders.clientID), ("X-Plex-Product", PlexHeaders.product),
            ("X-Plex-Platform", "iOS"), ("X-Plex-Device", "iPhone"),
        ]
        guard let u = url("/video/:/transcode/universal/start.m3u8",
                          q.map { URLQueryItem(name: $0.0, value: $0.1) }, token: true) else { return nil }
        return (u, true)
    }

    /// Tells Plex which audio / subtitle track to use for a file (0 = subtitles off).
    func setStreams(partID: Int, audio: Int? = nil, subtitle: Int? = nil) async throws {
        var q = [URLQueryItem(name: "allParts", value: "1")]
        if let audio { q.append(URLQueryItem(name: "audioStreamID", value: String(audio))) }
        if let subtitle { q.append(URLQueryItem(name: "subtitleStreamID", value: String(subtitle))) }
        try await data("/library/parts/\(partID)", q, method: "PUT")
    }

    /// What the server reports for this playback (transcoder decision, speed, bandwidth). Empty if not allowed or not found.
    func sessionInfo(session: String) async -> [String: String] {
        guard let d = try? await data("/status/sessions"),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let mc = obj["MediaContainer"] as? [String: Any] else { return [:] }
        let metas = mc["Metadata"] as? [[String: Any]] ?? []
        func dict(_ v: Any?) -> [String: Any]? { (v as? [String: Any]) ?? (v as? [[String: Any]])?.first }
        let mine = metas.first { m in
            (dict(m["Session"])?["id"] as? String) == session
        } ?? metas.first { m in
            (dict(m["Player"])?["machineIdentifier"] as? String) == PlexHeaders.clientID
        }
        guard let m = mine else { return [:] }
        var out: [String: String] = [:]
        func copy(_ d: [String: Any]?, prefix: String) {
            for (k, v) in d ?? [:] where !(v is [Any]) && !(v is [String: Any]) { out[prefix + k] = "\(v)" }
        }
        copy(dict(m["TranscodeSession"]), prefix: "ts.")
        copy(dict(m["Session"]), prefix: "session.")
        copy(dict(m["Player"]), prefix: "player.")
        return out
    }

    func downloadURL(for item: PlexItem) -> URL? {
        guard let key = item.Media?.first?.Part?.first?.key else { return nil }
        return url(key, [URLQueryItem(name: "download", value: "1")], token: true)
    }
}
