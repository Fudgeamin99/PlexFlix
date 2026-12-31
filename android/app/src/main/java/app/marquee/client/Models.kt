package app.marquee.client

import org.json.JSONObject
import java.text.DateFormat
import java.util.Date

data class Stream(val id: Int, val type: Int, val label: String, val selected: Boolean)

data class Marker(val type: String, val start: Long, val end: Long)

data class Item(
    val ratingKey: String,
    val key: String?,
    val type: String?,
    val title: String,
    val grandparentTitle: String?,
    val parentTitle: String?,
    val grandparentRatingKey: String?,
    val parentRatingKey: String?,
    val parentIndex: Int?,
    val index: Int?,
    val summary: String?,
    val year: Int?,
    val thumb: String?,
    val art: String?,
    val parentThumb: String?,
    val grandparentThumb: String?,
    val grandparentArt: String?,
    val duration: Long?,
    val viewOffset: Long?,
    val viewCount: Int?,
    val contentRating: String?,
    val leafCount: Int?,
    val viewedLeafCount: Int?,
    val childCount: Int?,
    val container: String?,
    val videoCodec: String?,
    val audioCodec: String?,
    val videoResolution: String?,
    val mediaBitrate: Int?,
    val audioChannels: Int?,
    val videoFrameRate: String?,
    val width: Int?,
    val height: Int?,
    val partId: Int?,
    val partKey: String?,
    val partContainer: String?,
    val partSize: Long?,
    /** "sd" when the server has made preview pictures for this file. */
    val partIndexes: String?,
    val streams: List<Stream>,
    val markers: List<Marker>,
    val roles: List<String>,
    val raw: String,
) {
    companion object {
        fun from(o: JSONObject): Item? {
            val rk = o.str("ratingKey") ?: return null
            val media = o.arr("Media").firstOrNull()
            val part = media?.arr("Part")?.firstOrNull()
            return Item(
                ratingKey = rk,
                key = o.str("key"),
                type = o.str("type"),
                title = o.str("title") ?: "",
                grandparentTitle = o.str("grandparentTitle"),
                parentTitle = o.str("parentTitle"),
                grandparentRatingKey = o.str("grandparentRatingKey"),
                parentRatingKey = o.str("parentRatingKey"),
                parentIndex = o.int("parentIndex"),
                index = o.int("index"),
                summary = o.str("summary"),
                year = o.int("year"),
                thumb = o.str("thumb"),
                art = o.str("art"),
                parentThumb = o.str("parentThumb"),
                grandparentThumb = o.str("grandparentThumb"),
                grandparentArt = o.str("grandparentArt"),
                duration = o.long("duration"),
                viewOffset = o.long("viewOffset"),
                viewCount = o.int("viewCount"),
                contentRating = o.str("contentRating"),
                leafCount = o.int("leafCount"),
                viewedLeafCount = o.int("viewedLeafCount"),
                childCount = o.int("childCount"),
                container = media?.str("container"),
                videoCodec = media?.str("videoCodec"),
                audioCodec = media?.str("audioCodec"),
                videoResolution = media?.str("videoResolution"),
                mediaBitrate = media?.int("bitrate"),
                audioChannels = media?.int("audioChannels"),
                videoFrameRate = media?.str("videoFrameRate"),
                width = media?.int("width"),
                height = media?.int("height"),
                partId = part?.int("id"),
                partKey = part?.str("key"),
                partContainer = part?.str("container"),
                partSize = part?.long("size"),
                partIndexes = part?.str("indexes"),
                streams = part?.arr("Stream")?.mapNotNull { s ->
                    val id = s.int("id") ?: return@mapNotNull null
                    Stream(id, s.int("streamType") ?: 0, s.str("extendedDisplayTitle", "displayTitle") ?: "Track $id", s.bool("selected") ?: false)
                } ?: emptyList(),
                markers = o.arr("Marker").mapNotNull { m ->
                    val st = m.long("startTimeOffset") ?: return@mapNotNull null
                    Marker(m.str("type") ?: "", st, m.long("endTimeOffset") ?: st)
                },
                roles = o.arr("Role").mapNotNull { it.str("tag") },
                raw = o.toString(),
            )
        }
    }

    /** Episodes and seasons open their show's page. */
    val detailKey: String
        get() = when (type) {
            "episode" -> grandparentRatingKey ?: ratingKey
            "season" -> parentRatingKey ?: ratingKey
            else -> ratingKey
        }

    val posterPath: String?
        get() = when (type) {
            "episode" -> grandparentThumb ?: thumb
            "season" -> parentThumb ?: thumb
            else -> thumb
        }

    val landscapePath: String? get() = if (type == "episode") thumb ?: grandparentArt else art ?: thumb

    val displayTitle: String
        get() = when (type) {
            "episode" -> grandparentTitle ?: title
            "season" -> parentTitle ?: title
            else -> title
        }

    val episodeLabel: String get() = "S${parentIndex ?: 0}:E${index ?: 0}"

    val progress: Float?
        get() {
            val o = viewOffset ?: return null
            val d = duration ?: return null
            if (o <= 0 || d <= 0) return null
            return (o.toFloat() / d).coerceIn(0f, 1f)
        }

    val isWatched: Boolean
        get() = if (type == "show" || type == "season") {
            (leafCount ?: 0) > 0 && viewedLeafCount == leafCount
        } else {
            (viewCount ?: 0) > 0
        }

    val metaLine: String
        get() {
            val parts = mutableListOf<String>()
            year?.let { parts.add(it.toString()) }
            contentRating?.let { parts.add(it) }
            if (type == "show" && childCount != null) {
                parts.add(if (childCount == 1) "1 Season" else "$childCount Seasons")
            } else if (duration != null) {
                parts.add(formatDuration(duration))
            }
            videoResolution?.let { parts.add(if (it.toIntOrNull() != null) "${it}p" else it.uppercase()) }
            return parts.joinToString(" · ")
        }

    val castLine: String? get() = if (roles.isEmpty()) null else "Starring: " + roles.take(4).joinToString(", ")

    val cardSubtitle: String
        get() {
            var s = if (type == "episode") episodeLabel else year?.toString() ?: ""
            val o = viewOffset
            val d = duration
            if (o != null && d != null && o > 0) {
                val left = maxOf((d - o) / 60000, 1)
                s += (if (s.isEmpty()) "" else " · ") + "${left}m left"
            }
            return s
        }
}

data class Hub(val identifier: String?, val title: String, val items: List<Item>) {
    val id: String get() = (identifier ?: "") + "|" + title

    val isContinue: Boolean
        get() {
            val h = (identifier ?: "").lowercase()
            return h.contains("continue") || h.contains("ondeck")
        }

    fun videoOnly() = copy(items = items.filter { it.type in setOf("movie", "show", "season", "episode") })

    companion object {
        fun from(o: JSONObject) = Hub(
            o.str("hubIdentifier"),
            o.str("title") ?: "",
            o.arr("Metadata").mapNotNull { Item.from(it) },
        )
    }
}

data class Airing(val title: String, val thumb: String?, val begins: Long, val ends: Long) {
    fun progress(now: Long = System.currentTimeMillis()): Float {
        val total = ends - begins
        if (total <= 0) return 0f
        return ((now - begins).toFloat() / total).coerceIn(0f, 1f)
    }

    val timeRange: String
        get() {
            val f = DateFormat.getTimeInstance(DateFormat.SHORT)
            return "${f.format(Date(begins))} – ${f.format(Date(ends))}"
        }
}

data class LiveChannel(
    val id: String,
    val tuneIds: List<String>,
    val dvrKey: String,
    val number: String,
    val title: String,
    val thumb: String?,
    val now: Airing? = null,
    val next: Airing? = null,
) {
    val label: String get() = if (number.isEmpty()) title else "$number  $title"

    /** What is on at this moment, even if the guide was loaded a while ago. */
    fun airing(at: Long = System.currentTimeMillis()): Airing? = listOfNotNull(now, next).firstOrNull { it.begins <= at && it.ends > at }
}

/** A subtitle found by Plex's online search. */
data class SubtitleHit(val key: String, val label: String)

data class Genre(val key: String, val title: String)

data class LibraryQuery(val sort: String = "titleSort", val unwatched: Boolean = false, val genre: String? = null) {
    companion object {
        val sorts = listOf(
            "titleSort" to "A to Z",
            "addedAt:desc" to "Newly added",
            "originallyAvailableAt:desc" to "Newest release",
            "audienceRating:desc" to "Top rated",
        )
    }
}

/** The channel [step] places away. With two or more favourites on the list, only those are visited. */
fun neighbourChannel(current: String?, channels: List<LiveChannel>, favourites: Set<String>, step: Int): LiveChannel? {
    val at = channels.indexOfFirst { it.id == current }
    if (channels.size < 2 || at < 0) return null
    val onlyFavourites = channels.count { it.id in favourites } > 1
    var i = at
    repeat(channels.size) {
        i = (i + step + channels.size) % channels.size
        if (i != at && (!onlyFavourites || channels[i].id in favourites)) return channels[i]
    }
    return null
}

fun formatDuration(ms: Long?): String {
    if (ms == null || ms <= 0) return ""
    val m = ms / 60000
    return if (m >= 60) "${m / 60}h ${m % 60}m" else "${maxOf(m, 1)}m"
}

fun timeString(ms: Long): String {
    if (ms <= 0) return "0:00"
    val t = ms / 1000
    val h = t / 3600
    val m = (t % 3600) / 60
    val s = t % 60
    return if (h > 0) "%d:%02d:%02d".format(h, m, s) else "%d:%02d".format(m, s)
}
