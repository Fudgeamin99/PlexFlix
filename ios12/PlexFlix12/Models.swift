import Foundation

// MARK: - plex.tv models

struct PlexPin: Decodable {
    let id: Int
    let code: String
    let authToken: String?
}

struct PlexAccount: Decodable {
    let uuid: String
    let username: String?
    let title: String?
    let thumb: String?
}

struct HomeUser: Hashable {
    let id: String
    let uuid: String
    let title: String
    let thumb: String?
    let protected: Bool
    /// True when the account isn't part of a Plex Home, so we use the account token directly.
    var isAccountFallback = false
}

struct PlexResource: Decodable {
    let name: String
    let clientIdentifier: String
    let provides: String
    let accessToken: String?
    let owned: Bool?
    let connections: [PlexConnection]?
    var id: String { clientIdentifier }
    var isServer: Bool { provides.contains("server") }
}

struct PlexConnection: Decodable {
    let uri: String
    let local: Bool
    let relay: Bool

    enum CodingKeys: String, CodingKey { case uri, local, relay }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uri = try c.decode(String.self, forKey: .uri)
        local = Self.flexBool(c, .local)
        relay = Self.flexBool(c, .relay)
    }

    private static func flexBool(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Bool {
        if let b = try? c.decode(Bool.self, forKey: key) { return b }
        if let i = try? c.decode(Int.self, forKey: key) { return i != 0 }
        if let s = try? c.decode(String.self, forKey: key) { return s == "1" || s == "true" }
        return false
    }
}

struct ServerConnection: Codable, Equatable {
    let name: String
    let machineID: String
    let baseURL: URL
    let token: String
}

// MARK: - Media server models

struct MC<T: Decodable>: Decodable {
    let MediaContainer: T
}

/// Decodes an array, silently dropping elements that fail to decode.
struct Lossy<T: Decodable>: Decodable {
    var items: [T]
    private struct Skip: Decodable {}

    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        var out: [T] = []
        while !c.isAtEnd {
            if let v = try? c.decode(T.self) {
                out.append(v)
            } else if (try? c.decode(Skip.self)) == nil {
                break
            }
        }
        items = out
    }
}

struct PlexMedia: Codable {
    let id: Int?
    let container: String?
    let videoCodec: String?
    let audioCodec: String?
    let videoResolution: String?
    let bitrate: Int?
    let audioChannels: Int?
    let videoFrameRate: String?
    let width: Int?
    let height: Int?
    let Part: [PlexPart]?
}

struct PlexPart: Codable {
    let id: Int?
    let key: String?
    let container: String?
    let size: Int64?
    /// "sd" when the server has made preview pictures for this file.
    let indexes: String?
    let Stream: [PlexStream]?

    enum CodingKeys: String, CodingKey { case id, key, container, size, indexes, Stream }

    /// Tracks that can't be read are skipped, so one odd track never hides a title.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(Int.self, forKey: .id)
        key = try c.decodeIfPresent(String.self, forKey: .key)
        container = try c.decodeIfPresent(String.self, forKey: .container)
        size = try c.decodeIfPresent(Int64.self, forKey: .size)
        indexes = try? c.decodeIfPresent(String.self, forKey: .indexes)
        Stream = (try? c.decodeIfPresent(Lossy<PlexStream>.self, forKey: .Stream))?.items
    }
}

/// An audio / subtitle / video track inside a file. Decoded leniently so one odd field never hides a title.
struct PlexStream: Codable {
    let id: Int
    let streamType: Int
    let displayTitle: String?
    let extendedDisplayTitle: String?
    let selected: Bool?

    enum CodingKeys: String, CodingKey { case id, streamType, displayTitle, extendedDisplayTitle, selected }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        streamType = (try? c.decode(Int.self, forKey: .streamType)) ?? 0
        displayTitle = try? c.decodeIfPresent(String.self, forKey: .displayTitle)
        extendedDisplayTitle = try? c.decodeIfPresent(String.self, forKey: .extendedDisplayTitle)
        if let b = try? c.decodeIfPresent(Bool.self, forKey: .selected) {
            selected = b
        } else if let i = try? c.decodeIfPresent(Int.self, forKey: .selected) {
            selected = i != 0
        } else {
            selected = nil
        }
    }

    var label: String { extendedDisplayTitle ?? displayTitle ?? "Track \(id)" }
}

struct PlexMarker: Codable {
    let type: String?
    let startTimeOffset: Int?
    let endTimeOffset: Int?
}

struct PlexTag: Codable {
    let tag: String
}

struct PlexItem: Codable, Hashable {
    let ratingKey: String
    let key: String?
    let type: String?
    let title: String
    let grandparentTitle: String?
    let parentTitle: String?
    let grandparentRatingKey: String?
    let parentRatingKey: String?
    let parentIndex: Int?
    let index: Int?
    let summary: String?
    let year: Int?
    let thumb: String?
    let art: String?
    let parentThumb: String?
    let grandparentThumb: String?
    let grandparentArt: String?
    let duration: Int?
    let viewOffset: Int?
    let viewCount: Int?
    let contentRating: String?
    let leafCount: Int?
    let viewedLeafCount: Int?
    let childCount: Int?
    let Media: [PlexMedia]?
    let Marker: [PlexMarker]?
    let Role: [PlexTag]?
    let Genre: [PlexTag]?

    var id: String { ratingKey }
    static func == (a: PlexItem, b: PlexItem) -> Bool { a.ratingKey == b.ratingKey }
    func hash(into h: inout Hasher) { h.combine(ratingKey) }
}

struct MetadataContainer: Decodable {
    var items: [PlexItem]
    var totalSize: Int?
    enum CodingKeys: String, CodingKey { case Metadata, totalSize }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = (try? c.decodeIfPresent(Lossy<PlexItem>.self, forKey: .Metadata))?.items ?? []
        totalSize = try? c.decodeIfPresent(Int.self, forKey: .totalSize)
    }
}

struct PlexHub: Decodable {
    var hubIdentifier: String?
    var title: String
    var type: String?
    var items: [PlexItem]
    var id: String { (hubIdentifier ?? "") + "|" + title }

    enum CodingKeys: String, CodingKey { case hubIdentifier, title, type, Metadata }

    init(hubIdentifier: String?, title: String, type: String?, items: [PlexItem]) {
        self.hubIdentifier = hubIdentifier
        self.title = title
        self.type = type
        self.items = items
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hubIdentifier = try? c.decodeIfPresent(String.self, forKey: .hubIdentifier)
        title = (try? c.decode(String.self, forKey: .title)) ?? ""
        type = try? c.decodeIfPresent(String.self, forKey: .type)
        items = (try? c.decodeIfPresent(Lossy<PlexItem>.self, forKey: .Metadata))?.items ?? []
    }

    var isContinue: Bool {
        let h = (hubIdentifier ?? "").lowercased()
        return h.contains("continue") || h.contains("ondeck")
    }

    func videoOnly() -> PlexHub {
        var h = self
        h.items = items.filter { ["movie", "show", "season", "episode"].contains($0.type ?? "") }
        return h
    }
}

struct HubContainer: Decodable {
    var hubs: [PlexHub]
    enum CodingKeys: String, CodingKey { case Hub }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hubs = (try? c.decodeIfPresent(Lossy<PlexHub>.self, forKey: .Hub))?.items ?? []
    }
}

struct PlexSection: Decodable {
    let key: String
    let title: String
    let type: String
    var id: String { key }
}

struct SectionContainer: Decodable {
    var sections: [PlexSection]
    enum CodingKeys: String, CodingKey { case Directory }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sections = (try? c.decodeIfPresent(Lossy<PlexSection>.self, forKey: .Directory))?.items ?? []
    }
}

// MARK: - Display helpers

func formatDuration(_ ms: Int?) -> String {
    guard let ms, ms > 0 else { return "" }
    let m = ms / 60000
    return m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(max(m, 1))m"
}

extension PlexItem {
    /// The item a detail page should open: episodes and seasons open their show.
    var detailKey: String {
        switch type {
        case "episode": return grandparentRatingKey ?? ratingKey
        case "season": return parentRatingKey ?? ratingKey
        default: return ratingKey
        }
    }

    var posterPath: String? {
        switch type {
        case "episode": return grandparentThumb ?? thumb
        case "season": return parentThumb ?? thumb
        default: return thumb
        }
    }

    var landscapePath: String? {
        type == "episode" ? (thumb ?? grandparentArt) : (art ?? thumb)
    }

    var displayTitle: String {
        switch type {
        case "episode": return grandparentTitle ?? title
        case "season": return parentTitle ?? title
        default: return title
        }
    }

    var episodeLabel: String { "S\(parentIndex ?? 0):E\(index ?? 0)" }

    var progressFraction: Double? {
        guard let o = viewOffset, o > 0, let d = duration, d > 0 else { return nil }
        return min(Double(o) / Double(d), 1)
    }

    var isWatched: Bool {
        if type == "show" || type == "season" {
            return (leafCount ?? 0) > 0 && viewedLeafCount == leafCount
        }
        return (viewCount ?? 0) > 0
    }

    var metaLine: String {
        var parts: [String] = []
        if let y = year { parts.append(String(y)) }
        if let c = contentRating { parts.append(c) }
        if type == "show", let n = childCount {
            parts.append(n == 1 ? "1 Season" : "\(n) Seasons")
        } else if duration != nil {
            parts.append(formatDuration(duration))
        }
        if let r = Media?.first?.videoResolution {
            parts.append(Int(r) != nil ? r + "p" : r.uppercased())
        }
        return parts.joined(separator: " · ")
    }

    var castLine: String? {
        guard let r = Role, !r.isEmpty else { return nil }
        return "Starring: " + r.prefix(4).map { $0.tag }.joined(separator: ", ")
    }

    var cardSubtitle: String {
        var s = type == "episode" ? episodeLabel : (year.map { String($0) } ?? "")
        if let o = viewOffset, let d = duration, o > 0 {
            let left = max((d - o) / 60000, 1)
            s += (s.isEmpty ? "" : " · ") + "\(left)m left"
        }
        return s
    }
}

/// A subtitle found by Plex's online search.
struct SubtitleHit {
    let key: String
    let label: String
}

struct LibraryQuery: Equatable {
    var sort = LibraryQuery.sorts[0].key
    var unwatched = false
    var genre: String?

    static let sorts: [(key: String, label: String)] = [
        ("titleSort", "A to Z"),
        ("addedAt:desc", "Newly added"),
        ("originallyAvailableAt:desc", "Newest release"),
        ("audienceRating:desc", "Top rated"),
    ]
}
