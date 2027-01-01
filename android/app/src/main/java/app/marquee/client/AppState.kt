package app.marquee.client

import android.app.Application
import android.app.DownloadManager
import android.content.Context
import android.net.Uri
import android.os.Environment
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID

class MarqueeApplication : Application() {
    lateinit var state: AppState
        private set

    override fun onCreate() {
        super.onCreate()
        PlexHeaders.init(getSharedPreferences("marquee", MODE_PRIVATE))
        state = AppState(this)
    }
}

enum class Phase { SignedOut, Profiles, Ready }

data class PlayRequest(
    val item: Item?,
    val localFile: String?,
    val fromStart: Boolean,
    val live: LiveChannel? = null,
    val channels: List<LiveChannel> = emptyList(),
    val id: String = UUID.randomUUID().toString(),
)

class AppState(context: Context) {
    private val prefs = context.getSharedPreferences("marquee", Context.MODE_PRIVATE)

    /** Android TV / Google TV / Fire TV: remote control, no touch, no mini player. */
    val isTv: Boolean = run {
        val ui = context.getSystemService(android.app.UiModeManager::class.java)
        ui?.currentModeType == android.content.res.Configuration.UI_MODE_TYPE_TELEVISION ||
            context.packageManager.hasSystemFeature(android.content.pm.PackageManager.FEATURE_LEANBACK)
    }

    /** True while the player is shrunk to the mini (picture-in-picture) window. */
    var inPip by mutableStateOf(false)

    val appContext: Context = context.applicationContext

    // Starred channels, kept per server on this device.
    private var favourites by mutableStateOf<Map<String, Set<String>>>(
        prefs.all.filterKeys { it.startsWith("fav.") }.mapNotNull { (k, _) ->
            prefs.getStringSet(k, null)?.let { k.removePrefix("fav.") to it.toSet() }
        }.toMap(),
    )

    val favouriteChannels: Set<String> get() = server?.machineId?.let { favourites[it] } ?: emptySet()

    var onlyFavourites by mutableStateOf(prefs.getBoolean("onlyFavourites", false))
        private set

    /** The picture is enlarged to fill the screen, cropping the edges. */
    var zoomToFill by mutableStateOf(prefs.getBoolean("zoomToFill", false))
        private set

    /** Shows the brightness and volume bars in the player. */
    var levelBars by mutableStateOf(prefs.getBoolean("levelBars", true))
        private set

    /** The player's screen lock is on, so the phone's volume buttons are ignored too. */
    var playerLocked by mutableStateOf(false)

    fun toggleLevelBars() {
        levelBars = !levelBars
        prefs.edit().putBoolean("levelBars", levelBars).apply()
    }

    fun toggleFavourite(id: String) {
        val s = server?.machineId ?: return
        val now = favourites[s] ?: emptySet()
        val new = if (id in now) now - id else now + id
        favourites = favourites + (s to new)
        prefs.edit().putStringSet("fav.$s", new).apply()
    }

    fun toggleOnlyFavourites() {
        onlyFavourites = !onlyFavourites
        prefs.edit().putBoolean("onlyFavourites", onlyFavourites).apply()
    }

    fun setZoom(on: Boolean) {
        zoomToFill = on
        prefs.edit().putBoolean("zoomToFill", on).apply()
    }

    /** For fire-and-forget calls (progress reports) that must outlive a screen. */
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    var phase by mutableStateOf(Phase.SignedOut)
    var server by mutableStateOf<ServerConn?>(null)
        private set
    var servers by mutableStateOf<List<Resource>>(emptyList())
    var profileName by mutableStateOf("")
    var nowPlaying by mutableStateOf<PlayRequest?>(null)
    var banner by mutableStateOf<String?>(null)
    var refreshTick by mutableIntStateOf(0)

    /** A newer PlexFlix build found when the app opened; Home shows a banner for it and More offers to install it. */
    var update by mutableStateOf<Updates.Release?>(null)

    /** "Alex Brown" → "AB", for the profile badge on Home and More. */
    val profileInitials: String
        get() = profileName.split(" ").filter { it.isNotBlank() }.take(2)
            .joinToString("") { it.take(1).uppercase() }
            .ifEmpty { "?" }

    var accountToken: String? = prefs.getString("accountToken", null)
        private set
    private var userToken: String? = prefs.getString("userToken", null)

    val downloads = Downloads(context, this)

    val api: PlexServer? get() = server?.let { PlexServer(it) }

    init {
        profileName = prefs.getString("profileName", "") ?: ""
        server = ServerConn.fromJson(prefs.getString("server", null))
        phase = when {
            accountToken == null -> Phase.SignedOut
            userToken != null && server != null -> Phase.Ready
            else -> Phase.Profiles
        }
    }

    private fun persist() {
        prefs.edit()
            .putString("accountToken", accountToken)
            .putString("userToken", userToken)
            .putString("profileName", profileName)
            .putString("server", server?.toJson())
            .apply()
    }

    fun signedIn(token: String) {
        accountToken = token
        persist()
        phase = Phase.Profiles
    }

    suspend fun choose(user: HomeUser, pin: String?) {
        val acct = accountToken ?: return
        val token = if (user.isAccountFallback) acct else PlexTv.switchUser(user.uuid, pin, acct)
        userToken = token
        profileName = user.title
        loadServers()
        val preferred = servers.firstOrNull { it.clientIdentifier == server?.machineId }
            ?: servers.firstOrNull { it.owned }
            ?: servers.firstOrNull()
            ?: throw PlexException("No Plex Media Server found on this account.")
        server = PlexTv.connect(preferred, token)
        persist()
        phase = Phase.Ready
    }

    suspend fun loadServers() {
        val t = userToken ?: accountToken ?: return
        servers = PlexTv.servers(t)
    }

    suspend fun use(res: Resource) {
        try {
            server = PlexTv.connect(res, userToken ?: accountToken ?: "")
            persist()
        } catch (e: Exception) {
            banner = e.message
        }
    }

    suspend fun reconnect() {
        try {
            loadServers()
            val r = servers.firstOrNull { it.clientIdentifier == server?.machineId } ?: servers.firstOrNull()
                ?: throw PlexException("No Plex Media Server found on this account.")
            server = PlexTv.connect(r, userToken ?: accountToken ?: "")
            persist()
        } catch (e: Exception) {
            banner = e.message
        }
    }

    fun switchProfile() {
        phase = Phase.Profiles
    }

    fun signOut() {
        accountToken = null
        userToken = null
        server = null
        servers = emptyList()
        profileName = ""
        persist()
        phase = Phase.SignedOut
    }

    suspend fun play(item: Item, fromStart: Boolean = false) {
        var target = item
        if (item.type == "show" || item.type == "season") {
            val a = api ?: return
            try {
                val showKey = if (item.type == "season") item.parentRatingKey ?: item.ratingKey else item.ratingKey
                target = a.nextEpisode(showKey) ?: run {
                    banner = "No episodes found."
                    return
                }
            } catch (e: Exception) {
                banner = e.message
                return
            }
        }
        nowPlaying = PlayRequest(target, downloads.localPath(target.ratingKey), fromStart)
    }

    fun playLive(channel: LiveChannel, lineup: List<LiveChannel>) {
        nowPlaying = PlayRequest(null, null, false, channel, lineup)
    }

    fun playbackEnded() {
        scope.launch {
            delay(1000)
            refreshTick++
        }
    }
}

/** Offline downloads of the original file, using Android's download manager (keeps going if the app closes). */
class Downloads(private val context: Context, private val app: AppState) {
    data class Record(val item: Item, val downloadId: Long, val fileName: String, val done: Boolean, val bytes: Long?)

    sealed interface State {
        data object None : State
        data class Downloading(val progress: Float) : State
        data object Done : State
    }

    private val prefs = context.getSharedPreferences("downloads", Context.MODE_PRIVATE)
    private val dm = context.getSystemService(DownloadManager::class.java)
    private var pollJob: Job? = null

    var records by mutableStateOf(load())
        private set
    var progress by mutableStateOf<Map<String, Float>>(emptyMap())
        private set
    var lastError by mutableStateOf<String?>(null)

    init {
        if (records.any { !it.done }) startPolling()
    }

    private fun dir(): File = context.getExternalFilesDir(Environment.DIRECTORY_MOVIES) ?: context.filesDir

    fun state(item: Item): State {
        val r = records.firstOrNull { it.item.ratingKey == item.ratingKey } ?: return State.None
        if (r.done && localPath(item.ratingKey) != null) return State.Done
        if (!r.done) return State.Downloading(progress[item.ratingKey] ?: 0f)
        return State.None
    }

    fun localPath(ratingKey: String): String? {
        val r = records.firstOrNull { it.item.ratingKey == ratingKey && it.done } ?: return null
        val f = File(dir(), r.fileName)
        return if (f.exists()) Uri.fromFile(f).toString() else null
    }

    val usedBytes: Long get() = records.filter { it.done }.sumOf { it.bytes ?: 0L }

    fun start(item: Item, api: PlexServer) {
        val url = api.downloadUrl(item) ?: return
        val ext = (item.partContainer ?: item.container ?: "mp4").lowercase()
        val name = "${item.ratingKey}.$ext"
        File(dir(), name).delete()
        val title = if (item.type == "episode") "${item.displayTitle} · ${item.episodeLabel}" else item.title
        val req = DownloadManager.Request(Uri.parse(url))
            .setTitle(title)
            .setDescription("PlexFlix")
            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
            .setDestinationInExternalFilesDir(context, Environment.DIRECTORY_MOVIES, name)
            .setAllowedOverMetered(true)
            .setAllowedOverRoaming(true)
        val id = try {
            dm.enqueue(req)
        } catch (e: Exception) {
            lastError = e.message
            return
        }
        records = listOf(Record(item, id, name, false, item.partSize)) + records.filter { it.item.ratingKey != item.ratingKey }
        save()
        startPolling()
    }

    fun cancel(ratingKey: String) {
        records.firstOrNull { it.item.ratingKey == ratingKey && !it.done }?.let { dm.remove(it.downloadId) }
        records = records.filterNot { it.item.ratingKey == ratingKey && !it.done }
        progress = progress - ratingKey
        save()
    }

    fun delete(ratingKey: String) {
        records.firstOrNull { it.item.ratingKey == ratingKey }?.let { r ->
            runCatching { dm.remove(r.downloadId) }
            File(dir(), r.fileName).delete()
        }
        records = records.filterNot { it.item.ratingKey == ratingKey }
        progress = progress - ratingKey
        save()
    }

    private fun startPolling() {
        if (pollJob?.isActive == true) return
        pollJob = app.scope.launch {
            while (isActive && records.any { !it.done }) {
                poll()
                delay(1000)
            }
        }
    }

    private fun poll() {
        var changed = false
        val p = progress.toMutableMap()
        val updated = records.mapNotNull { r ->
            if (r.done) return@mapNotNull r
            val c = dm.query(DownloadManager.Query().setFilterById(r.downloadId)) ?: return@mapNotNull r
            c.use {
                if (!it.moveToFirst()) {
                    changed = true
                    p.remove(r.item.ratingKey)
                    return@mapNotNull null
                }
                val status = it.getInt(it.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
                val got = it.getLong(it.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR))
                val total = it.getLong(it.getColumnIndexOrThrow(DownloadManager.COLUMN_TOTAL_SIZE_BYTES))
                when (status) {
                    DownloadManager.STATUS_SUCCESSFUL -> {
                        changed = true
                        p.remove(r.item.ratingKey)
                        r.copy(done = true, bytes = if (total > 0) total else r.bytes)
                    }
                    DownloadManager.STATUS_FAILED -> {
                        changed = true
                        p.remove(r.item.ratingKey)
                        lastError = "Download of ${r.item.displayTitle} failed."
                        null
                    }
                    else -> {
                        if (total > 0) p[r.item.ratingKey] = got.toFloat() / total
                        r
                    }
                }
            }
        }
        progress = p
        if (changed) {
            records = updated
            save()
        }
    }

    private fun save() {
        val a = JSONArray()
        records.forEach { r ->
            a.put(
                JSONObject().put("item", r.item.raw).put("id", r.downloadId).put("file", r.fileName)
                    .put("done", r.done).put("bytes", r.bytes ?: 0L),
            )
        }
        prefs.edit().putString("records", a.toString()).apply()
    }

    private fun load(): List<Record> = try {
        val a = JSONArray(prefs.getString("records", "[]"))
        (0 until a.length()).mapNotNull { i ->
            val o = a.getJSONObject(i)
            val item = Item.from(JSONObject(o.getString("item"))) ?: return@mapNotNull null
            Record(item, o.getLong("id"), o.getString("file"), o.getBoolean("done"), o.optLong("bytes").takeIf { it > 0 })
        }
    } catch (e: Exception) {
        emptyList()
    }
}
