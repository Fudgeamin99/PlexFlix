package app.marquee.client

import android.content.Context
import android.media.AudioManager
import android.provider.Settings
import android.content.pm.ActivityInfo
import android.view.WindowManager
import androidx.activity.compose.BackHandler
import androidx.annotation.OptIn
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.List
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.BrightnessHigh
import androidx.compose.material.icons.filled.Forward10
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.PictureInPictureAlt
import androidx.compose.material.icons.filled.ScreenRotation
import androidx.compose.material.icons.automirrored.filled.VolumeUp
import androidx.compose.material.icons.filled.HighQuality
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Replay10
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.SkipNext
import androidx.compose.material.icons.filled.Subtitles
import androidx.compose.material.icons.filled.VideoLibrary
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.util.Locale
import java.util.UUID

enum class Panel { None, AudioSubs, Quality, Episodes, Channels }

data class Quality(val id: String, val label: String, val kbps: Int?, val resolution: String?) {
    companion object {
        val all = listOf(
            Quality("original", "Original", null, null),
            Quality("1080", "1080p · 12 Mbps", 12000, "1920x1080"),
            Quality("720", "720p · 4 Mbps", 4000, "1280x720"),
            Quality("480", "480p · 1.5 Mbps", 1500, "854x480"),
        )
    }
}

@OptIn(UnstableApi::class)
class PlaybackController(context: Context, private val app: AppState) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    val player: ExoPlayer

    var item by mutableStateOf<Item?>(null); private set
    var error by mutableStateOf<String?>(null)
    var isPlaying by mutableStateOf(false); private set
    var buffering by mutableStateOf(true); private set
    var position by mutableLongStateOf(0L); private set
    var duration by mutableLongStateOf(0L); private set
    var scrubbing by mutableStateOf(false); private set
    var scrubPos by mutableStateOf(0f); private set
    var controlsVisible by mutableStateOf(true); private set
    var panel by mutableStateOf(Panel.None); private set
    var locked by mutableStateOf(false); private set          // the screen ignores touches
    var unlockVisible by mutableStateOf(false); private set   // the "Hold to unlock" button is showing
    private var unlockJob: Job? = null
    var quality by mutableStateOf(Quality.all[0]); private set
    var episodes by mutableStateOf<List<Item>>(emptyList()); private set
    var showSkipIntro by mutableStateOf(false); private set
    var showNextUp by mutableStateOf(false); private set
    var badge by mutableStateOf(""); private set
    var finished by mutableStateOf(false); private set
    var flash by mutableIntStateOf(0); private set
    var liveChannel by mutableStateOf<LiveChannel?>(null); private set
    var channels by mutableStateOf<List<LiveChannel>>(emptyList()); private set

    var lastChannel by mutableStateOf<LiveChannel?>(null); private set
    var preview by mutableStateOf<ImageBitmap?>(null); private set
    var subtitleHits by mutableStateOf<List<SubtitleHit>>(emptyList()); private set
    var subtitleNote by mutableStateOf<String?>(null); private set
    private var tuneId = 0
    private var tuned: LiveChannel? = null
    private var flickJob: Job? = null
    private var previewWanted = -1L
    private var previewLoading = false
    private val previewCache = HashMap<Long, ImageBitmap>()
    private var seekTarget: Long? = null   // the last jump, so a stream that breaks on it can be reopened there
    private var seekAt = 0L

    // Brightness (0–1, applied to the window by the screen), phone volume, orientation, stats
    var brightness by mutableStateOf(0.5f)
    var brightnessTouched by mutableStateOf(false); private set
    var volume by mutableStateOf(0.5f); private set
    var portrait by mutableStateOf(false); private set
    var showStats by mutableStateOf(false); private set
    var stats by mutableStateOf<List<Pair<String, List<Pair<String, String>>>>>(emptyList()); private set
    var statsPulse by mutableStateOf(false); private set
    private var statsJob: Job? = null
    private var serverInfo: Map<String, String> = emptyMap()

    private val audio = context.getSystemService(AudioManager::class.java)
    private var droppedFrames = 0L
    private var bandwidth = 0L
    private var videoDecoder: String? = null
    private var tickCount = 0

    private val api: PlexServer? get() = app.api
    private var localFile: String? = null
    private var session = UUID.randomUUID().toString()
    private var isTranscode = false
    private var forceTranscode = false
    private var intro: Pair<Long, Long>? = null
    private var credits: Long? = null
    private var lastReport = 0L
    private var hideJob: Job? = null
    private var flashJob: Job? = null
    private var stopped = false
    private var liveSessionPath: String? = null
    private var liveDirectKey: String? = null
    private var triedDirect = false

    val isLive: Boolean get() = liveChannel != null

    init {
        val http = DefaultHttpDataSource.Factory()
            .setUserAgent("PlexFlix/1.0 (Android)")
            .setAllowCrossProtocolRedirects(true)
            .setDefaultRequestProperties(
                mapOf(
                    "X-Plex-Client-Identifier" to PlexHeaders.clientId,
                    "X-Plex-Product" to PlexHeaders.PRODUCT,
                    "X-Plex-Platform" to "Android",
                ),
            )
        player = ExoPlayer.Builder(context)
            .setMediaSourceFactory(DefaultMediaSourceFactory(DefaultDataSource.Factory(context, http)))
            .build()
        player.addListener(object : Player.Listener {
            override fun onIsPlayingChanged(playing: Boolean) {
                isPlaying = playing
            }

            override fun onPlaybackStateChanged(state: Int) {
                buffering = state == Player.STATE_BUFFERING
                if (state == Player.STATE_READY && !isLive) {
                    val d = player.duration
                    if (d > 0) duration = d
                }
                if (state == Player.STATE_ENDED) onEnded()
            }

            override fun onPlayerError(e: PlaybackException) {
                onError(e)
            }
        })
        player.addAnalyticsListener(object : AnalyticsListener {
            override fun onDroppedVideoFrames(eventTime: AnalyticsListener.EventTime, droppedFrames: Int, elapsedMs: Long) {
                this@PlaybackController.droppedFrames += droppedFrames
            }

            override fun onBandwidthEstimate(
                eventTime: AnalyticsListener.EventTime,
                totalLoadTimeMs: Int,
                totalBytesLoaded: Long,
                bitrateEstimate: Long,
            ) {
                bandwidth = bitrateEstimate
            }

            override fun onVideoDecoderInitialized(
                eventTime: AnalyticsListener.EventTime,
                decoderName: String,
                initializedTimestampMs: Long,
                initializationDurationMs: Long,
            ) {
                videoDecoder = decoderName
            }
        })
        volume = readVolume()
        scope.launch {
            while (isActive) {
                tick()
                delay(500)
            }
        }
    }

    private fun readVolume(): Float {
        val max = audio?.getStreamMaxVolume(AudioManager.STREAM_MUSIC) ?: 0
        if (max <= 0) return 0f
        return (audio?.getStreamVolume(AudioManager.STREAM_MUSIC) ?: 0).toFloat() / max
    }

    fun changeVolume(v: Float) {
        val max = audio?.getStreamMaxVolume(AudioManager.STREAM_MUSIC) ?: return
        volume = v.coerceIn(0f, 1f)
        audio.setStreamVolume(AudioManager.STREAM_MUSIC, Math.round(volume * max), 0)
        poke()
    }

    fun changeBrightness(v: Float) {
        brightness = v.coerceIn(0.01f, 1f)
        brightnessTouched = true
        poke()
    }

    fun togglePortrait() {
        portrait = !portrait
        poke()
    }

    /** Stats refresh on their own 1-second timer and ask the server every 3 seconds. */
    fun toggleStats() {
        showStats = !showStats
        statsJob?.cancel()
        if (showStats) {
            statsJob = scope.launch {
                var n = 0
                while (isActive) {
                    if (n % 3 == 0) {
                        api?.let { a -> serverInfo = runCatching { a.sessionInfo(session) }.getOrDefault(emptyMap()) }
                        syncBadge()
                    }
                    refreshStats()
                    n++
                    delay(1000)
                }
            }
        }
        poke()
    }

    /**
     * The server can transcode a stream that was asked to copy (or the other way round), so once it says what it is
     * doing, the badge follows it. Before this, the badge could say Direct Play while Playback info said Transcode.
     */
    private fun syncBadge() {
        if (isLocal || isLive) return
        badge = when (serverInfo["ts.videoDecision"]) {
            "transcode" -> if (quality.kbps != null) "Transcode · " + quality.label.substringBefore(" ") else "Transcode"
            "copy" -> "Direct Stream"
            else -> return
        }
    }

    private fun refreshStats() {
        val sections = mutableListOf<Pair<String, List<Pair<String, String>>>>()
        var rows = mutableListOf<Pair<String, String>>()
        fun add(k: String, v: String?) {
            if (!v.isNullOrEmpty()) rows.add(k to v)
        }
        fun section(t: String) {
            if (rows.isNotEmpty()) sections.add(t to rows)
            rows = mutableListOf()
        }
        fun mbps(bits: Double) = "%.1f Mbps".format(bits / 1_000_000.0)
        val s = serverInfo
        val i = item
        val pos = player.currentPosition

        // Playback
        add(
            "State",
            when (player.playbackState) {
                Player.STATE_BUFFERING -> "Buffering"
                Player.STATE_READY -> if (player.isPlaying) "Playing" else "Paused"
                Player.STATE_ENDED -> "Ended"
                else -> "Idle"
            },
        )
        if (isLive) add("Channel", liveChannel?.label) else add("Position", "${timeString(pos)} / ${timeString(duration)}")
        val decision = when {
            isLocal -> "Downloaded file"
            s["ts.videoDecision"] == "transcode" -> "Transcode"
            s["ts.videoDecision"] == "copy" -> "Direct Stream"
            isLive -> "Live TV"
            else -> badge
        }
        add("Decision", decision)
        if (!isLive) add("Quality", quality.label)
        add("Location", s["session.location"]?.let { if (it == "lan") "Local network" else "Remote" })
        section("Playback")

        // Video
        if (i != null) {
            val parts = mutableListOf<String>()
            i.videoCodec?.let { parts.add(it.uppercase()) }
            if (i.width != null && i.height != null) parts.add("${i.width}×${i.height}")
            else i.videoResolution?.let { parts.add(if (it.toIntOrNull() != null) "${it}p" else it.uppercase()) }
            i.videoFrameRate?.let { parts.add(it) }
            i.mediaBitrate?.takeIf { it > 0 }?.let { parts.add("%.1f Mbps".format(it / 1000.0)) }
            add("Original", parts.joinToString(" · "))
        }
        s["ts.videoCodec"]?.let { v ->
            val size = if (s["ts.width"] != null && s["ts.height"] != null) "${s["ts.width"]}×${s["ts.height"]}" else null
            add("Server sends", listOfNotNull(v.uppercase(), size).joinToString(" · "))
        }
        player.videoFormat?.let { f ->
            val fps = if (f.frameRate > 0) " @ ${"%.2f".format(f.frameRate)} fps" else ""
            if (f.width > 0) add("On screen", "${f.width}×${f.height}$fps")
            add("Codec", f.codecs ?: f.sampleMimeType)
            if (f.bitrate != Format.NO_VALUE && f.bitrate > 0) add("Bitrate", mbps(f.bitrate.toDouble()))
        }
        add("Decoder", videoDecoder)
        if (s["ts.transcodeHwDecoding"] != null || s["ts.transcodeHwEncoding"] != null) {
            add(
                "Hardware",
                "decode ${s["ts.transcodeHwDecodingTitle"] ?: s["ts.transcodeHwDecoding"] ?: "no"} · " +
                    "encode ${s["ts.transcodeHwEncodingTitle"] ?: s["ts.transcodeHwEncoding"] ?: "no"}",
            )
        }
        section("Video")

        // Audio
        if (i != null) add("Original", listOfNotNull(i.audioCodec?.uppercase(), i.audioChannels?.let { "$it ch" }).joinToString(" · "))
        s["ts.audioCodec"]?.let { a ->
            add(
                "Server sends",
                listOfNotNull(a.uppercase(), s["ts.audioChannels"]?.let { "$it ch" }, s["ts.audioDecision"]?.let { if (it == "copy") "copied" else it })
                    .joinToString(" · "),
            )
        }
        player.audioFormat?.let { f ->
            val ch = if (f.channelCount != Format.NO_VALUE) " · ${f.channelCount} ch" else ""
            val hz = if (f.sampleRate != Format.NO_VALUE) " · ${f.sampleRate / 1000.0} kHz" else ""
            add("Playing", (f.codecs ?: f.sampleMimeType ?: "") + ch + hz)
        }
        add("Subtitles", subtitleStreams.firstOrNull { it.selected }?.label ?: "Off")
        section("Audio & subtitles")

        // Transcoder
        s["ts.speed"]?.toDoubleOrNull()?.let { sp ->
            val throttled = s["ts.throttled"] == "1" || s["ts.throttled"] == "true"
            add("Speed", "%.1f×".format(sp) + if (throttled) " (throttled: far enough ahead)" else "")
        }
        s["ts.progress"]?.toDoubleOrNull()?.let { add("Converted", "%.0f%%".format(it)) }
        add("Container", s["ts.container"]?.uppercase())
        section("Transcoder")

        // Network
        api?.let {
            add("Server", it.conn.name)
            add("Address", android.net.Uri.parse(it.conn.baseUrl).host)
        }
        s["session.bandwidth"]?.toDoubleOrNull()?.let { add("Bandwidth", mbps(it * 1000)) }
        if (bandwidth > 0) add("Download speed", mbps(bandwidth.toDouble()))
        add("Buffer ahead", "%.1f s".format(maxOf(player.totalBufferedDuration, 0L) / 1000.0))
        add("Dropped frames", droppedFrames.toString())
        add("Session", session.take(8))
        section("Network")

        stats = sections
        statsPulse = !statsPulse
    }

    // ---------- Text ----------

    val title: String get() = liveChannel?.label ?: item?.displayTitle ?: ""

    val subtitle: String?
        get() {
            liveChannel?.let { ch -> return ch.airing()?.let { "${it.title} · ${it.timeRange}" } }
            val i = item ?: return null
            return if (i.type == "episode") "${i.episodeLabel} · ${i.title}" else i.year?.toString()
        }

    val audioStreams: List<Stream> get() = item?.streams?.filter { it.type == 2 } ?: emptyList()
    val subtitleStreams: List<Stream> get() = item?.streams?.filter { it.type == 3 } ?: emptyList()
    val selectedSubtitle: Int get() = subtitleStreams.firstOrNull { it.selected }?.id ?: 0
    val selectedAudio: Int? get() = audioStreams.firstOrNull { it.selected }?.id ?: audioStreams.firstOrNull()?.id
    val isLocal: Boolean get() = localFile != null

    val seasonEpisodes: List<Item>
        get() {
            val s = item?.parentIndex ?: return episodes
            return episodes.filter { it.parentIndex == s }
        }

    val nextEpisode: Item?
        get() {
            val i = item ?: return null
            val idx = episodes.indexOfFirst { it.ratingKey == i.ratingKey }
            return if (idx >= 0 && idx + 1 < episodes.size) episodes[idx + 1] else null
        }

    // ---------- Loading ----------

    fun start(req: PlayRequest) {
        if (item != null || liveChannel != null || stopped) return
        localFile = req.localFile
        scope.launch {
            val live = req.live
            if (live != null) {
                channels = req.channels
                tune(live)
            } else if (req.item != null) {
                load(req.item, if (req.fromStart) 0L else null)
            }
        }
    }

    private suspend fun load(base: Item, resumeAt: Long?) {
        endSession()
        error = null
        buffering = true
        preview = null
        previewCache.clear()
        previewWanted = -1
        subtitleHits = emptyList()
        subtitleNote = null
        seekTarget = null
        showSkipIntro = false
        showNextUp = false
        intro = null
        credits = null
        var full = base
        val a = api
        if (localFile == null && a != null) {
            runCatching { a.metadata(base.ratingKey, markers = true) }.getOrNull()?.let { full = it }
        }
        item = full
        duration = full.duration ?: 0L
        for (m in full.markers) {
            if (m.type == "intro") intro = m.start to m.end
            if (m.type == "credits" && credits == null) credits = m.start
        }
        val show = full.grandparentRatingKey
        if (full.type == "episode" && show != null && a != null && episodes.firstOrNull()?.grandparentRatingKey != show) {
            episodes = runCatching { a.allLeaves(show) }.getOrDefault(emptyList())
        }
        var start = resumeAt ?: (full.viewOffset ?: 0L)
        if (duration > 0 && start > duration * 0.95) start = 0L
        startStream(start)
    }

    private fun startStream(start: Long) {
        val i = item ?: return
        session = UUID.randomUUID().toString()
        val lf = localFile
        val url: String
        if (lf != null) {
            url = lf
            isTranscode = false
            badge = "Downloaded"
        } else {
            val s = api?.streamUrl(i, session, forceTranscode, quality.kbps, quality.resolution)
            if (s == null) {
                error = "This item can't be played."
                return
            }
            url = s.first
            isTranscode = s.second
            badge = when {
                !s.second -> "Direct Play"
                quality.kbps == null -> "Direct Stream"
                else -> "Transcode · " + quality.label.substringBefore(" ")
            }
        }
        playUrl(url, start)
        // A few seconds in, ask the server what it actually decided so the badge is right without opening Playback info.
        if (isTranscode) {
            val started = session
            scope.launch {
                delay(4000)
                if (started != session) return@launch
                val a = api ?: return@launch
                runCatching { a.sessionInfo(started) }.getOrNull()?.let { serverInfo = it }
                syncBadge()
            }
        }
    }

    private fun playUrl(url: String, start: Long) {
        val mi = MediaItem.Builder().setUri(url).apply {
            if (url.contains(".m3u8")) setMimeType(MimeTypes.APPLICATION_M3U8)
        }.build()
        player.setMediaItem(mi, start)
        player.prepare()
        player.playWhenReady = true
        if (start != C.TIME_UNSET) position = start
    }

    // ---------- Live TV ----------

    fun tune(ch: LiveChannel, retry: Boolean = true) {
        panel = Panel.None
        flickJob?.cancel()
        val id = ++tuneId
        tuned?.let { if (it.id != ch.id) lastChannel = it }
        tuned = ch
        liveChannel = ch
        error = null
        buffering = true
        badge = "LIVE"
        scope.launch {
            endLiveSession()
            if (id != tuneId || stopped) return@launch
            triedDirect = false
            session = UUID.randomUUID().toString()
            val s = session
            val a = api
            if (a == null) {
                error = "Not connected to a server."
                return@launch
            }
            try {
                // On the app's scope, so a tuner that answers after leaving the channel is still let go.
                val reply = app.scope.async {
                    val r = a.tune(ch, s)
                    if (stopped || id != tuneId) {
                        a.endLive(r.first, s)
                        null
                    } else {
                        r
                    }
                }
                val (path, part) = reply.await() ?: return@launch
                if (stopped || id != tuneId) {
                    app.scope.launch { a.endLive(path, s) }
                    return@launch
                }
                liveSessionPath = path
                liveDirectKey = part
                isTranscode = true
                playUrl(a.liveStreamUrl(path, s), C.TIME_UNSET)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (id != tuneId) return@launch
                if (retry && e.message?.startsWith("All tuners are busy") == true) {
                    // The server may still be letting go of the last channel.
                    delay(2500)
                    if (id == tuneId && !stopped) tune(ch, retry = false)
                    return@launch
                }
                error = e.message ?: "Plex couldn't tune that channel."
                buffering = false
            }
            poke()
        }
    }

    /** Moves up or down the channel list. The name changes at once; the tuner follows when the flicking stops. */
    fun flick(step: Int) {
        if (!isLive) return
        val next = neighbourChannel(liveChannel?.id, channels, app.favouriteChannels, step) ?: return
        tuneId++   // a channel still being tuned is no longer wanted
        liveChannel = next
        error = null
        buffering = true
        player.pause()
        poke()
        flickJob?.cancel()
        flickJob = scope.launch {
            delay(700)
            scope.launch { tune(next) }   // separate, because tuning cancels this waiting job
        }
    }

    fun tuneLast() {
        lastChannel?.let { tune(it) }
    }

    /** Reloads the guide, which may be from hours ago. */
    private fun refreshChannels() {
        val a = api ?: return
        scope.launch {
            val fresh = runCatching { a.liveChannels() }.getOrNull()
            if (fresh.isNullOrEmpty()) return@launch
            channels = fresh
            fresh.firstOrNull { it.id == liveChannel?.id }?.let { liveChannel = it }
        }
    }

    private suspend fun endLiveSession() {
        val path = liveSessionPath ?: return
        val a = api ?: return
        liveSessionPath = null
        player.stop()
        runCatching { a.endLive(path, session) }
    }

    // ---------- Ticking & errors ----------

    private fun tick() {
        if (stopped) return
        tickCount++
        val v = readVolume()
        if (kotlin.math.abs(v - volume) > 0.01f) volume = v
        val pos = player.currentPosition
        val now = System.currentTimeMillis()
        if (isLive) {
            val path = liveSessionPath
            val a = api
            if (now - lastReport > 10_000 && path != null && a != null) {
                lastReport = now
                val s = session
                val state = if (isPlaying) "playing" else "paused"
                app.scope.launch { runCatching { a.liveTimeline(path, s, state, pos) } }
            }
            return
        }
        if (!scrubbing) position = pos
        intro?.let { (s, e) ->
            val show = pos >= s && pos < e - 1000
            if (show != showSkipIntro) showSkipIntro = show
        }
        val nearEnd = credits?.let { pos >= it } ?: (duration > 60_000 && pos > duration - 30_000)
        val up = nearEnd && nextEpisode != null
        if (up != showNextUp) showNextUp = up
        if (now - lastReport > 10_000) {
            lastReport = now
            report(if (isPlaying) "playing" else "paused")
        }
    }

    private fun onError(e: PlaybackException) {
        val key = liveDirectKey
        val a = api
        if (isLive && !triedDirect && key != null && a != null) {
            triedDirect = true
            isTranscode = false
            playUrl(a.url(key, token = true), C.TIME_UNSET)
            return
        }
        // A jump broke the stream: open a fresh one at the chosen time, once.
        val target = seekTarget
        if (!isLive && !isLocal && target != null && System.currentTimeMillis() - seekAt < 30_000) {
            seekTarget = null
            if (isTranscode && a != null) {
                val s = session
                app.scope.launch { runCatching { a.stopTranscode(s) } }
            }
            startStream(target)
            return
        }
        error = "Playback failed (${e.errorCodeName})."
        buffering = false
    }

    private fun onEnded() {
        when {
            isLive -> finished = true
            nextEpisode != null -> playNext()
            else -> finished = true
        }
    }

    // ---------- Controls ----------

    fun togglePlay() {
        if (player.isPlaying) player.pause() else player.play()
        poke()
    }

    fun seekBy(deltaMs: Long) {
        val upper = if (duration > 0) duration else Long.MAX_VALUE
        val t = (player.currentPosition + deltaMs).coerceIn(0L, upper)
        jump(t)
        position = t
        flash = if (deltaMs < 0) -1 else 1
        flashJob?.cancel()
        flashJob = scope.launch {
            delay(600)
            flash = 0
        }
        poke()
    }

    private fun jump(t: Long) {
        seekTarget = t
        seekAt = System.currentTimeMillis()
        player.seekTo(t)
    }

    /** One request at a time, always for the newest position, so fast dragging doesn't queue up old pictures. */
    private fun updatePreview() {
        val a = api ?: return
        val i = item ?: return
        val ms = scrubPos.toLong() / 5000 * 5000   // pictures are a few seconds apart anyway
        if (i.partIndexes == null || localFile != null || ms == previewWanted) return
        previewWanted = ms
        previewCache[ms]?.let {
            preview = it
            return
        }
        if (previewLoading) return
        val u = a.previewUrl(i, ms) ?: return
        previewLoading = true
        scope.launch {
            val image = withContext(Dispatchers.IO) {
                runCatching {
                    Http.quick.newCall(okhttp3.Request.Builder().url(u).build()).execute().use { r ->
                        val bytes = if (r.isSuccessful) r.body?.bytes() else null
                        bytes?.let { android.graphics.BitmapFactory.decodeByteArray(it, 0, it.size) }?.asImageBitmap()
                    }
                }.getOrNull()
            }
            previewLoading = false
            if (image == null || item?.ratingKey != i.ratingKey) return@launch
            if (previewCache.size > 60) previewCache.clear()
            previewCache[ms] = image
            preview = image
            if (previewWanted != ms && scrubbing) {
                previewWanted = -1
                updatePreview()
            }
        }
    }

    fun onScrub(v: Float) {
        scrubbing = true
        scrubPos = v
        updatePreview()
        poke()
    }

    fun onScrubEnd() {
        jump(scrubPos.toLong())
        position = scrubPos.toLong()
        scrubbing = false
        poke()
    }

    fun skipIntro() {
        val (_, end) = intro ?: return
        jump(end)
        showSkipIntro = false
    }

    fun toggleControls() {
        if (controlsVisible) hideControls() else poke()
    }

    fun hideControls() {
        hideJob?.cancel()
        controlsVisible = false
    }

    // ---------- Screen lock ----------

    fun lock() {
        locked = true
        app.playerLocked = true
        panel = Panel.None
        hideControls()
        showUnlock()
    }

    fun unlock() {
        if (!locked) return
        locked = false
        app.playerLocked = false
        unlockJob?.cancel()
        unlockVisible = false
        poke()
    }

    /** Shows the unlock button, and hides it again after 3 seconds unless a finger is holding it. */
    fun showUnlock(holding: Boolean = false) {
        unlockJob?.cancel()
        unlockVisible = true
        if (holding) return
        unlockJob = scope.launch {
            delay(3000)
            unlockVisible = false
        }
    }

    fun open(p: Panel) {
        panel = p
        if (p == Panel.Channels) refreshChannels()
        poke()
    }

    fun closePanel() {
        panel = Panel.None
        poke()
    }

    /** Shows the controls and restarts the 4-second auto-hide timer. */
    fun poke() {
        if (locked) return
        controlsVisible = true
        hideJob?.cancel()
        hideJob = scope.launch {
            delay(4000)
            if (player.isPlaying && !scrubbing && panel == Panel.None) controlsVisible = false
        }
    }

    // ---------- Tracks, quality, episodes ----------

    fun selectAudio(id: Int) = changeStreams(audio = id, subtitle = null)

    fun selectSubtitle(id: Int) = changeStreams(audio = null, subtitle = id)

    fun searchSubtitles() {
        val a = api ?: return
        val i = item ?: return
        if (localFile != null) return
        subtitleHits = emptyList()
        subtitleNote = "Searching…"
        scope.launch {
            try {
                val hits = a.findSubtitles(i.ratingKey, Locale.getDefault().language.ifEmpty { "en" })
                if (item?.ratingKey != i.ratingKey) return@launch
                subtitleHits = hits.take(20)
                subtitleNote = if (hits.isEmpty()) "No subtitles were found online for this title." else null
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                subtitleNote = "Couldn't search: ${e.message} Only the server's owner can add subtitles."
            }
        }
    }

    /** Asks the server to fetch a subtitle, waits for it to appear, then turns it on. */
    fun addSubtitle(hit: SubtitleHit) {
        val a = api ?: return
        val i = item ?: return
        val before = subtitleStreams.map { it.id }.toSet()
        subtitleHits = emptyList()
        subtitleNote = "Adding…"
        scope.launch {
            try {
                a.addSubtitle(i.ratingKey, hit)
                repeat(10) {
                    delay(2000)
                    if (item?.ratingKey != i.ratingKey) return@launch
                    val fresh = runCatching { a.metadata(i.ratingKey, markers = true) }.getOrNull()
                    val new = fresh?.streams?.firstOrNull { it.type == 3 && it.id !in before }
                    if (new != null) {
                        subtitleNote = null
                        selectSubtitle(new.id)
                        return@launch
                    }
                }
                subtitleNote = "The server hasn't added that subtitle yet. Try again in a minute, or pick another."
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                subtitleNote = e.message
            }
        }
    }

    private fun changeStreams(audio: Int?, subtitle: Int?) {
        val a = api ?: return
        val i = item ?: return
        val part = i.partId ?: return
        if (localFile != null) return
        val at = player.currentPosition
        scope.launch {
            try {
                a.setStreams(part, audio, subtitle)
                runCatching { a.metadata(i.ratingKey, markers = true) }.getOrNull()?.let { item = it }
                if (audio != null) forceTranscode = true
                endSession()
                startStream(at)
            } catch (e: Exception) {
                error = e.message
            }
            closePanel()
        }
    }

    fun chooseQuality(q: Quality) {
        if (q == quality || localFile != null) {
            closePanel()
            return
        }
        quality = q
        val at = player.currentPosition
        scope.launch {
            endSession()
            startStream(at)
            closePanel()
        }
    }

    fun playEpisode(ep: Item) {
        panel = Panel.None
        localFile = app.downloads.localPath(ep.ratingKey)
        forceTranscode = false
        scope.launch { load(ep, null) }
    }

    fun playNext() {
        nextEpisode?.let { playEpisode(it) }
    }

    // ---------- Reporting ----------

    private fun report(state: String) {
        val a = api ?: return
        val i = item ?: return
        val pos = player.currentPosition
        if (pos <= 0) return
        val d = duration
        app.scope.launch { runCatching { a.timeline(i.ratingKey, state, pos, d) } }
    }

    /** Reports the end of the current item and frees the server's transcoder. */
    private fun endSession() {
        val i = item ?: return
        if (player.currentMediaItem == null) return
        report("stopped")
        val a = api
        if (a != null) {
            val pos = player.currentPosition
            if (duration > 0 && pos.toFloat() / duration > 0.9f) {
                app.scope.launch { runCatching { a.setWatched(i.ratingKey, true) } }
            }
            if (isTranscode) {
                val s = session
                app.scope.launch { runCatching { a.stopTranscode(s) } }
            }
        }
        player.stop()
    }

    fun stop() {
        if (stopped) return
        endSession()
        val path = liveSessionPath
        val a = api
        if (path != null && a != null) {
            val s = session
            liveSessionPath = null
            app.scope.launch { a.endLive(path, s) }
        }
        stopped = true
        app.playerLocked = false
        hideJob?.cancel()
        statsJob?.cancel()
        scope.cancel()
        player.release()
    }
}

// ---------- Screen ----------

@OptIn(UnstableApi::class)
@Composable
fun PlayerScreen(req: PlayRequest, app: AppState, onClose: () -> Unit) {
    val context = LocalContext.current
    val ctl = remember(req.id) { PlaybackController(context, app) }

    LaunchedEffect(req.id) {
        ctl.start(req)
        ctl.poke()
    }

    val activity = remember { context.findActivity() }

    DisposableEffect(req.id) {
        val window = activity?.window
        val oldOrientation = activity?.requestedOrientation
        if (!app.isTv) activity?.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
        window?.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        // Start the brightness slider where the screen is now.
        val wb = window?.attributes?.screenBrightness ?: -1f
        ctl.brightness = if (wb >= 0f) wb else runCatching {
            Settings.System.getInt(context.contentResolver, Settings.System.SCREEN_BRIGHTNESS) / 255f
        }.getOrDefault(0.5f)
        // Leaving the app while watching shrinks the video to a mini player.
        if (!app.isTv) runCatching { activity?.setPictureInPictureParams(pipParams(autoEnter = true)) }
        val insets = window?.let { WindowCompat.getInsetsController(it, it.decorView) }
        insets?.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        insets?.hide(WindowInsetsCompat.Type.systemBars())
        onDispose {
            if (!app.isTv) runCatching { activity?.setPictureInPictureParams(pipParams(autoEnter = false)) }
            window?.attributes = window?.attributes?.apply { screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE }
            ctl.stop()
            insets?.show(WindowInsetsCompat.Type.systemBars())
            window?.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            activity?.requestedOrientation = oldOrientation ?: ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
            app.playbackEnded()
        }
    }

    LaunchedEffect(ctl.brightness, ctl.brightnessTouched) {
        if (ctl.brightnessTouched) {
            val w = activity?.window ?: return@LaunchedEffect
            w.attributes = w.attributes.apply { screenBrightness = ctl.brightness }
        }
    }

    LaunchedEffect(ctl.portrait) {
        if (!app.isTv) {
            activity?.requestedOrientation = if (ctl.portrait) {
                ActivityInfo.SCREEN_ORIENTATION_SENSOR_PORTRAIT
            } else {
                ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
            }
        }
    }

    BackHandler {
        when {
            ctl.locked -> ctl.showUnlock()
            ctl.panel != Panel.None -> ctl.closePanel()
            app.isTv && ctl.controlsVisible -> ctl.hideControls()
            else -> onClose()
        }
    }

    // TV remote: with the controls hidden, the D-pad drives playback directly.
    val rootFocus = remember { FocusRequester() }
    val playFocus = remember { FocusRequester() }
    LaunchedEffect(ctl.controlsVisible, ctl.panel) {
        if (!app.isTv) return@LaunchedEffect
        delay(80)
        runCatching {
            if (ctl.controlsVisible && ctl.panel == Panel.None) playFocus.requestFocus() else if (ctl.panel == Panel.None) rootFocus.requestFocus()
        }
    }

    val inPip = app.inPip

    LaunchedEffect(ctl.finished) { if (ctl.finished) onClose() }
    LaunchedEffect(ctl.error) { if (ctl.error != null) ctl.unlock() }   // so the message can be closed

    Box(
        Modifier
            .fillMaxSize()
            .background(Color.Black)
            .focusRequester(rootFocus)
            .onPreviewKeyEvent { e ->
                if (e.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                when (e.key) {
                    Key.ChannelUp -> { ctl.flick(1); ctl.isLive }
                    Key.ChannelDown -> { ctl.flick(-1); ctl.isLive }
                    Key.MediaPlayPause, Key.MediaPlay, Key.MediaPause -> { ctl.togglePlay(); true }
                    Key.MediaFastForward -> { if (!ctl.isLive) ctl.seekBy(10_000); true }
                    Key.MediaRewind -> { if (!ctl.isLive) ctl.seekBy(-10_000); true }
                    else -> if (ctl.locked) {
                        false
                    } else if (!ctl.controlsVisible && ctl.panel == Panel.None) {
                        when (e.key) {
                            Key.DirectionCenter, Key.Enter, Key.NumPadEnter -> { ctl.togglePlay(); true }
                            Key.DirectionLeft -> { if (!ctl.isLive) ctl.seekBy(-10_000) else ctl.poke(); true }
                            Key.DirectionRight -> { if (!ctl.isLive) ctl.seekBy(10_000) else ctl.poke(); true }
                            Key.DirectionUp, Key.DirectionDown -> { ctl.poke(); true }
                            else -> false
                        }
                    } else {
                        ctl.poke()
                        false
                    }
                }
            }
            .focusable()
            // Watches from above without taking touches away from the controls: two fingers zoom,
            // and on live TV a sideways swipe changes the channel.
            .pointerInput(ctl) {
                awaitEachGesture {
                    val first = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
                    val wasLocked = ctl.locked
                    var zoom = 1f
                    var fingers = 1
                    var end = first.position
                    do {
                        val e = awaitPointerEvent(PointerEventPass.Initial)
                        fingers = maxOf(fingers, e.changes.count { it.pressed })
                        zoom *= e.calculateZoom()
                        e.changes.firstOrNull { it.id == first.id }?.let { end = it.position }
                    } while (e.changes.any { it.pressed })
                    if (wasLocked || ctl.locked || ctl.panel != Panel.None || app.inPip) return@awaitEachGesture
                    val move = end - first.position
                    if (fingers > 1) {
                        if (zoom > 1.12f) app.setZoom(true) else if (zoom < 0.88f) app.setZoom(false)
                    } else if (ctl.isLive && kotlin.math.abs(move.x) > 70.dp.toPx() && kotlin.math.abs(move.x) > kotlin.math.abs(move.y) * 1.5f) {
                        ctl.flick(if (move.x < 0) 1 else -1)
                    }
                }
            },
    ) {
        AndroidView(
            factory = { c ->
                PlayerView(c).apply {
                    player = ctl.player
                    useController = false
                    resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
                    setShutterBackgroundColor(android.graphics.Color.BLACK)
                    setKeepContentOnPlayerReset(true)
                }
            },
            update = {
                it.resizeMode = if (app.zoomToFill && !app.inPip) AspectRatioFrameLayout.RESIZE_MODE_ZOOM else AspectRatioFrameLayout.RESIZE_MODE_FIT
            },
            modifier = Modifier.fillMaxSize(),
        )

        // Tap to show/hide, double-tap a side to skip 10 s.
        Row(Modifier.fillMaxSize()) {
            for (delta in listOf(-10_000L, 10_000L)) {
                Box(
                    Modifier
                        .weight(1f)
                        .fillMaxHeight()
                        .pointerInput(ctl.isLive) {
                            detectTapGestures(
                                onTap = { ctl.toggleControls() },
                                onDoubleTap = { if (!ctl.isLive) ctl.seekBy(delta) },
                            )
                        },
                )
            }
        }

        if (inPip) return@Box

        if (ctl.flash != 0) {
            Icon(
                if (ctl.flash < 0) Icons.Filled.Replay10 else Icons.Filled.Forward10, null,
                tint = Color.White,
                modifier = Modifier
                    .align(if (ctl.flash < 0) Alignment.CenterStart else Alignment.CenterEnd)
                    .padding(horizontal = 80.dp)
                    .size(80.dp)
                    .background(Color.Black.copy(alpha = 0.5f), CircleShape)
                    .padding(18.dp),
            )
        }

        if (ctl.buffering && ctl.error == null) {
            CircularProgressIndicator(Modifier.align(Alignment.Center), color = Color.White)
        }

        AnimatedVisibility(
            visible = ctl.controlsVisible && ctl.panel == Panel.None,
            enter = fadeIn(),
            exit = fadeOut(),
        ) {
            Controls(ctl, app, playFocus, onClose) { activity?.let { enterMiniPlayer(it) } }
        }

        if (!ctl.locked) ActionPills(ctl, Modifier.align(Alignment.BottomEnd))

        if (ctl.showStats && ctl.panel == Panel.None) StatsOverlay(ctl, Modifier.align(Alignment.TopStart))

        if (ctl.panel != Panel.None) SidePanel(app, ctl)

        if (ctl.locked) LockOverlay(ctl)

        ctl.error?.let { e ->
            Column(
                Modifier
                    .align(Alignment.Center)
                    .widthIn(max = 420.dp)
                    .clip(RoundedCornerShape(12.dp))
                    .background(Color.Black.copy(alpha = 0.85f))
                    .padding(28.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                Text(e, color = Color.White, textAlign = TextAlign.Center)
                OutlinedButton(onClick = onClose) { Text("Close") }
            }
        }
    }
}

/** Plex-style playback info: a scrolling panel that always fits on screen and refreshes every second. */
@Composable
private fun StatsOverlay(ctl: PlaybackController, modifier: Modifier) {
    androidx.compose.foundation.layout.BoxWithConstraints(modifier.safeDrawingPadding()) {
        val panelWidth = minOf(340.dp, maxWidth - 24.dp)
        val panelHeight = maxOf(maxHeight - 76.dp, 120.dp)
        Column(
            Modifier
                .padding(start = 12.dp, top = 64.dp)
                .width(panelWidth)
                .heightIn(max = panelHeight)
                .clip(RoundedCornerShape(12.dp))
                .background(Color(0xF00C0C0C))
                .border(1.dp, Color.White.copy(alpha = 0.12f), RoundedCornerShape(12.dp))
                .padding(horizontal = 12.dp, vertical = 6.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(
                    Modifier
                        .size(7.dp)
                        .clip(CircleShape)
                        .background(Color(0xFF2ECC71).copy(alpha = if (ctl.statsPulse) 1f else 0.35f)),
                )
                Text("Playback info", color = Color.White, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                Text("live · every second", color = Color(0xFFA3A3A3), fontSize = 11.sp, modifier = Modifier.weight(1f))
                Icon(
                    Icons.Filled.Close, "Hide playback info", tint = Color.White,
                    modifier = Modifier
                        .size(32.dp)
                        .tvFocus()
                        .clickable { ctl.toggleStats() }
                        .padding(7.dp),
                )
            }
            Column(
                Modifier.verticalScroll(androidx.compose.foundation.rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                ctl.stats.forEach { (title, rows) ->
                    Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        Text(title.uppercase(), color = Color(0xFFFF6B6B), fontWeight = FontWeight.Bold, fontSize = 10.sp, letterSpacing = 1.sp)
                        rows.forEach { (k, v) ->
                            Row {
                                Text(k, color = Color(0xFFA6A6A6), fontSize = 11.sp, fontFamily = FontFamily.Monospace, modifier = Modifier.width(96.dp))
                                Text(v, color = Color.White, fontSize = 11.sp, fontFamily = FontFamily.Monospace)
                            }
                        }
                    }
                }
                Spacer(Modifier.height(8.dp))
            }
        }
    }
}

private const val HOLD_TO_UNLOCK_MS = 800

/** Covers the whole player while it is locked, so touches reach nothing underneath. Holding the button unlocks it. */
@Composable
private fun LockOverlay(ctl: PlaybackController) {
    var holding by remember { mutableStateOf(false) }
    val progress by animateFloatAsState(
        if (holding) 1f else 0f,
        tween(if (holding) HOLD_TO_UNLOCK_MS else 150, easing = LinearEasing),
        label = "unlock",
    )
    Box(
        Modifier
            .fillMaxSize()
            .semantics {
                contentDescription = "Screen locked"
                onClick("Unlock") {
                    ctl.unlock()
                    true
                }
            }
            .pointerInput(ctl) {
                awaitEachGesture {
                    awaitFirstDown(requireUnconsumed = false)
                    if (!holding) ctl.showUnlock()
                }
            },
    ) {
        AnimatedVisibility(
            visible = ctl.unlockVisible,
            enter = fadeIn(),
            exit = fadeOut(),
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .safeDrawingPadding()
                .padding(bottom = 32.dp),
        ) {
            Column(
                Modifier
                    .semantics { role = Role.Button }
                    .pointerInput(ctl) {
                        awaitEachGesture {
                            val down = awaitFirstDown(requireUnconsumed = false)
                            down.consume()
                            holding = true
                            ctl.showUnlock(holding = true)
                            // Null when the time runs out with the finger still on the button.
                            val letGo = withTimeoutOrNull(HOLD_TO_UNLOCK_MS.toLong()) {
                                var on = true
                                while (on) {
                                    val c = awaitPointerEvent().changes.firstOrNull { it.id == down.id }
                                    on = c != null && c.pressed &&
                                        c.position.x in 0f..size.width.toFloat() && c.position.y in 0f..size.height.toFloat()
                                }
                                true
                            }
                            holding = false
                            if (letGo == null) ctl.unlock() else ctl.showUnlock()
                        }
                    }
                    .padding(12.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Box(
                    Modifier
                        .size(64.dp)
                        .background(Color.Black.copy(alpha = 0.6f), CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    CircularProgressIndicator(
                        progress = { progress },
                        modifier = Modifier.fillMaxSize(),
                        color = Color.White,
                        trackColor = Color.White.copy(alpha = 0.25f),
                    )
                    Icon(Icons.Filled.Lock, null, tint = Color.White, modifier = Modifier.size(26.dp))
                }
                Text(
                    "Hold to unlock", color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 13.sp,
                    modifier = Modifier
                        .background(Color.Black.copy(alpha = 0.6f), RoundedCornerShape(6.dp))
                        .padding(horizontal = 10.dp, vertical = 4.dp),
                )
            }
        }
    }
}

/**
 * Netflix-style vertical level for brightness and volume: drag up or down on it. It moves from where it is rather than
 * jumping to the finger, and only after a deliberate drag, so a tap or a brush against it changes nothing.
 */
@Composable
private fun VerticalLevel(value: Float, icon: ImageVector, label: String, onChange: (Float) -> Unit) {
    val change by rememberUpdatedState(onChange)
    val current by rememberUpdatedState(value)
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Box(
            Modifier
                .width(44.dp)
                .height(150.dp)
                .pointerInput(Unit) {
                    val ignore = 12.dp.toPx()
                    var from = 0f
                    var moved = 0f
                    detectVerticalDragGestures(
                        onDragStart = {
                            from = current
                            moved = 0f
                        },
                    ) { c, dy ->
                        c.consume()
                        moved += dy
                        val past = if (moved > 0) maxOf(moved - ignore, 0f) else minOf(moved + ignore, 0f)
                        if (past != 0f) change(from - past / size.height)
                    }
                },
            contentAlignment = Alignment.BottomCenter,
        ) {
            Box(
                Modifier
                    .width(5.dp)
                    .fillMaxHeight()
                    .clip(RoundedCornerShape(3.dp))
                    .background(Color.White.copy(alpha = 0.25f)),
            )
            Box(
                Modifier
                    .width(5.dp)
                    .fillMaxHeight(value.coerceIn(0.03f, 1f))
                    .clip(RoundedCornerShape(3.dp))
                    .background(Color.White),
            )
        }
        Icon(icon, label, tint = Color.White, modifier = Modifier.size(20.dp))
    }
}

@Composable
private fun Controls(
    ctl: PlaybackController,
    app: AppState,
    playFocus: FocusRequester,
    onClose: () -> Unit,
    onMiniPlayer: () -> Unit,
) {
    Box(
        Modifier
            .fillMaxSize()
            .background(Color.Black.copy(alpha = 0.45f))
            .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) { ctl.hideControls() },
    ) {
        if (!app.isTv && !ctl.showStats && app.levelBars) {
            Row(
                Modifier
                    .fillMaxSize()
                    .safeDrawingPadding()
                    .padding(horizontal = 28.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                VerticalLevel(ctl.brightness, Icons.Filled.BrightnessHigh, "Brightness") { ctl.changeBrightness(it) }
                Spacer(Modifier.weight(1f))
                VerticalLevel(ctl.volume, Icons.AutoMirrored.Filled.VolumeUp, "Volume") { ctl.changeVolume(it) }
            }
        }
        Column(
            Modifier
                .fillMaxSize()
                .safeDrawingPadding()
                .padding(horizontal = 20.dp, vertical = 8.dp),
        ) {
            // Top bar
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                IconButton(onClick = onClose) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Close player", tint = Color.White) }
                Column(Modifier.weight(1f)) {
                    Text(ctl.title, color = Color.White, fontWeight = FontWeight.Bold, fontSize = 16.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    ctl.subtitle?.let { Text(it, color = Color(0xFFCCCCCC), fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis) }
                }
                if (ctl.isLive) {
                    Text(
                        "LIVE", color = Color.White, fontWeight = FontWeight.Black, fontSize = 12.sp,
                        modifier = Modifier
                            .background(Color(0xFFE50914), RoundedCornerShape(4.dp))
                            .padding(horizontal = 8.dp, vertical = 3.dp),
                    )
                } else if (ctl.badge.isNotEmpty()) {
                    val tone = badgeTone(ctl.badge)
                    Text(
                        ctl.badge, color = tone, fontWeight = FontWeight.Bold, fontSize = 12.sp,
                        modifier = Modifier
                            .border(1.5.dp, tone, RoundedCornerShape(6.dp))
                            .padding(horizontal = 10.dp, vertical = 4.dp),
                    )
                }
                IconButton(onClick = { ctl.toggleStats() }) { Icon(Icons.Filled.Info, "Stats for nerds", tint = Color.White) }
                if (!app.isTv) {
                    if (!ctl.portrait) LockButton(ctl)
                    IconButton(onClick = { ctl.togglePortrait() }) {
                        Icon(Icons.Filled.ScreenRotation, if (ctl.portrait) "Watch in landscape" else "Watch in portrait", tint = Color.White)
                    }
                    IconButton(onClick = onMiniPlayer) { Icon(Icons.Filled.PictureInPictureAlt, "Mini player", tint = Color.White) }
                }
            }
            // The top bar is full in portrait, so the lock goes just below it.
            if (!app.isTv && ctl.portrait) Box(Modifier.align(Alignment.End)) { LockButton(ctl) }

            Spacer(Modifier.weight(1f))

            // Centre
            Row(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(56.dp, Alignment.CenterHorizontally),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                if (!ctl.isLive) {
                    IconButton(onClick = { ctl.seekBy(-10_000) }, Modifier.size(56.dp)) {
                        Icon(Icons.Filled.Replay10, "Back 10 seconds", tint = Color.White, modifier = Modifier.size(36.dp))
                    }
                } else if (ctl.channels.size > 1) {
                    ChannelStep("CH −", "Previous channel") { ctl.flick(-1) }
                }
                IconButton(
                    onClick = { ctl.togglePlay() },
                    modifier = Modifier
                        .focusRequester(playFocus)
                        .size(76.dp)
                        .background(Color.White.copy(alpha = 0.15f), CircleShape)
                        .border(1.dp, Color.White.copy(alpha = 0.24f), CircleShape),
                ) {
                    Icon(
                        if (ctl.isPlaying) Icons.Filled.Pause else Icons.Filled.PlayArrow,
                        if (ctl.isPlaying) "Pause" else "Play", tint = Color.White, modifier = Modifier.size(44.dp),
                    )
                }
                if (!ctl.isLive) {
                    IconButton(onClick = { ctl.seekBy(10_000) }, Modifier.size(56.dp)) {
                        Icon(Icons.Filled.Forward10, "Forward 10 seconds", tint = Color.White, modifier = Modifier.size(36.dp))
                    }
                } else if (ctl.channels.size > 1) {
                    ChannelStep("CH +", "Next channel") { ctl.flick(1) }
                }
            }

            Spacer(Modifier.weight(1f))

            if (ctl.isLive) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    ctl.liveChannel?.airing()?.let { ProgressLine(it.progress(), Modifier.widthIn(max = 260.dp)) }
                    Spacer(Modifier.weight(1f))
                    if (ctl.lastChannel != null) BarButton("Last channel", Icons.Filled.History) { ctl.tuneLast() }
                    BarButton("Channels", Icons.AutoMirrored.Filled.List) { ctl.open(Panel.Channels) }
                }
            } else {
                // Scrubber
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    val shown = if (ctl.scrubbing) ctl.scrubPos.toLong() else ctl.position
                    Text(timeString(shown), color = Color.White, fontSize = 12.sp)
                    androidx.compose.foundation.layout.BoxWithConstraints(Modifier.weight(1f)) {
                    val picture = ctl.preview
                    if (ctl.scrubbing && picture != null) {
                        val at = maxWidth * (ctl.scrubPos / maxOf(ctl.duration, 1L)).coerceIn(0f, 1f)
                        val left = (at - 88.dp).coerceIn(0.dp, maxOf(maxWidth - 176.dp, 0.dp))
                        androidx.compose.ui.window.Popup(
                            alignment = Alignment.TopStart,
                            offset = with(androidx.compose.ui.platform.LocalDensity.current) {
                                androidx.compose.ui.unit.IntOffset(left.roundToPx(), -(128.dp).roundToPx())
                            },
                        ) {
                            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                                androidx.compose.foundation.Image(
                                    picture, null, contentScale = ContentScale.Fit,
                                    modifier = Modifier
                                        .size(176.dp, 99.dp)
                                        .clip(RoundedCornerShape(6.dp))
                                        .background(Color.Black)
                                        .border(1.dp, Color.White.copy(alpha = 0.5f), RoundedCornerShape(6.dp)),
                                )
                                Text(timeString(ctl.scrubPos.toLong()), color = Color.White, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                            }
                        }
                    }
                    Slider(
                        value = shown.toFloat().coerceIn(0f, maxOf(ctl.duration, 1L).toFloat()),
                        onValueChange = { ctl.onScrub(it) },
                        onValueChangeFinished = { ctl.onScrubEnd() },
                        valueRange = 0f..maxOf(ctl.duration, 1L).toFloat(),
                        colors = SliderDefaults.colors(thumbColor = Brand, activeTrackColor = Brand, inactiveTrackColor = Color.White.copy(alpha = 0.3f)),
                        modifier = Modifier.fillMaxWidth(),
                    )
                    }
                    Text("-" + timeString(maxOf(ctl.duration - shown, 0L)), color = Color.White, fontSize = 12.sp)
                }
                // Bottom bar: icon beside the label in landscape, icon above it in portrait so all four fit.
                val stacked = ctl.portrait
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceEvenly) {
                    if (ctl.episodes.isNotEmpty()) BarButton("Episodes", Icons.Filled.VideoLibrary, stacked) { ctl.open(Panel.Episodes) }
                    BarButton("Audio & Subtitles", Icons.Filled.Subtitles, stacked) { ctl.open(Panel.AudioSubs) }
                    BarButton("Quality", Icons.Filled.HighQuality, stacked) { ctl.open(Panel.Quality) }
                    if (ctl.nextEpisode != null) BarButton("Next Episode", Icons.Filled.SkipNext, stacked) { ctl.playNext() }
                }
            }
        }
    }
}

@Composable
private fun LockButton(ctl: PlaybackController) {
    IconButton(onClick = { ctl.lock() }) { Icon(Icons.Filled.Lock, "Lock the screen", tint = Color.White) }
}

@Composable
private fun ChannelStep(title: String, label: String, onClick: () -> Unit) {
    Box(
        Modifier
            .clip(RoundedCornerShape(8.dp))
            .tvFocus()
            .clickable(onClickLabel = label, onClick = onClick)
            .size(72.dp, 56.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(title, color = Color.White, fontWeight = FontWeight.Bold, fontSize = 17.sp)
    }
}

@Composable
private fun BarButton(title: String, icon: ImageVector, stacked: Boolean = false, onClick: () -> Unit) {
    if (stacked) {
        Column(
            Modifier
                .clip(RoundedCornerShape(6.dp))
                .tvFocus()
                .clickable(onClick = onClick)
                .widthIn(min = 64.dp, max = 96.dp)
                .heightIn(min = 56.dp)
                .padding(horizontal = 4.dp, vertical = 6.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Icon(icon, null, tint = Color.White, modifier = Modifier.size(22.dp))
            Text(
                title, color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 12.sp, lineHeight = 15.sp,
                textAlign = TextAlign.Center,
            )
        }
    } else {
        Row(
            Modifier
                .clip(RoundedCornerShape(6.dp))
                .tvFocus()
                .clickable(onClick = onClick)
                .heightIn(min = 44.dp)
                .padding(horizontal = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Icon(icon, null, tint = Color.White)
            Text(title, color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 13.sp)
        }
    }
}

/** Direct Play white, Direct Stream blue, Transcode amber: what the server is doing, at a glance. */
private fun badgeTone(badge: String): Color = when {
    badge.startsWith("Transcode") -> Color(0xFFFBBF24)
    badge == "Direct Stream" -> Color(0xFF7DD3FC)
    else -> Color.White
}

/** Skip Intro / Next Episode stay visible even when the controls are hidden. */
@Composable
private fun ActionPills(ctl: PlaybackController, modifier: Modifier) {
    val bottom = if (ctl.controlsVisible) 110.dp else 36.dp
    val next = ctl.nextEpisode
    val (label, action) = when {
        ctl.showSkipIntro -> "Skip Intro" to { ctl.skipIntro() }
        ctl.showNextUp && next != null -> "▶  Next Episode · ${next.episodeLabel}" to { ctl.playNext() }
        else -> return
    }
    Text(
        label, color = Color.Black, fontWeight = FontWeight.Bold, fontSize = 14.sp,
        modifier = modifier
            .safeDrawingPadding()
            .padding(end = 28.dp, bottom = bottom)
            .clip(RoundedCornerShape(8.dp))
            .background(Color.White)
            .clickable(onClick = action)
            .padding(horizontal = 18.dp, vertical = 12.dp),
    )
}

@Composable
private fun SidePanel(app: AppState, ctl: PlaybackController) {
    Row(Modifier.fillMaxSize()) {
        Box(
            Modifier
                .weight(1f)
                .fillMaxHeight()
                .background(Color.Black.copy(alpha = 0.35f))
                .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) { ctl.closePanel() },
        )
        Column(
            Modifier
                .width(360.dp)
                .fillMaxHeight()
                .background(Color(0xFF1A1A1A))
                .safeDrawingPadding()
                .padding(horizontal = 16.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                val t = when (ctl.panel) {
                    Panel.AudioSubs -> "Audio & Subtitles"
                    Panel.Quality -> "Quality"
                    Panel.Episodes -> "Season ${ctl.item?.parentIndex ?: 1}"
                    Panel.Channels -> "Channels"
                    Panel.None -> ""
                }
                Text(t, color = Color.White, fontWeight = FontWeight.Bold, fontSize = 17.sp, modifier = Modifier.weight(1f))
                IconButton(onClick = { ctl.closePanel() }) { Icon(Icons.Filled.Close, "Close", tint = Color.White) }
            }
            LazyColumn {
                when (ctl.panel) {
                    Panel.AudioSubs -> {
                        if (ctl.isLocal) {
                            item { Text("This is a downloaded file, so its tracks can't be changed.", color = Color(0xFFA3A3A3), fontSize = 13.sp) }
                        }
                        item { PanelHeader("Audio") }
                        items(ctl.audioStreams) { s ->
                            OptionRow(s.label, s.id == ctl.selectedAudio, !ctl.isLocal) { ctl.selectAudio(s.id) }
                        }
                        item { PanelHeader("Subtitles") }
                        item { OptionRow("Off", ctl.selectedSubtitle == 0, !ctl.isLocal) { ctl.selectSubtitle(0) } }
                        items(ctl.subtitleStreams) { s ->
                            OptionRow(s.label, s.id == ctl.selectedSubtitle, !ctl.isLocal) { ctl.selectSubtitle(s.id) }
                        }
                        if (!ctl.isLocal) {
                            item { PanelHeader("More subtitles") }
                            item { OptionRow("Find subtitles online…", false, true) { ctl.searchSubtitles() } }
                            ctl.subtitleNote?.let { n ->
                                item { Text(n, color = Color(0xFFA3A3A3), fontSize = 13.sp, modifier = Modifier.padding(vertical = 8.dp)) }
                            }
                            items(ctl.subtitleHits) { h -> OptionRow(h.label, false, true) { ctl.addSubtitle(h) } }
                        }
                    }
                    Panel.Quality -> {
                        items(Quality.all) { q -> OptionRow(q.label, q == ctl.quality, !ctl.isLocal) { ctl.chooseQuality(q) } }
                        item {
                            Text(
                                "Lower quality uses less data. Original plays the file as-is when the phone supports it.",
                                color = Color(0xFFA3A3A3), fontSize = 12.sp, modifier = Modifier.padding(top = 8.dp),
                            )
                        }
                    }
                    Panel.Episodes -> items(ctl.seasonEpisodes) { ep ->
                        val current = ep.ratingKey == ctl.item?.ratingKey
                        Row(
                            Modifier
                                .fillMaxWidth()
                                .tvFocus()
                                .clickable { ctl.playEpisode(ep) }
                                .padding(vertical = 6.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            Box(Modifier.size(110.dp, 62.dp).clip(RoundedCornerShape(4.dp))) {
                                PlexImage(app, ep.thumb, 220, 124, Modifier.fillMaxSize())
                                ep.progress?.let { ProgressLine(it, Modifier.align(Alignment.BottomCenter)) }
                            }
                            Column(Modifier.weight(1f)) {
                                Text(
                                    "${ep.index ?: 0}. ${ep.title}", maxLines = 2, fontSize = 14.sp,
                                    color = if (current) Brand else Color.White,
                                    fontWeight = if (current) FontWeight.Bold else FontWeight.Normal,
                                )
                                Text(formatDuration(ep.duration), color = Color(0xFFA3A3A3), fontSize = 12.sp)
                            }
                        }
                    }
                    Panel.Channels -> items(ctl.channels) { ch ->
                        val current = ch.id == ctl.liveChannel?.id
                        Row(verticalAlignment = Alignment.CenterVertically) {
                        Row(
                            Modifier
                                .weight(1f)
                                .tvFocus()
                                .clickable { ctl.tune(ch) }
                                .padding(vertical = 6.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            PlexImage(app, ch.thumb, 120, 76, Modifier.size(56.dp, 35.dp).clip(RoundedCornerShape(3.dp)))
                            Column(Modifier.weight(1f)) {
                                Text(
                                    ch.label, maxLines = 1, fontSize = 14.sp,
                                    color = if (current) Brand else Color.White,
                                    fontWeight = if (current) FontWeight.Bold else FontWeight.Normal,
                                )
                                ch.airing()?.let { Text(it.title, color = Color(0xFFA3A3A3), fontSize = 12.sp, maxLines = 1) }
                            }
                        }
                        FavouriteStar(app, ch)
                        }
                    }
                    Panel.None -> Unit
                }
            }
        }
    }
}

@Composable
private fun PanelHeader(text: String) {
    Text(
        text.uppercase(), color = Color(0xFFA3A3A3), fontWeight = FontWeight.SemiBold, fontSize = 12.sp,
        modifier = Modifier.padding(top = 12.dp, bottom = 4.dp),
    )
}

@Composable
private fun OptionRow(title: String, selected: Boolean, enabled: Boolean, onClick: () -> Unit) {
    Row(
        Modifier
            .fillMaxWidth()
            .tvFocus()
            .clickable(enabled = enabled, onClick = onClick)
            .heightIn(min = 44.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Box(Modifier.size(20.dp)) {
            if (selected) Icon(Icons.Filled.Check, null, tint = Brand)
        }
        Text(
            title, color = Color.White, fontSize = 14.sp, maxLines = 2,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
        )
    }
}
