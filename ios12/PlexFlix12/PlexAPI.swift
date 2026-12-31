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
    /// "iPhone" or "iPad"; set when the app starts.
    static var device = "iPhone"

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
            "X-Plex-Device": device,
            "X-Plex-Device-Name": "PlexFlix on \(device)",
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
        _ = parser.parse()
        return collector.found
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == element { found.append(attributeDict) }
    }
}

// MARK: - plex.tv (account, sign-in, servers)

enum PlexTV {
    private static func call<T>(_ path: String, method: String = "GET", token: String? = nil,
                                query: [URLQueryItem] = [], json: Bool = true,
                                parse: @escaping (Data) throws -> T, done: @escaping Done<T>) {
        guard var c = URLComponents(string: "https://plex.tv" + path) else { return done(.failure(PlexError.invalidURL)) }
        if !query.isEmpty { c.queryItems = query }
        guard let url = c.url else { return done(.failure(PlexError.invalidURL)) }
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.timeoutInterval = 20
        PlexHeaders.apply(&r, token: token, json: json)
        Net.fetch(r, parse: { data, status in
            if status == 401 || status == 403 { throw PlexError.unauthorized }
            guard (200..<300).contains(status) else { throw PlexError.http(status) }
            return try parse(data)
        }, done: done)
    }

    /// Asks for a short code to type in at plex.tv/link. The web sign-in page the newer app opens
    /// may not work in Safari on iOS 12; a code can be entered on any phone or computer.
    static func createPin(done: @escaping Done<PlexPin>) {
        call("/api/v2/pins", method: "POST", query: [URLQueryItem(name: "strong", value: "false")],
             parse: { try JSONDecoder().decode(PlexPin.self, from: $0) }, done: done)
    }

    static func checkPin(_ id: Int, done: @escaping Done<PlexPin>) {
        call("/api/v2/pins/\(id)", parse: { try JSONDecoder().decode(PlexPin.self, from: $0) }, done: done)
    }

    static func account(token: String, done: @escaping Done<PlexAccount>) {
        call("/api/v2/user", token: token, parse: { try JSONDecoder().decode(PlexAccount.self, from: $0) }, done: done)
    }

    static func homeUsers(token: String, done: @escaping Done<[HomeUser]>) {
        call("/api/home/users", token: token, json: false, parse: parseHomeUsers, done: done)
    }

    static func parseHomeUsers(_ d: Data) -> [HomeUser] {
        XMLAttributes.parse(d, element: "User").compactMap { a in
            guard let uuid = a["uuid"] else { return nil }
            let p = a["protected"] ?? "0"
            return HomeUser(id: a["id"] ?? uuid, uuid: uuid, title: a["title"] ?? a["username"] ?? "User",
                            thumb: a["thumb"], protected: p == "1" || p == "true")
        }
    }

    /// Switches to a Plex Home user and returns that user's token.
    static func switchUser(uuid: String, pin: String?, token: String, done: @escaping Done<String>) {
        var q: [URLQueryItem] = []
        if let pin = pin { q.append(URLQueryItem(name: "pin", value: pin)) }
        call("/api/v2/home/users/\(uuid)/switch", method: "POST", token: token, query: q, parse: { d in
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
        }, done: done)
    }

    static func servers(token: String, done: @escaping Done<[PlexResource]>) {
        call("/api/v2/resources", token: token, query: [
            URLQueryItem(name: "includeHttps", value: "1"),
            URLQueryItem(name: "includeRelay", value: "1"),
        ], parse: { try JSONDecoder().decode([PlexResource].self, from: $0).filter { $0.isServer } }, done: done)
    }

    /// Tries every advertised address at once and keeps the best one that answers (local > remote > relay).
    static func connect(_ res: PlexResource, fallbackToken: String, done: @escaping Done<ServerConnection>) {
        let token = res.accessToken ?? fallbackToken
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 5
        let session = URLSession(configuration: cfg)
        let group = DispatchGroup()
        var winners: [(rank: Int, url: URL)] = []   // only touched on the main thread

        for c in res.connections ?? [] {
            guard let url = URL(string: c.uri) else { continue }
            let rank = c.relay ? 2 : (c.local ? 0 : 1)
            var r = URLRequest(url: url.appendingPathComponent("identity"))
            PlexHeaders.apply(&r, token: token)
            group.enter()
            Net.fetch(r, session: session, parse: { _, status in status == 200 }) { result in
                if result.value == true { winners.append((rank, url)) }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            session.finishTasksAndInvalidate()
            guard let best = winners.min(by: { $0.rank < $1.rank }) else {
                return done(.failure(PlexError.unreachable(res.name)))
            }
            done(.success(ServerConnection(name: res.name, machineID: res.clientIdentifier, baseURL: best.url, token: token)))
        }
    }
}

// MARK: - Media Server

struct PlexServer {
    /// Whether this device can play HEVC (H.265) in hardware. iPhone 5s/6 and the iPads that stop at iOS 12 can't.
    static var canPlayHEVC = false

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

    func request<T>(_ path: String, _ query: [URLQueryItem] = [], method: String = "GET",
                    parse: @escaping (Data) throws -> T, done: @escaping Done<T>) {
        guard let u = url(path, query) else { return done(.failure(PlexError.invalidURL)) }
        var r = URLRequest(url: u)
        r.httpMethod = method
        r.timeoutInterval = 20
        PlexHeaders.apply(&r, token: conn.token)
        Net.fetch(r, parse: { data, status in
            if status == 401 { throw PlexError.unauthorized }
            if status == 404 { throw PlexError.notFound }
            guard (200..<300).contains(status) else { throw PlexError.http(status) }
            return try parse(data)
        }, done: done)
    }

    /// A call whose reply doesn't matter.
    func send(_ path: String, _ query: [URLQueryItem] = [], method: String = "GET", done: @escaping Done<Void> = { _ in }) {
        request(path, query, method: method, parse: { _ in () }, done: done)
    }

    private func get<C: Decodable, T>(_ type: C.Type, _ path: String, _ query: [URLQueryItem] = [],
                                      _ pick: @escaping (C) throws -> T, done: @escaping Done<T>) {
        request(path, query, parse: { try pick(JSONDecoder().decode(MC<C>.self, from: $0).MediaContainer) }, done: done)
    }

    // Browsing

    func sections(done: @escaping Done<[PlexSection]>) {
        get(SectionContainer.self, "/library/sections", [], { c in
            c.sections.filter { $0.type == "movie" || $0.type == "show" }
        }, done: done)
    }

    func homeHubs(section: String?, done: @escaping Done<[PlexHub]>) {
        let q = [URLQueryItem(name: "count", value: "15")]
        // Continue Watching / On Deck first.
        func finish(_ hubs: [PlexHub]) {
            let video = hubs.map { $0.videoOnly() }.filter { !$0.items.isEmpty }
            done(.success(video.filter { $0.isContinue } + video.filter { !$0.isContinue }))
        }
        let path = section.map { "/hubs/sections/\($0)" } ?? "/hubs"
        get(HubContainer.self, path, q, { $0.hubs }) { result in
            switch result {
            case .failure(let e):
                done(.failure(e))
            case .success(let hubs):
                guard section == nil, !hubs.contains(where: { $0.isContinue }) else { return finish(hubs) }
                self.get(MetadataContainer.self, "/hubs/continueWatching/items", q, { $0.items }) { cw in
                    let items = cw.value ?? []
                    if items.isEmpty { return finish(hubs) }
                    finish([PlexHub(hubIdentifier: "home.continue", title: "Continue Watching", type: "mixed", items: items)] + hubs)
                }
            }
        }
    }

    func sectionItems(_ section: PlexSection, _ query: LibraryQuery = LibraryQuery(), start: Int, size: Int, done: @escaping Done<(items: [PlexItem], total: Int)>) {
        var q = [URLQueryItem(name: "type", value: section.type == "show" ? "2" : "1"), URLQueryItem(name: "sort", value: query.sort)]
        if query.unwatched { q.append(URLQueryItem(name: section.type == "show" ? "unwatchedLeaves" : "unwatched", value: "1")) }
        if let g = query.genre { q.append(URLQueryItem(name: "genre", value: g)) }
        get(MetadataContainer.self, "/library/sections/\(section.key)/all", q + [
            URLQueryItem(name: "X-Plex-Container-Start", value: String(start)),
            URLQueryItem(name: "X-Plex-Container-Size", value: String(size)),
        ], { c in
            (items: c.items, total: c.totalSize ?? (c.items.count < size ? start + c.items.count : Int.max))
        }, done: done)
    }

    func genres(_ section: PlexSection, done: @escaping Done<[(key: String, title: String)]>) {
        request("/library/sections/\(section.key)/genre", [URLQueryItem(name: "type", value: section.type == "show" ? "2" : "1")], parse: { d in
            Self.dictionaries(d, "Directory").compactMap { g in
                guard let k = Self.text(g["key"]), let t = g["title"] as? String else { return nil }
                return (key: k, title: t)
            }
        }, done: done)
    }

    private static func dictionaries(_ d: Data, _ name: String) -> [[String: Any]] {
        let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
        return (obj?["MediaContainer"] as? [String: Any])?[name] as? [[String: Any]] ?? []
    }

    private static func text(_ v: Any?) -> String? { (v as? String) ?? (v as? NSNumber)?.stringValue }

    /// Searches online for subtitles, through the server.
    func findSubtitles(_ ratingKey: String, language: String, done: @escaping Done<[SubtitleHit]>) {
        request("/library/metadata/\(ratingKey)/subtitles", [
            URLQueryItem(name: "language", value: language),
            URLQueryItem(name: "hearingImpaired", value: "0"),
            URLQueryItem(name: "forced", value: "0"),
        ], parse: { d in
            Self.dictionaries(d, "Stream").compactMap { s in
                guard let key = Self.text(s["key"]) else { return nil }
                let name = Self.text(s["title"]) ?? Self.text(s["extendedDisplayTitle"]) ?? Self.text(s["displayTitle"]) ?? "Subtitles"
                return SubtitleHit(key: key, label: name)
            }
        }, done: done)
    }

    /// The server fetches the subtitle in the background; it shows up among the item's tracks a little later.
    func addSubtitle(_ ratingKey: String, _ hit: SubtitleHit, done: @escaping Done<Void>) {
        send("/library/metadata/\(ratingKey)/subtitles", [URLQueryItem(name: "key", value: hit.key)], method: "PUT", done: done)
    }

    /// A small picture of the video at this moment, if the server has made them.
    func previewURL(_ part: PlexPart, ms: Int) -> URL? {
        guard let id = part.id, let kind = part.indexes, !kind.isEmpty else { return nil }
        return url("/library/parts/\(id)/indexes/\(kind.lowercased())/\(ms)", [], token: true)
    }

    func metadata(_ ratingKey: String, markers: Bool = false, done: @escaping Done<PlexItem>) {
        let q = markers ? [URLQueryItem(name: "includeMarkers", value: "1")] : []
        get(MetadataContainer.self, "/library/metadata/\(ratingKey)", q, { c in
            guard let item = c.items.first else { throw PlexError.notFound }
            return item
        }, done: done)
    }

    func allLeaves(_ ratingKey: String, done: @escaping Done<[PlexItem]>) {
        get(MetadataContainer.self, "/library/metadata/\(ratingKey)/allLeaves", [], { $0.items }, done: done)
    }

    /// The episode to play next: one in progress, else the first unwatched, else the first.
    static func nextUp(in eps: [PlexItem]) -> PlexItem? {
        eps.first { ($0.viewOffset ?? 0) > 0 && ($0.viewCount ?? 0) == 0 }
            ?? eps.first { ($0.viewCount ?? 0) == 0 }
            ?? eps.first
    }

    func search(_ query: String, done: @escaping Done<[PlexItem]>) {
        get(HubContainer.self, "/hubs/search", [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "limit", value: "20"),
        ], { c in
            var seen = Set<String>()
            return c.hubs.flatMap { $0.videoOnly().items }.filter { seen.insert($0.detailKey).inserted }
        }, done: done)
    }

    // Playback state

    func timeline(ratingKey: String, state: String, timeMs: Int, durationMs: Int, done: @escaping Done<Void> = { _ in }) {
        send("/:/timeline", [
            URLQueryItem(name: "ratingKey", value: ratingKey),
            URLQueryItem(name: "key", value: "/library/metadata/\(ratingKey)"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "time", value: String(timeMs)),
            URLQueryItem(name: "duration", value: String(durationMs)),
        ], done: done)
    }

    func setWatched(_ ratingKey: String, _ watched: Bool, done: @escaping Done<Void> = { _ in }) {
        send(watched ? "/:/scrobble" : "/:/unscrobble", [
            URLQueryItem(name: "identifier", value: "com.plexapp.plugins.library"),
            URLQueryItem(name: "key", value: ratingKey),
        ], done: done)
    }

    func stopTranscode(session: String) {
        send("/video/:/transcode/universal/stop", [URLQueryItem(name: "session", value: session)])
    }

    /// Tells Plex which audio / subtitle track to use for a file (0 = subtitles off).
    func setStreams(partID: Int, audio: Int? = nil, subtitle: Int? = nil, done: @escaping Done<Void>) {
        var q = [URLQueryItem(name: "allParts", value: "1")]
        if let audio = audio { q.append(URLQueryItem(name: "audioStreamID", value: String(audio))) }
        if let subtitle = subtitle { q.append(URLQueryItem(name: "subtitleStreamID", value: String(subtitle))) }
        send("/library/parts/\(partID)", q, method: "PUT", done: done)
    }

    // URLs handed to the player / image views / downloads (token goes in the query string)

    func imageURL(_ path: String?, width: Int, height: Int) -> URL? {
        guard let path = path, !path.isEmpty else { return nil }
        if path.hasPrefix("http") { return URL(string: path) }
        return url("/photo/:/transcode", [
            URLQueryItem(name: "width", value: String(width)),
            URLQueryItem(name: "height", value: String(height)),
            URLQueryItem(name: "minSize", value: "1"),
            URLQueryItem(name: "upscale", value: "1"),
            URLQueryItem(name: "url", value: path),
        ], token: true)
    }

    /// Whether this device can decode the picture itself: H.264 up to 1080p, or HEVC where the chip supports it.
    static func canDecodeVideo(_ media: PlexMedia) -> Bool {
        switch (media.videoCodec ?? "").lowercased() {
        case "h264": return min(media.width ?? 0, media.height ?? 0) <= 1088
        case "hevc": return canPlayHEVC
        default: return false
        }
    }

    /// Direct-plays files the device can decode, otherwise asks the server for an HLS stream.
    /// Subtitles are burned in when transcoding, so whatever track is selected in Plex shows up.
    func streamURL(for item: PlexItem, session: String, forceTranscode: Bool = false, forceVideo: Bool = false,
                   maxKbps: Int? = nil, resolution: String? = nil) -> (url: URL, transcode: Bool)? {
        guard let media = item.Media?.first, let part = media.Part?.first, let key = part.key else { return nil }
        let container = (part.container ?? media.container ?? "").lowercased()
        let audio = (media.audioCodec ?? "").lowercased()
        let subtitleOn = part.Stream?.contains { $0.streamType == 3 && $0.selected == true } ?? false
        let decodable = Self.canDecodeVideo(media)
        let direct = ["mp4", "m4v", "mov"].contains(container)
            && decodable
            && ["aac", "ac3", "eac3", "mp3", "alac", "flac"].contains(audio)
            && !subtitleOn && !forceTranscode && maxKbps == nil
        if direct, let u = url(key, [], token: true) { return (u, false) }

        // Copying the picture is only safe if this device can decode it; otherwise the server must convert it.
        let copyVideo = decodable && !forceVideo && maxKbps == nil
        let q: [(String, String)] = [
            ("path", "/library/metadata/\(item.ratingKey)"),
            ("mediaIndex", "0"), ("partIndex", "0"),
            ("protocol", "hls"), ("fastSeek", "1"),
            ("directPlay", "0"), ("directStream", copyVideo ? "1" : "0"), ("directStreamAudio", "1"),
            ("videoQuality", "100"),
            ("maxVideoBitrate", String(maxKbps ?? 20000)),
            ("videoResolution", resolution ?? "1920x1080"),
            ("subtitleSize", "100"), ("audioBoost", "100"), ("subtitles", "burn"), ("copyts", "1"),
            ("session", session), ("X-Plex-Session-Identifier", session),
            ("X-Plex-Client-Identifier", PlexHeaders.clientID), ("X-Plex-Product", PlexHeaders.product),
            ("X-Plex-Platform", "iOS"), ("X-Plex-Device", PlexHeaders.device),
        ]
        guard let u = url("/video/:/transcode/universal/start.m3u8",
                          q.map { URLQueryItem(name: $0.0, value: $0.1) }, token: true) else { return nil }
        return (u, true)
    }

    /// What the server reports for this playback (transcoder decision, speed, bandwidth). Empty if not allowed or not found.
    func sessionInfo(session: String, done: @escaping ([String: String]) -> Void) {
        request("/status/sessions", parse: { d -> [String: String] in
            guard let obj = try JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let mc = obj["MediaContainer"] as? [String: Any] else { return [:] }
            let metas = mc["Metadata"] as? [[String: Any]] ?? []
            func dict(_ v: Any?) -> [String: Any]? { (v as? [String: Any]) ?? (v as? [[String: Any]])?.first }
            let mine = metas.first { (dict($0["Session"])?["id"] as? String) == session }
                ?? metas.first { (dict($0["Player"])?["machineIdentifier"] as? String) == PlexHeaders.clientID }
            guard let m = mine else { return [:] }
            var out: [String: String] = [:]
            func copy(_ d: [String: Any]?, prefix: String) {
                for (k, v) in d ?? [:] where !(v is [Any]) && !(v is [String: Any]) { out[prefix + k] = "\(v)" }
            }
            copy(dict(m["TranscodeSession"]), prefix: "ts.")
            copy(dict(m["Session"]), prefix: "session.")
            return out
        }, done: { done($0.value ?? [:]) })
    }

    func downloadURL(for item: PlexItem) -> URL? {
        guard let key = item.Media?.first?.Part?.first?.key else { return nil }
        return url(key, [URLQueryItem(name: "download", value: "1")], token: true)
    }
}
