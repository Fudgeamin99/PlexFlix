package app.marquee.client

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.LiveTv
import androidx.compose.material.icons.filled.Menu
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.SnapshotStateList
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay

val Brand = Color(0xFFE50914)
val Bg = Color(0xFF141414)
val CardBg = Color(0xFF262626)

class MainActivity : ComponentActivity() {
    private val app get() = (application as MarqueeApplication).state

    /** Leaving the app while something plays shrinks it to the mini player (Android 8–11; 12+ does this itself). */
    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (app.nowPlaying != null && !app.isTv && android.os.Build.VERSION.SDK_INT < 31) enterMiniPlayer(this)
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: android.content.res.Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        app.inPip = isInPictureInPictureMode
        // Mini player closed with its X: the activity is no longer started, so stop playback.
        if (!isInPictureInPictureMode && !lifecycle.currentState.isAtLeast(androidx.lifecycle.Lifecycle.State.STARTED)) {
            app.nowPlaying = null
        }
    }

    override fun onStop() {
        super.onStop()
        if (isInPictureInPictureMode) app.nowPlaying = null
    }

    /** With the player locked, a knock on the volume buttons does nothing. */
    override fun dispatchKeyEvent(event: android.view.KeyEvent): Boolean {
        val volumeKey = event.keyCode == android.view.KeyEvent.KEYCODE_VOLUME_UP || event.keyCode == android.view.KeyEvent.KEYCODE_VOLUME_DOWN
        if (volumeKey && app.playerLocked && !app.inPip) return true
        return super.dispatchKeyEvent(event)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val app = this.app
        setContent {
            MaterialTheme(
                colorScheme = darkColorScheme(
                    primary = Brand,
                    onPrimary = Color.Black,
                    background = Bg,
                    surface = Bg,
                    surfaceVariant = CardBg,
                    secondaryContainer = Color(0xFF3A3A3A),
                ),
            ) {
                Surface(Modifier.fillMaxSize(), color = Bg) {
                    Root(app)
                }
            }
        }
    }
}

fun pipParams(autoEnter: Boolean): android.app.PictureInPictureParams {
    val b = android.app.PictureInPictureParams.Builder().setAspectRatio(android.util.Rational(16, 9))
    if (android.os.Build.VERSION.SDK_INT >= 31) b.setAutoEnterEnabled(autoEnter)
    return b.build()
}

fun enterMiniPlayer(activity: Activity) {
    runCatching { activity.enterPictureInPictureMode(pipParams(autoEnter = true)) }
}

fun Context.findActivity(): Activity? {
    var c: Context? = this
    while (c is ContextWrapper) {
        if (c is Activity) return c
        c = c.baseContext
    }
    return null
}

@Composable
fun Root(app: AppState) {
    when (app.phase) {
        Phase.SignedOut -> SignInScreen(app)
        Phase.Profiles -> ProfilesScreen(app)
        Phase.Ready -> MainScreen(app)
    }
}

sealed interface Route {
    data class Detail(val key: String) : Route
    data class Library(val section: Section) : Route
}

private data class Tab(val label: String, val icon: ImageVector)

private val tabs = listOf(
    Tab("Home", Icons.Filled.Home),
    Tab("Live TV", Icons.Filled.LiveTv),
    Tab("Search", Icons.Filled.Search),
    Tab("Downloads", Icons.Filled.Download),
    Tab("More", Icons.Filled.Menu),
)

private const val DOWNLOADS_TAB = 3
private const val MORE_TAB = 4

@Composable
fun MainScreen(app: AppState) {
    var tab by rememberSaveable { mutableIntStateOf(0) }
    val stacks = remember { List(tabs.size) { mutableStateListOf<Route>() } }
    val stack = stacks[tab]
    val nav: (Route) -> Unit = { stack.add(it) }
    val select: (Int) -> Unit = { i ->
        if (tab == i) stacks[i].clear()
        tab = i
    }

    BackHandler(enabled = stack.isNotEmpty()) { stack.removeAt(stack.lastIndex) }

    LaunchedEffect(Unit) {
        val r = runCatching { Updates.latest() }.getOrNull()
        if (r != null && r.build > Updates.currentBuild(app.appContext)) app.update = r
    }

    val home = remember(app.server?.machineId) { HomeState() }

    val playing = app.nowPlaying
    if (playing != null) {
        PlayerScreen(playing, app) { app.nowPlaying = null }
        return
    }

    val openMore = { select(MORE_TAB) }
    if (app.isTv) {
        Row(
            Modifier
                .fillMaxSize()
                .background(Bg),
        ) {
            TvRail(tab, select)
            TabContent(
                app, tab, stack, nav, openMore, home,
                Modifier
                    .weight(1f)
                    .fillMaxHeight(),
            )
        }
    } else {
        Scaffold(
            containerColor = Bg,
            bottomBar = { TabBar(tab, select) },
        ) { pad ->
            TabContent(
                app, tab, stack, nav, openMore, home,
                Modifier
                    .fillMaxSize()
                    .padding(pad),
            )
        }
    }
}

@Composable
private fun TabContent(
    app: AppState,
    tab: Int,
    stack: SnapshotStateList<Route>,
    nav: (Route) -> Unit,
    openMore: () -> Unit,
    home: HomeState,
    modifier: Modifier,
) {
    Box(modifier) {
        when (val top = stack.lastOrNull()) {
            is Route.Detail -> DetailScreen(app, top.key, nav) { stack.removeAt(stack.lastIndex) }
            is Route.Library -> LibraryScreen(app, top.section, nav) { stack.removeAt(stack.lastIndex) }
            null -> when (tab) {
                0 -> HomeScreen(app, home, nav, openMore)
                1 -> LiveTvScreen(app)
                2 -> SearchScreen(app, nav)
                3 -> DownloadsScreen(app)
                else -> MoreScreen(app, nav)
            }
        }

        val banner = app.banner
        if (banner != null) {
            LaunchedEffect(banner) {
                delay(4000)
                if (app.banner == banner) app.banner = null
            }
            Text(
                banner,
                color = Color.White,
                textAlign = TextAlign.Center,
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .fillMaxWidth()
                    .statusBarsPadding()
                    .background(Color(0xD9B00020))
                    .clickable { app.banner = null }
                    .padding(12.dp),
            )
        }
    }
}

/** Phone tab bar: white for the open tab with a short red bar above it, grey for the rest. */
@Composable
private fun TabBar(selected: Int, onSelect: (Int) -> Unit) {
    Column(
        Modifier
            .fillMaxWidth()
            .background(Color(0xFF141414))
            .navigationBarsPadding(),
    ) {
        Box(
            Modifier
                .fillMaxWidth()
                .height(1.dp)
                .background(Color(0xFF262626)),
        )
        Row(
            Modifier
                .fillMaxWidth()
                .height(64.dp),
        ) {
            tabs.forEachIndexed { i, t ->
                val on = i == selected
                val tint = if (on) Color.White else Color(0xFF8F8F8F)
                Box(
                    Modifier
                        .weight(1f)
                        .fillMaxHeight()
                        .selectable(selected = on, role = Role.Tab) { onSelect(i) },
                    contentAlignment = Alignment.Center,
                ) {
                    if (on) {
                        Box(
                            Modifier
                                .align(Alignment.TopCenter)
                                .size(width = 28.dp, height = 3.dp)
                                .background(Brand, RoundedCornerShape(bottomStart = 3.dp, bottomEnd = 3.dp)),
                        )
                    }
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        Icon(t.icon, contentDescription = null, tint = tint, modifier = Modifier.size(24.dp))
                        Text(t.label, color = tint, fontSize = 11.sp, fontWeight = FontWeight.SemiBold)
                    }
                }
            }
        }
    }
}

/** TV navigation down the left edge, as on the wireframe. Downloads stay on phones. */
@Composable
private fun TvRail(selected: Int, onSelect: (Int) -> Unit) {
    Column(
        Modifier
            .fillMaxHeight()
            .width(96.dp)
            .background(Color(0xFF0A0A0A))
            .padding(top = 28.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Text(
            "P", color = Brand, fontSize = 36.sp, fontWeight = FontWeight.Black,
            modifier = Modifier.padding(bottom = 20.dp),
        )
        tabs.forEachIndexed { i, t ->
            if (i != DOWNLOADS_TAB) {
                val on = i == selected
                Box(
                    Modifier
                        .size(56.dp)
                        .clip(RoundedCornerShape(16.dp))
                        .background(if (on) Color.White.copy(alpha = 0.12f) else Color.Transparent)
                        .tvFocus(RoundedCornerShape(16.dp))
                        .selectable(selected = on, role = Role.Tab) { onSelect(i) },
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        t.icon, contentDescription = t.label,
                        tint = if (on) Color.White else Color(0xFFA3A3A3),
                        modifier = Modifier.size(26.dp),
                    )
                }
            }
        }
    }
}
