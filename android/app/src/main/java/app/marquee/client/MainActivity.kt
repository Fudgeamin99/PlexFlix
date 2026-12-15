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
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.LiveTv
import androidx.compose.material.icons.filled.Menu
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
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
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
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

@Composable
fun MainScreen(app: AppState) {
    var tab by rememberSaveable { mutableIntStateOf(0) }
    val stacks = remember { List(tabs.size) { mutableStateListOf<Route>() } }
    val stack = stacks[tab]
    val nav: (Route) -> Unit = { stack.add(it) }

    BackHandler(enabled = stack.isNotEmpty()) { stack.removeAt(stack.lastIndex) }

    LaunchedEffect(Unit) {
        val r = runCatching { Updates.latest() }.getOrNull()
        if (r != null && r.build > Updates.currentBuild(app.appContext)) {
            app.banner = "PlexFlix build ${r.build} is available. Get it from More › Check for updates."
        }
    }

    val playing = app.nowPlaying
    if (playing != null) {
        PlayerScreen(playing, app) { app.nowPlaying = null }
        return
    }

    Scaffold(
        containerColor = Bg,
        bottomBar = {
            NavigationBar(containerColor = Color(0xFF0F0F0F)) {
                tabs.forEachIndexed { i, t ->
                    NavigationBarItem(
                        selected = tab == i,
                        onClick = {
                            if (tab == i) stacks[i].clear()
                            tab = i
                        },
                        icon = { Icon(t.icon, contentDescription = null) },
                        label = { Text(t.label) },
                        colors = NavigationBarItemDefaults.colors(
                            selectedIconColor = Color.White,
                            selectedTextColor = Color.White,
                            indicatorColor = Color(0xFF3A3A3A),
                            unselectedIconColor = Color(0xFFA3A3A3),
                            unselectedTextColor = Color(0xFFA3A3A3),
                        ),
                    )
                }
            }
        },
    ) { pad ->
        Box(
            Modifier
                .fillMaxSize()
                .padding(pad),
        ) {
            when (val top = stack.lastOrNull()) {
                is Route.Detail -> DetailScreen(app, top.key, nav) { stack.removeAt(stack.lastIndex) }
                is Route.Library -> LibraryScreen(app, top.section, nav) { stack.removeAt(stack.lastIndex) }
                null -> when (tab) {
                    0 -> HomeScreen(app, nav)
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
}
