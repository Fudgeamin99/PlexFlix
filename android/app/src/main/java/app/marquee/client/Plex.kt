package app.marquee.client

import android.content.SharedPreferences
import android.os.Build
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import java.util.concurrent.TimeUnit

class PlexException(message: String) : Exception(message)

object PlexHeaders {
    const val PRODUCT = "PlexFlix"
    var clientId: String = UUID.randomUUID().toString()
        private set

    fun init(prefs: SharedPreferences) {
        val existing = prefs.getString("clientId", null)
        if (existing != null) {
            clientId = existing
        } else {
            prefs.edit().putString("clientId", clientId).apply()
        }
    }

    fun apply(b: Request.Builder, token: String?, json: Boolean = true): Request.Builder {
        b.header("X-Plex-Product", PRODUCT)
            .header("X-Plex-Version", "1.0")
            .header("X-Plex-Client-Identifier", clientId)
            .header("X-Plex-Platform", "Android")
            .header("X-Plex-Platform-Version", Build.VERSION.RELEASE ?: "")
            .header("X-Plex-Device", Build.MODEL ?: "Android")
            .header("X-Plex-Device-Name", "PlexFlix on Android")
            .header("Accept", if (json) "application/json" else "application/xml")
        if (token != null) b.header("X-Plex-Token", token)
        return b
    }
}

object Http {
    val client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(45, TimeUnit.SECONDS)
        .build()

    val quick: OkHttpClient = client.newBuilder()
        .connectTimeout(5, TimeUnit.SECONDS)
        .readTimeout(5, TimeUnit.SECONDS)
        .callTimeout(6, TimeUnit.SECONDS)
        .build()

    suspend fun call(req: Request, c: OkHttpClient = client): Pair<Int, String> = withContext(Dispatchers.IO) {
        c.newCall(req).execute().use { r -> r.code to (r.body?.string() ?: "") }
    }
}

// ---------- JSON helpers (Plex's shapes vary, so everything is read leniently) ----------

fun JSONObject.str(vararg keys: String): String? {
    for (k in keys) {
        if (!has(k) || isNull(k)) continue
        val s = when (val v = opt(k)) {
            is String -> v
            is Number, is Boolean -> v.toString()
            else -> null
        }
        if (!s.isNullOrEmpty()) return s
    }
    return null
}

fun JSONObject.long(k: String): Long? = when (val v = opt(k)) {
    is Number -> v.toLong()
    is String -> v.toDoubleOrNull()?.toLong()
    else -> null
}

fun JSONObject.int(k: String): Int? = long(k)?.toInt()

fun JSONObject.bool(k: String): Boolean? = when (val v = opt(k)) {
    is Boolean -> v
    is Number -> v.toInt() != 0
    is String -> v == "1" || v.equals("true", true)
    else -> null
}

fun JSONObject.arr(k: String): List<JSONObject> {
    val a = optJSONArray(k) ?: return emptyList()
    return (0 until a.length()).mapNotNull { a.optJSONObject(it) }
}

private val emptyBody = ByteArray(0).toRequestBody(null)

// ---------- Models ----------

data class ServerConn(val name: String, val machineId: String, val baseUrl: String, val token: String) {
    fun toJson(): String = JSONObject()
        .put("name", name).put("machineId", machineId).put("baseUrl", baseUrl).put("token", token).toString()

    companion object {
        fun fromJson(s: String?): ServerConn? = try {
            val o = JSONObject(s ?: return null)
            ServerConn(o.getString("name"), o.getString("machineId"), o.getString("baseUrl"), o.getString("token"))
        } catch (e: Exception) {
            null
        }
    }
}

data class Connection(val uri: String, val local: Boolean, val relay: Boolean)

data class Resource(
    val name: String,
    val clientIdentifier: String,
    val accessToken: String?,
    val owned: Boolean,
    val connections: List<Connection>,
)

data class HomeUser(
    val id: String,
    val uuid: String,
    val title: String,
    val thumb: String?,
    val protected: Boolean,
    val isAccountFallback: Boolean = false,
)

data class Section(val key: String, val title: String, val type: String)

// ---------- plex.tv ----------

object PlexTv {
    private suspend fun call(
        path: String,
        method: String = "GET",
        token: String? = null,
        query: Map<String, String> = emptyMap(),
        json: Boolean = true,
    ): String {
        val u = "https://plex.tv$path".toHttpUrl().newBuilder()
        query.forEach { (k, v) -> u.addQueryParameter(k, v) }
        val b = Request.Builder().url(u.build())
        if (method == "POST") b.post(emptyBody)
        PlexHeaders.apply(b, token, json)
        val (code, body) = Http.call(b.build())
        if (code == 401 || code == 403) throw PlexException("Plex rejected the sign-in or PIN.")
        if (code !in 200..299) throw PlexException("Plex returned an error (HTTP $code).")
        return body
    }

    /** strong = long code for the browser flow; otherwise a 4-character code for plex.tv/link (TVs). */
    suspend fun createPin(strong: Boolean = true): Pair<Int, String> {
        val o = JSONObject(call("/api/v2/pins", "POST", query = if (strong) mapOf("strong" to "true") else emptyMap()))
        return o.getInt("id") to o.getString("code")
    }

    suspend fun checkPin(id: Int): String? = JSONObject(call("/api/v2/pins/$id")).str("authToken")

    fun authUrl(code: String): String =
        "https://app.plex.tv/auth#?clientID=${PlexHeaders.clientId}&code=$code" +
            "&context%5Bdevice%5D%5Bproduct%5D=${PlexHeaders.PRODUCT}"

    suspend fun account(token: String): HomeUser {
        val o = JSONObject(call("/api/v2/user", token = token))
        val uuid = o.str("uuid") ?: ""
        return HomeUser(uuid, uuid, o.str("title", "username") ?: "Me", o.str("thumb"), false, true)
    }

    private fun xmlAttrs(xml: String, element: String): List<Map<String, String>> {
        val tag = Regex("<$element\\s([^>]*)>")
        val attr = Regex("([A-Za-z_:]+)=\"([^\"]*)\"")
        return tag.findAll(xml).map { m ->
            attr.findAll(m.groupValues[1]).associate { a -> a.groupValues[1] to unescape(a.groupValues[2]) }
        }.toList()
    }

    private fun unescape(s: String) = s.replace("&amp;", "&").replace("&quot;", "\"")
        .replace("&apos;", "'").replace("&#39;", "'").replace("&lt;", "<").replace("&gt;", ">")

    suspend fun homeUsers(token: String): List<HomeUser> {
        val xml = call("/api/home/users", token = token, json = false)
        return xmlAttrs(xml, "User").mapNotNull { a ->
            val uuid = a["uuid"] ?: return@mapNotNull null
            val p = a["protected"] ?: "0"
            HomeUser(a["id"] ?: uuid, uuid, a["title"] ?: a["username"] ?: "User", a["thumb"], p == "1" || p == "true")
        }
    }

    suspend fun switchUser(uuid: String, pin: String?, token: String): String {
        val body = call(
            "/api/v2/home/users/$uuid/switch", "POST", token,
            if (pin != null) mapOf("pin" to pin) else emptyMap(),
        )
        try {
            JSONObject(body).str("authToken", "authenticationToken")?.let { return it }
        } catch (_: Exception) {
        }
        Regex("auth(?:entication)?Token=\"([^\"]+)\"").find(body)?.let { return it.groupValues[1] }
        throw PlexException("Plex rejected the sign-in or PIN.")
    }

    suspend fun servers(token: String): List<Resource> {
        val a = JSONArray(call("/api/v2/resources", token = token, query = mapOf("includeHttps" to "1", "includeRelay" to "1")))
        return (0 until a.length()).mapNotNull { a.optJSONObject(it) }
            .filter { (it.str("provides") ?: "").contains("server") }
            .map { o ->
                Resource(
                    name = o.str("name") ?: "Plex server",
                    clientIdentifier = o.str("clientIdentifier") ?: "",
                    accessToken = o.str("accessToken"),
                    owned = o.bool("owned") ?: false,
                    connections = o.arr("connections").mapNotNull { c ->
                        val uri = c.str("uri") ?: return@mapNotNull null
                        Connection(uri, c.bool("local") ?: false, c.bool("relay") ?: false)
                    },
                )
            }
    }

    /** Tries every address at once and keeps the best that answers: local, then remote, then relay. */
    suspend fun connect(res: Resource, fallbackToken: String): ServerConn = coroutineScope {
        val token = res.accessToken ?: fallbackToken
        val ok = res.connections.map { c ->
            async(Dispatchers.IO) {
                try {
                    val req = PlexHeaders.apply(Request.Builder().url(c.uri.trimEnd('/') + "/identity"), token).build()
                    if (Http.call(req, Http.quick).first == 200) c else null
                } catch (e: Exception) {
                    null
                }
            }
        }.awaitAll().filterNotNull()
        val best = ok.minByOrNull { if (it.relay) 2 else if (it.local) 0 else 1 }
            ?: throw PlexException("Couldn't reach ${res.name}. Check it's running and remote access is on.")
        ServerConn(res.name, res.clientIdentifier, best.uri.trimEnd('/'), token)
    }
}

// ---------- Plex Media Server ----------

class PlexServer(val conn: ServerConn) {

    fun url(path: String, query: List<Pair<String, String>> = emptyList(), token: Boolean = false): String {
        val b = (conn.baseUrl + path).toHttpUrl().newBuilder()
        query.forEach { (k, v) -> b.addQueryParameter(k, v) }
        if (token) b.addQueryParameter("X-Plex-Token", conn.token)
        return b.build().toString()
    }

    suspend fun raw(
        path: String,
        query: List<Pair<String, String>> = emptyList(),
        method: String = "GET",
        session: String? = null,
    ): Pair<Int, String> {
        val b = Request.Builder().url(url(path, query))
        when (method) {
            "POST" -> b.post(emptyBody)
            "PUT" -> b.put(emptyBody)
            "DELETE" -> b.delete()
        }
        PlexHeaders.apply(b, conn.token)
        if (session != null) b.header("X-Plex-Session-Identifier", session)
        return Http.call(b.build())
    }

    suspend fun mc(path: String, query: List<Pair<String, String>> = emptyList(), method: String = "GET"): JSONObject {
        val (code, body) = raw(path, query, method)
        if (code == 401) throw PlexException("The server didn't accept this profile. Try switching profile.")
        if (code == 404) throw PlexException("That item no longer exists on the server.")
        if (code !in 200..299) throw PlexException("Plex returned an error (HTTP $code).")
        return try {
            JSONObject(body).optJSONObject("MediaContainer") ?: JSONObject()
        } catch (e: Exception) {
            JSONObject()
        }
    }

    suspend fun sections(): List<Section> = mc("/library/sections").arr("Directory").mapNotNull {
        val key = it.str("key") ?: return@mapNotNull null
        Section(key, it.str("title") ?: "Library", it.str("type") ?: "")
    }

    suspend fun homeHubs(section: String?): List<Hub> {
        val q = listOf("count" to "15")
        val hubs = if (section != null) {
            mc("/hubs/sections/$section", q).arr("Hub").map { Hub.from(it) }.toMutableList()
        } else {
            val list = mc("/hubs", q).arr("Hub").map { Hub.from(it) }.toMutableList()
            if (list.none { it.isContinue }) {
                val cw = try {
                    mc("/hubs/continueWatching/items", q).arr("Metadata").mapNotNull { Item.from(it) }
                } catch (e: Exception) {
                    emptyList()
                }
                if (cw.isNotEmpty()) list.add(0, Hub("home.continue", "Continue Watching", cw))
            }
            list
        }
        val video = hubs.map { it.videoOnly() }.filter { it.items.isNotEmpty() }
        return video.filter { it.isContinue } + video.filterNot { it.isContinue }
    }

    suspend fun sectionItems(section: Section, query: LibraryQuery, start: Int, size: Int): Pair<List<Item>, Int> {
        val show = section.type == "show"
        val filters = mutableListOf("sort" to query.sort)
        if (query.unwatched || query.genre != null) filters.add("type" to if (show) "2" else "1")
        if (query.unwatched) filters.add((if (show) "unwatchedLeaves" else "unwatched") to "1")
        query.genre?.let { filters.add("genre" to it) }
        val c = mc(
            "/library/sections/${section.key}/all",
            filters + listOf("X-Plex-Container-Start" to "$start", "X-Plex-Container-Size" to "$size"),
        )
        val items = c.arr("Metadata").mapNotNull { Item.from(it) }
        val total = c.int("totalSize") ?: if (items.size < size) start + items.size else Int.MAX_VALUE
        return items to total
    }

    suspend fun genres(section: Section): List<Genre> =
        mc("/library/sections/${section.key}/genre", listOf("type" to if (section.type == "show") "2" else "1"))
            .arr("Directory").mapNotNull { g -> Genre(g.str("key") ?: return@mapNotNull null, g.str("title") ?: return@mapNotNull null) }

    /** Searches online for subtitles, through the server. */
    suspend fun findSubtitles(ratingKey: String, language: String): List<SubtitleHit> =
        mc(
            "/library/metadata/$ratingKey/subtitles",
            listOf("language" to language, "hearingImpaired" to "0", "forced" to "0"),
        ).arr("Stream").mapNotNull { s ->
            SubtitleHit(s.str("key") ?: return@mapNotNull null, s.str("title", "extendedDisplayTitle", "displayTitle") ?: "Subtitles")
        }

    /** The server fetches the subtitle in the background; it shows up among the item's tracks a little later. */
    suspend fun addSubtitle(ratingKey: String, hit: SubtitleHit) {
        mc("/library/metadata/$ratingKey/subtitles", listOf("key" to hit.key), "PUT")
    }

    /** A small picture of the video at this moment, if the server has made them. */
    fun previewUrl(item: Item, ms: Long): String? {
        val id = item.partId ?: return null
        val kind = item.partIndexes ?: return null
        return url("/library/parts/$id/indexes/${kind.lowercase()}/$ms", token = true)
    }

    suspend fun metadata(ratingKey: String, markers: Boolean = false): Item {
        val q = if (markers) listOf("includeMarkers" to "1") else emptyList()
        return mc("/library/metadata/$ratingKey", q).arr("Metadata").firstNotNullOfOrNull { Item.from(it) }
            ?: throw PlexException("That item no longer exists on the server.")
    }

    suspend fun allLeaves(ratingKey: String): List<Item> =
        mc("/library/metadata/$ratingKey/allLeaves").arr("Metadata").mapNotNull { Item.from(it) }

    suspend fun nextEpisode(show: String): Item? {
        val eps = allLeaves(show)
        return eps.firstOrNull { (it.viewOffset ?: 0) > 0 && (it.viewCount ?: 0) == 0 }
            ?: eps.firstOrNull { (it.viewCount ?: 0) == 0 }
            ?: eps.firstOrNull()
    }

    suspend fun search(query: String): List<Item> {
        val hubs = mc("/hubs/search", listOf("query" to query, "limit" to "20")).arr("Hub").map { Hub.from(it) }
        val seen = HashSet<String>()
        return hubs.flatMap { it.videoOnly().items }.filter { seen.add(it.detailKey) }
    }

    suspend fun timeline(ratingKey: String, state: String, timeMs: Long, durationMs: Long) {
        raw(
            "/:/timeline", listOf(
                "ratingKey" to ratingKey, "key" to "/library/metadata/$ratingKey", "state" to state,
                "time" to "$timeMs", "duration" to "$durationMs",
            ),
        )
    }

    suspend fun setWatched(ratingKey: String, watched: Boolean) {
        raw(
            if (watched) "/:/scrobble" else "/:/unscrobble",
            listOf("identifier" to "com.plexapp.plugins.library", "key" to ratingKey),
        )
    }

    suspend fun stopTranscode(session: String) {
        raw("/video/:/transcode/universal/stop", listOf("session" to session))
    }

    suspend fun setStreams(partId: Int, audio: Int? = null, subtitle: Int? = null) {
        val q = mutableListOf("allParts" to "1")
        if (audio != null) q.add("audioStreamID" to "$audio")
        if (subtitle != null) q.add("subtitleStreamID" to "$subtitle")
        raw("/library/parts/$partId", q, "PUT")
    }

    fun imageUrl(path: String?, w: Int, h: Int): String? {
        if (path.isNullOrEmpty()) return null
        if (path.startsWith("http")) return path
        return url(
            "/photo/:/transcode",
            listOf("width" to "$w", "height" to "$h", "minSize" to "1", "upscale" to "1", "url" to path),
            token = true,
        )
    }

    private fun clientParams(session: String) = listOf(
        "session" to session, "X-Plex-Session-Identifier" to session,
        "X-Plex-Client-Identifier" to PlexHeaders.clientId, "X-Plex-Product" to PlexHeaders.PRODUCT,
        "X-Plex-Platform" to "Android", "X-Plex-Device" to (Build.MODEL ?: "Android"),
    )

    /** Direct-plays files the phone can decode, otherwise asks the server for HLS (subtitles burned in). */
    fun streamUrl(item: Item, session: String, forceTranscode: Boolean, maxKbps: Int?, resolution: String?): Pair<String, Boolean>? {
        val key = item.partKey ?: return null
        val container = (item.partContainer ?: item.container ?: "").lowercase()
        val video = (item.videoCodec ?: "").lowercase()
        val audio = (item.audioCodec ?: "").lowercase()
        val subtitleOn = item.streams.any { it.type == 3 && it.selected }
        val direct = container in setOf("mp4", "m4v", "mov", "mkv", "webm") &&
            video in setOf("h264", "hevc", "vp9", "av1") &&
            audio in setOf("aac", "mp3", "opus", "flac", "vorbis") &&
            !subtitleOn && !forceTranscode && maxKbps == null
        if (direct) return url(key, token = true) to false

        val q = listOf(
            "path" to "/library/metadata/${item.ratingKey}", "mediaIndex" to "0", "partIndex" to "0",
            "protocol" to "hls", "fastSeek" to "1", "directPlay" to "0",
            "directStream" to if (maxKbps == null) "1" else "0", "directStreamAudio" to "1",
            "videoQuality" to "100", "maxVideoBitrate" to "${maxKbps ?: 20000}",
            "videoResolution" to (resolution ?: "1920x1080"),
            "subtitleSize" to "100", "audioBoost" to "100", "subtitles" to "burn", "copyts" to "1",
        ) + clientParams(session)
        return url("/video/:/transcode/universal/start.m3u8", q, token = true) to true
    }

    /** What the server reports for this playback (transcoder decision, speed, bandwidth). Empty if not allowed or not found. */
    suspend fun sessionInfo(session: String): Map<String, String> {
        val mc = try {
            mc("/status/sessions")
        } catch (e: Exception) {
            return emptyMap()
        }
        fun obj(o: JSONObject, k: String): JSONObject? = o.optJSONObject(k) ?: o.optJSONArray(k)?.optJSONObject(0)
        val metas = mc.arr("Metadata")
        val mine = metas.firstOrNull { obj(it, "Session")?.str("id") == session }
            ?: metas.firstOrNull { obj(it, "Player")?.str("machineIdentifier") == PlexHeaders.clientId }
            ?: return emptyMap()
        val out = mutableMapOf<String, String>()
        for ((key, prefix) in listOf("TranscodeSession" to "ts.", "Session" to "session.", "Player" to "player.")) {
            val o = obj(mine, key) ?: continue
            for (k in o.keys()) {
                val v = o.opt(k)
                if (v is String || v is Number || v is Boolean) out[prefix + k] = v.toString()
            }
        }
        return out
    }

    fun downloadUrl(item: Item): String? = item.partKey?.let { url(it, listOf("download" to "1"), token = true) }

    // ---------- Live TV ----------

    suspend fun liveChannels(): List<LiveChannel> {
        val dvrs = mc("/livetv/dvrs").arr("Dvr")
        if (dvrs.isEmpty()) {
            throw PlexException("Live TV isn't set up on this server. Add a tuner in Plex under Settings › Live TV & DVR.")
        }
        val now = System.currentTimeMillis()
        val all = mutableListOf<LiveChannel>()
        val seen = HashSet<String>()
        for (dvr in dvrs) {
            val dvrKey = dvr.str("key", "id") ?: continue
            val epg = dvr.str("epgIdentifier") ?: "tv.plex.providers.epg.cloud:$dvrKey"
            val q = dvr.str("lineup")?.let { listOf("lineup" to it) } ?: emptyList()
            val channels = mutableListOf<LiveChannel>()
            try {
                for (ch in mc("/$epg/lineups/dvr/channels", q).arr("Channel")) {
                    val ids = listOf("identifier", "gridKey", "channelIdentifier", "id", "vcn", "channelVcn")
                        .mapNotNull { ch.str(it) }.distinct()
                    val first = ids.firstOrNull() ?: continue
                    channels.add(
                        LiveChannel(
                            id = first, tuneIds = ids, dvrKey = dvrKey,
                            number = ch.str("channelVcn", "vcn") ?: "",
                            title = ch.str("title", "callSign") ?: first,
                            thumb = ch.str("thumb"),
                        ),
                    )
                }
            } catch (_: Exception) {
            }
            val rows = try {
                guide(epg, now, 4)
            } catch (e: Exception) {
                emptyList()
            }
            if (channels.isEmpty()) {
                for (r in rows) {
                    if (channels.none { it.id == r.channel }) {
                        channels.add(LiveChannel(r.channel, listOf(r.channel), dvrKey, r.number ?: "", r.title ?: r.channel, r.thumb))
                    }
                }
            }
            val withGuide = channels.map { c ->
                val mine = rows.filter { it.channel in c.tuneIds }.sortedBy { it.airing.begins }
                c.copy(
                    now = mine.firstOrNull { it.airing.begins <= now && it.airing.ends > now }?.airing,
                    next = mine.firstOrNull { it.airing.begins > now }?.airing,
                )
            }
            withGuide.forEach { if (seen.add(it.id)) all.add(it) }
        }
        return all.sortedWith(compareBy({ it.number.toDoubleOrNull() ?: Double.MAX_VALUE }, { it.title }))
    }

    private class GuideRow(val channel: String, val title: String?, val number: String?, val thumb: String?, val airing: Airing)

    private suspend fun guide(epg: String, fromMs: Long, hours: Int): List<GuideRow> {
        val start = fromMs / 1000
        val end = start + hours * 3600
        val u = (conn.baseUrl + "/$epg/grid").toHttpUrl().newBuilder()
            .encodedQuery("type=1%2C4&beginsAt%3C=$end&endsAt%3E=$start").build()
        val b = PlexHeaders.apply(Request.Builder().url(u), conn.token).build()
        val (code, body) = Http.call(b)
        if (code !in 200..299) return emptyList()
        val mc = JSONObject(body).optJSONObject("MediaContainer") ?: return emptyList()
        val rows = mutableListOf<GuideRow>()
        for (m in mc.arr("Metadata")) {
            val title = m.str("grandparentTitle", "title") ?: "Programme"
            val thumb = m.str("grandparentThumb", "thumb")
            val medias = m.arr("Media").ifEmpty { listOf(m) }
            for (media in medias) {
                val ch = media.str("channelIdentifier") ?: m.str("channelIdentifier") ?: continue
                val b0 = media.long("beginsAt") ?: m.long("beginsAt") ?: continue
                val e0 = media.long("endsAt") ?: m.long("endsAt") ?: continue
                rows.add(
                    GuideRow(
                        ch, media.str("channelTitle", "channelCallSign"), media.str("channelVcn"),
                        media.str("channelThumb"), Airing(title, thumb, b0 * 1000, e0 * 1000),
                    ),
                )
            }
        }
        return rows
    }

    /** Tunes a channel; Plex nests the live session differently between versions, so the whole reply is searched. */
    suspend fun tune(ch: LiveChannel, session: String): Pair<String, String?> {
        val notes = mutableListOf<String>()
        for (id in ch.tuneIds) {
            val (code, body0) = try {
                raw(
                    "/livetv/dvrs/${ch.dvrKey}/channels/${android.net.Uri.encode(id, ".")}/tune",
                    listOf("X-Plex-Session-Identifier" to session), "POST", session,
                )
            } catch (e: Exception) {
                notes.add("$id: ${e.message}")
                continue
            }
            if (code == 503) throw PlexException("All tuners are busy. Stop another live stream or recording and try again.")
            val body = body0.replace("\\/", "/")
            if (code in 200..299) {
                Regex("/livetv/sessions/[^\"'\\s<>?]+").find(body)?.let { m ->
                    val full = m.value
                    val parts = full.split("/").filter { it.isNotEmpty() }
                    val sessionPath = if (parts.size >= 3) "/" + parts.take(3).joinToString("/") else full
                    return sessionPath to (if (full.endsWith(".m3u8")) full else null)
                }
                Regex("\"uuid\"\\s*:\\s*\"([0-9a-fA-F-]{20,})\"|uuid=\"([0-9a-fA-F-]{20,})\"").find(body)?.let { m ->
                    val uuid = m.groupValues[1].ifEmpty { m.groupValues[2] }
                    return "/livetv/sessions/$uuid" to null
                }
            }
            notes.add("$id: HTTP $code ${body.take(160).replace("\n", " ")}")
        }
        throw PlexException("Plex couldn't tune that channel.\n\n" + notes.take(3).joinToString("\n"))
    }

    fun liveStreamUrl(sessionPath: String, session: String): String {
        val q = listOf(
            "path" to sessionPath, "mediaIndex" to "0", "partIndex" to "0", "protocol" to "hls",
            "offset" to "-1", "fastSeek" to "1", "hasMDE" to "1", "directPlay" to "0", "directStream" to "1",
            "directStreamAudio" to "1", "videoQuality" to "100", "maxVideoBitrate" to "8000",
            "videoResolution" to "1920x1080", "subtitles" to "none", "audioBoost" to "100",
        ) + clientParams(session)
        return url("/video/:/transcode/universal/start.m3u8", q, token = true)
    }

    suspend fun liveTimeline(sessionPath: String, session: String, state: String, timeMs: Long) {
        raw(
            "/:/timeline",
            listOf("key" to sessionPath, "state" to state, "time" to "$timeMs", "duration" to "0", "continuing" to "0"),
            session = session,
        )
    }

    suspend fun endLive(sessionPath: String, session: String) {
        runCatching { liveTimeline(sessionPath, session, "stopped", 0) }
        runCatching { stopTranscode(session) }
        runCatching { raw(sessionPath, method = "DELETE", session = session) }
    }
}
