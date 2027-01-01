package app.marquee.client

import android.content.Intent
import android.net.Uri
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.filled.Logout
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Dns
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Movie
import androidx.compose.material.icons.filled.People
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.PlayCircle
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.StarBorder
import androidx.compose.material.icons.filled.Replay
import androidx.compose.material.icons.filled.Tv
import androidx.compose.material.icons.filled.Visibility
import androidx.compose.material.icons.filled.VisibilityOff
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import coil.compose.AsyncImage
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private val Muted = Color(0xFFA3A3A3)
private val GroupBg = Color(0xFF1A1A1A)

// ---------- Shared pieces ----------

/**
 * White outline on whatever the TV remote has selected (phones never show it). Put it before clickable.
 * With [grow], the focused card also scales up a little, like the posters on the TV wireframe.
 */
fun Modifier.tvFocus(shape: Shape = RoundedCornerShape(6.dp), grow: Boolean = false): Modifier = composed {
    var focused by remember { mutableStateOf(false) }
    val scale by animateFloatAsState(if (grow && focused) 1.06f else 1f, label = "tvFocus")
    this
        .onFocusChanged { focused = it.isFocused || it.hasFocus }
        .then(
            if (grow) {
                Modifier
                    .zIndex(if (focused) 1f else 0f)
                    .graphicsLayer {
                        scaleX = scale
                        scaleY = scale
                    }
            } else {
                Modifier
            },
        )
        .then(if (focused) Modifier.border(3.dp, Color.White, shape) else Modifier)
}

@Composable
fun PlexImage(app: AppState, path: String?, w: Int, h: Int, modifier: Modifier = Modifier) {
    Box(modifier.background(CardBg)) {
        AsyncImage(
            model = app.api?.imageUrl(path, w, h),
            contentDescription = null,
            contentScale = ContentScale.Crop,
            modifier = Modifier.fillMaxSize(),
        )
    }
}

@Composable
fun ProgressLine(fraction: Float, modifier: Modifier = Modifier) {
    Box(
        modifier
            .fillMaxWidth()
            .height(3.dp)
            .background(Color.White.copy(alpha = 0.25f)),
    ) {
        Box(
            Modifier
                .fillMaxWidth(fraction.coerceIn(0f, 1f))
                .height(3.dp)
                .background(Brand),
        )
    }
}

@Composable
fun Wordmark(size: Int = 22) {
    Text("PLEXFLIX", color = Brand, fontSize = size.sp, fontWeight = FontWeight.Black)
}

@Composable
fun ErrorBox(message: String, retry: suspend () -> Unit) {
    val scope = rememberCoroutineScope()
    Column(
        Modifier
            .fillMaxWidth()
            .padding(24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(message, color = Muted, textAlign = TextAlign.Center)
        OutlinedButton(onClick = { scope.launch { retry() } }) { Text("Try again") }
    }
}

@Composable
fun BackBar(title: String, onBack: () -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(horizontal = 4.dp)) {
        IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") }
        Text(title, fontWeight = FontWeight.Bold, fontSize = 18.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
fun PosterCard(app: AppState, item: Item, width: Int = 110, onClick: () -> Unit) {
    Column(
        Modifier
            .width(width.dp)
            .tvFocus(grow = true)
            .clickable(onClick = onClick),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Box(
            Modifier
                .fillMaxWidth()
                .aspectRatio(2f / 3f)
                .clip(RoundedCornerShape(6.dp)),
        ) {
            PlexImage(app, item.posterPath, 240, 360, Modifier.fillMaxSize())
            item.progress?.let { ProgressLine(it, Modifier.align(Alignment.BottomCenter)) }
        }
        Text(item.displayTitle, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** Continue Watching card: a clean 16:9 thumbnail with the progress line, then title and "S2 · E4 · 23m left". */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun LandscapeCard(app: AppState, item: Item, onClick: () -> Unit, onLongClick: () -> Unit) {
    Column(
        Modifier
            .width(if (app.isTv) 232.dp else 168.dp)
            .tvFocus(RoundedCornerShape(8.dp), grow = true)
            .combinedClickable(onClick = onClick, onLongClick = onLongClick),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Box(
            Modifier
                .fillMaxWidth()
                .aspectRatio(16f / 9f)
                .clip(RoundedCornerShape(8.dp)),
        ) {
            PlexImage(app, item.landscapePath, 464, 261, Modifier.fillMaxSize())
            item.progress?.let { ProgressLine(it, Modifier.align(Alignment.BottomCenter)) }
        }
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(item.displayTitle, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(item.cardSubtitle, fontSize = 12.sp, color = Muted, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}

@Composable
fun DownloadButton(app: AppState, item: Item, wide: Boolean) {
    val state = app.downloads.state(item)
    val scope = rememberCoroutineScope()
    val label = when (state) {
        is Downloads.State.None -> "Download"
        is Downloads.State.Downloading -> "Downloading ${(state.progress * 100).toInt()}%"
        is Downloads.State.Done -> "Downloaded"
    }
    val onClick: () -> Unit = {
        when (state) {
            is Downloads.State.None -> app.api?.let { app.downloads.start(item, it) }
            is Downloads.State.Downloading -> app.downloads.cancel(item.ratingKey)
            is Downloads.State.Done -> scope.launch { app.play(item) }
        }
    }
    val icon: @Composable () -> Unit = {
        when (state) {
            is Downloads.State.Downloading -> CircularProgressIndicator(
                progress = { state.progress }, modifier = Modifier.size(20.dp), color = Brand, strokeWidth = 2.dp,
            )
            is Downloads.State.Done -> Icon(Icons.Filled.CheckCircle, null, tint = Brand)
            else -> Icon(Icons.Filled.Download, null)
        }
    }
    if (wide) {
        Button(
            onClick = onClick,
            modifier = Modifier
                .fillMaxWidth()
                .height(44.dp),
            shape = RoundedCornerShape(6.dp),
            colors = ButtonDefaults.buttonColors(containerColor = CardBg, contentColor = Color.White),
        ) {
            icon()
            Spacer(Modifier.width(8.dp))
            Text(label, fontWeight = FontWeight.SemiBold)
        }
    } else {
        IconButton(onClick = onClick) { icon() }
    }
}

// ---------- Sign in & profiles ----------

@Composable
fun SignInScreen(app: AppState) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var pin by remember { mutableStateOf<Pair<Int, String>?>(null) }
    var waiting by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }

    fun start() {
        error = null
        scope.launch {
            try {
                val p = pin ?: PlexTv.createPin(strong = !app.isTv).also { pin = it }
                if (!app.isTv) context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(PlexTv.authUrl(p.second))))
                if (waiting) return@launch
                waiting = true
                repeat(150) {
                    delay(2000)
                    val token = PlexTv.checkPin(p.first)
                    if (!token.isNullOrEmpty()) {
                        app.signedIn(token)
                        return@launch
                    }
                }
                error = "Sign-in timed out. Try again."
                pin = null
                waiting = false
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                error = e.message
                pin = null
                waiting = false
            }
        }
    }

    Column(
        Modifier
            .fillMaxSize()
            .padding(24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Spacer(Modifier.weight(1f))
        Wordmark(44)
        Text("Your Plex libraries, Netflix-style.", color = Muted)
        Spacer(Modifier.weight(1f))
        LaunchedEffect(Unit) { if (app.isTv) start() }
        val code = pin?.second
        val tvCode = app.isTv && code != null
        if (tvCode && code != null) {
            Text("On your phone or computer, go to", color = Muted, fontSize = 20.sp)
            Text("plex.tv/link", fontSize = 36.sp, fontWeight = FontWeight.Bold)
            Text("and enter this code", color = Muted, fontSize = 20.sp)
            // One box per character, as on the wireframe, so the code is easy to read across a room.
            Row(
                Modifier.semantics { contentDescription = "Code ${code.toList().joinToString(" ")}" },
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                code.forEach { c ->
                    Box(
                        Modifier
                            .size(76.dp, 92.dp)
                            .clip(RoundedCornerShape(12.dp))
                            .background(Color(0xFF1A1A1A))
                            .border(2.dp, Color(0xFF3A3A3A), RoundedCornerShape(12.dp)),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(c.toString(), fontSize = 48.sp, fontWeight = FontWeight.SemiBold, fontFamily = FontFamily.Monospace)
                    }
                }
            }
        }
        if (waiting) {
            if (tvCode) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Box(
                        Modifier
                            .size(10.dp)
                            .clip(CircleShape)
                            .background(Color(0xFF22C55E)),
                    )
                    Text("Waiting for you to sign in…", color = Muted)
                }
            } else {
                CircularProgressIndicator(color = Brand)
                Text("Waiting for you to sign in to Plex…", color = Muted)
            }
        }
        if (!app.isTv || code == null) Button(
            onClick = { start() },
            modifier = Modifier
                .fillMaxWidth()
                .height(50.dp),
        ) { Text(if (waiting) "Open Plex sign-in again" else "Sign in with Plex", fontWeight = FontWeight.Bold) }
        error?.let { Text(it, color = Color(0xFFFF6B6B), textAlign = TextAlign.Center) }
    }
}

@Composable
fun ProfilesScreen(app: AppState) {
    val scope = rememberCoroutineScope()
    var users by remember { mutableStateOf<List<HomeUser>>(emptyList()) }
    var loading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf<String?>(null) }
    var pinUser by remember { mutableStateOf<HomeUser?>(null) }

    LaunchedEffect(Unit) {
        val token = app.accountToken ?: return@LaunchedEffect
        users = try {
            PlexTv.homeUsers(token).ifEmpty { listOf(PlexTv.account(token)) }
        } catch (e: Exception) {
            try {
                listOf(PlexTv.account(token))
            } catch (e2: Exception) {
                error = "Couldn't load your Plex account. Check your connection, or sign out and back in."
                emptyList()
            }
        }
        loading = false
    }

    fun select(u: HomeUser, pin: String? = null) {
        if (u.protected && pin == null) {
            pinUser = u
            return
        }
        busy = u.id
        error = null
        scope.launch {
            try {
                app.choose(u, pin)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                error = e.message
            }
            busy = null
        }
    }

    Column(
        Modifier
            .fillMaxSize()
            .padding(24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Wordmark()
            Spacer(Modifier.weight(1f))
            TextButton(onClick = { app.signOut() }) { Text("Sign out") }
        }
        Spacer(Modifier.height(32.dp))
        Text("Who's watching?", fontSize = 24.sp, fontWeight = FontWeight.Bold)
        Spacer(Modifier.height(28.dp))
        if (loading) CircularProgressIndicator(color = Brand)
        LazyVerticalGrid(
            columns = GridCells.Fixed(2),
            horizontalArrangement = Arrangement.spacedBy(20.dp),
            verticalArrangement = Arrangement.spacedBy(24.dp),
            modifier = Modifier.widthIn(max = 320.dp),
        ) {
            items(users, key = { it.id }) { u ->
                Column(
                    Modifier
                        .tvFocus(RoundedCornerShape(10.dp))
                        .clickable(enabled = busy == null) { select(u) },
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Box(
                        Modifier
                            .size(120.dp)
                            .clip(RoundedCornerShape(10.dp))
                            .background(CardBg),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(u.title.take(1), fontSize = 40.sp, fontWeight = FontWeight.Bold)
                        AsyncImage(u.thumb, null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
                        if (u.protected) {
                            Icon(
                                Icons.Filled.Lock, "PIN protected",
                                modifier = Modifier
                                    .align(Alignment.BottomEnd)
                                    .padding(6.dp)
                                    .background(Color.Black, CircleShape)
                                    .padding(5.dp)
                                    .size(14.dp),
                            )
                        }
                        if (busy == u.id) CircularProgressIndicator(color = Brand)
                    }
                    Text(u.title)
                }
            }
        }
        error?.let {
            Spacer(Modifier.height(16.dp))
            Text(it, color = Color(0xFFFF6B6B), textAlign = TextAlign.Center)
        }
    }

    pinUser?.let { u ->
        var pin by remember(u.id) { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { pinUser = null },
            title = { Text("Enter the PIN for ${u.title}") },
            text = {
                OutlinedTextField(
                    value = pin,
                    onValueChange = { v -> pin = v.filter { it.isDigit() }.take(4) },
                    singleLine = true,
                    visualTransformation = PasswordVisualTransformation(),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
                    label = { Text("4-digit PIN") },
                )
            },
            confirmButton = {
                TextButton(enabled = pin.length == 4, onClick = {
                    pinUser = null
                    select(u, pin)
                }) { Text("Continue") }
            },
            dismissButton = { TextButton(onClick = { pinUser = null }) { Text("Cancel") } },
        )
    }
}

// ---------- Home ----------

@Composable
fun HomeScreen(app: AppState, home: HomeState, nav: (Route) -> Unit, openMore: () -> Unit = {}) {
    val scope = rememberCoroutineScope()
    val selected = home.selected
    val hubs = home.hubs
    var error by remember { mutableStateOf<String?>(null) }
    var loading by remember { mutableStateOf(true) }
    var menu by remember { mutableStateOf(false) }

    suspend fun load() {
        val api = app.api ?: return
        loading = true
        try {
            if (home.sections.isEmpty()) home.sections = api.sections()
            home.hubs = api.homeHubs(selected)
            error = null
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            error = e.message
        } finally {
            loading = false
        }
    }

    LaunchedEffect(selected, app.server, app.refreshTick) { load() }

    val hero = hubs.filterNot { it.isContinue }.flatMap { it.items }.let { pool ->
        pool.firstOrNull { it.type == "movie" || it.type == "show" } ?: pool.firstOrNull()
    }

    androidx.compose.foundation.layout.BoxWithConstraints {
    val width = maxWidth.value.toInt()
    LazyColumn(
        state = home.listState,
        contentPadding = PaddingValues(top = if (app.isTv) 24.dp else 0.dp, bottom = 24.dp),
        verticalArrangement = Arrangement.spacedBy(22.dp),
    ) {
        item {
            Column {
                app.update?.let { UpdateBanner(it, openMore) }
                // On TV the rail carries the logo, and servers and profiles live under More.
                if (!app.isTv) {
                    Row(
                        Modifier.padding(start = 16.dp, end = 4.dp, top = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Wordmark(26)
                        Spacer(Modifier.weight(1f))
                        Box {
                            IconButton(onClick = { menu = true }) { Icon(Icons.Filled.Dns, "Servers") }
                            DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                                app.servers.forEach { s ->
                                    DropdownMenuItem(
                                        text = { Text(s.name) },
                                        trailingIcon = {
                                            if (s.clientIdentifier == app.server?.machineId) Icon(Icons.Filled.Check, null, tint = Brand)
                                        },
                                        onClick = {
                                            menu = false
                                            scope.launch { app.use(s) }
                                        },
                                    )
                                }
                                DropdownMenuItem(text = { Text("Switch profile") }, onClick = {
                                    menu = false
                                    app.switchProfile()
                                })
                            }
                        }
                        IconButton(
                            onClick = { app.switchProfile() },
                            modifier = Modifier.semantics { contentDescription = "Switch profile" },
                        ) {
                            Box(
                                Modifier
                                    .size(32.dp)
                                    .clip(RoundedCornerShape(8.dp))
                                    .background(Color(0xFF2E2E2E)),
                                contentAlignment = Alignment.Center,
                            ) {
                                Text(app.profileInitials, color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                            }
                        }
                    }
                }
            }
            LaunchedEffect(Unit) { if (app.servers.isEmpty()) runCatching { app.loadServers() } }
        }
        item {
            LazyRow(
                contentPadding = PaddingValues(horizontal = 16.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                item { Chip("All", selected == null) { home.select(null) } }
                items(home.libraries, key = { it.key }) { s ->
                    Chip(s.title, selected == s.key) { home.select(s.key) }
                }
            }
        }
        error?.let { e -> item { ErrorBox(e) { app.reconnect(); load() } } }
        if (loading && hubs.isEmpty()) {
            item {
                Box(
                    Modifier
                        .fillMaxWidth()
                        .height(300.dp),
                    contentAlignment = Alignment.Center,
                ) { CircularProgressIndicator(color = Brand) }
            }
        }
        hero?.let { h -> item { if (app.isTv) TvHero(app, h, nav) else Hero(app, h, nav) } }
        items(hubs) { hub -> HubRow(app, hub, nav) }
        // Below the usual rows: every library on All, or the whole of the chosen one.
        if (hubs.isNotEmpty() || (!loading && error == null)) {
            if (selected == null) {
                items(home.libraries.filterNot { home.pager(it).isEmpty }, key = { "shelf-" + it.key }) { s ->
                    LibraryShelf(app, home.pager(s), nav)
                }
            } else {
                home.libraries.firstOrNull { it.key == selected }?.let { s ->
                    val pager = home.pager(s)
                    if (!pager.isEmpty) libraryGrid(app, pager, width, nav)
                }
            }
        }
    }
    }
}

/** Red bar at the top of Home when a newer build is out; tapping it opens More, where Install is waiting. */
@Composable
private fun UpdateBanner(update: Updates.Release, onClick: () -> Unit) {
    Row(
        Modifier
            .fillMaxWidth()
            .background(Color(0xFFB20710))
            .tvFocus(RectangleShape)
            .clickable(onClick = onClick)
            .padding(start = 16.dp, end = 12.dp, top = 10.dp, bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Icon(Icons.Filled.Refresh, null, tint = Color.White, modifier = Modifier.size(20.dp))
        Column(Modifier.weight(1f)) {
            Text("PlexFlix build ${update.build} is available", color = Color.White, fontSize = 14.sp, fontWeight = FontWeight.Bold)
            Text("Get it from More › Install update", color = Color(0xFFFFE3E3), fontSize = 13.sp)
        }
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = Color.White)
    }
}

@Composable
private fun Chip(title: String, on: Boolean, onClick: () -> Unit) {
    Box(
        Modifier
            .height(34.dp)
            .clip(RoundedCornerShape(17.dp))
            .then(if (on) Modifier.background(Color.White) else Modifier.border(1.dp, Color(0xFF3A3A3A), RoundedCornerShape(17.dp)))
            .tvFocus(RoundedCornerShape(17.dp))
            .clickable(onClick = onClick)
            .padding(horizontal = 16.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(title, color = if (on) Color.Black else Color.White, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
private fun Hero(app: AppState, item: Item, nav: (Route) -> Unit) {
    val scope = rememberCoroutineScope()
    Box(
        Modifier
            .padding(horizontal = 16.dp)
            .fillMaxWidth()
            .height(420.dp)
            .clip(RoundedCornerShape(16.dp)),
    ) {
        PlexImage(app, item.posterPath, 760, 1140, Modifier.fillMaxSize())
        Box(
            Modifier
                .fillMaxSize()
                .background(Brush.verticalGradient(0.42f to Color.Transparent, 0.9f to Bg.copy(alpha = 0.94f))),
        )
        Column(
            Modifier
                .align(Alignment.BottomCenter)
                .padding(16.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Text(
                item.displayTitle, fontSize = 28.sp, lineHeight = 34.sp, fontWeight = FontWeight.ExtraBold,
                textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis,
            )
            Text(item.metaLine, fontSize = 13.sp, color = Color(0xFFD4D4D4))
            Row(Modifier.padding(top = 4.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                HeroButton("Play", Icons.Filled.PlayArrow, true, Modifier.weight(1f)) { scope.launch { app.play(item) } }
                HeroButton("More info", Icons.Filled.Info, false, Modifier.weight(1f)) { nav(Route.Detail(item.detailKey)) }
            }
        }
    }
}

/** TV hero from the wireframe: wide artwork on the left, title, details and buttons beside it. */
@Composable
private fun TvHero(app: AppState, item: Item, nav: (Route) -> Unit) {
    val scope = rememberCoroutineScope()
    Row(
        Modifier
            .fillMaxWidth()
            .padding(horizontal = 32.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(40.dp),
    ) {
        PlexImage(
            app, item.landscapePath, 864, 486,
            Modifier
                .width(432.dp)
                .aspectRatio(16f / 9f)
                .clip(RoundedCornerShape(14.dp)),
        )
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(
                item.displayTitle, fontSize = 40.sp, lineHeight = 46.sp, fontWeight = FontWeight.ExtraBold,
                maxLines = 2, overflow = TextOverflow.Ellipsis,
            )
            Text(item.metaLine, fontSize = 16.sp, color = Muted)
            Row(Modifier.padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                HeroButton("Play", Icons.Filled.PlayArrow, true, height = 52.dp) { scope.launch { app.play(item) } }
                HeroButton("More info", Icons.Filled.Info, false, height = 52.dp) { nav(Route.Detail(item.detailKey)) }
            }
        }
    }
}

@Composable
private fun HeroButton(
    label: String,
    icon: ImageVector,
    primary: Boolean,
    modifier: Modifier = Modifier,
    height: Dp = 46.dp,
    onClick: () -> Unit,
) {
    Button(
        onClick = onClick,
        modifier = modifier
            .height(height)
            .tvFocus(RoundedCornerShape(8.dp)),
        shape = RoundedCornerShape(8.dp),
        colors = if (primary) {
            ButtonDefaults.buttonColors(containerColor = Color.White, contentColor = Color.Black)
        } else {
            ButtonDefaults.buttonColors(containerColor = Color.White.copy(alpha = 0.18f), contentColor = Color.White)
        },
        contentPadding = PaddingValues(horizontal = 20.dp),
    ) {
        Icon(icon, null, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(8.dp))
        Text(label, fontWeight = FontWeight.Bold, fontSize = 16.sp)
    }
}

@Composable
private fun HubRow(app: AppState, hub: Hub, nav: (Route) -> Unit) {
    val scope = rememberCoroutineScope()
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(hub.title, fontWeight = FontWeight.Bold, fontSize = 17.sp, modifier = Modifier.padding(horizontal = 16.dp))
        LazyRow(
            contentPadding = PaddingValues(horizontal = 16.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            items(hub.items) { item ->
                if (hub.isContinue) {
                    LandscapeCard(
                        app, item,
                        onClick = { scope.launch { app.play(item) } },
                        onLongClick = { nav(Route.Detail(item.detailKey)) },
                    )
                } else {
                    PosterCard(app, item, width = if (app.isTv) 120 else 110) { nav(Route.Detail(item.detailKey)) }
                }
            }
        }
    }
}

// ---------- Detail ----------

@Composable
fun DetailScreen(app: AppState, ratingKey: String, nav: (Route) -> Unit, onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var item by remember(ratingKey) { mutableStateOf<Item?>(null) }
    var episodes by remember(ratingKey) { mutableStateOf<List<Item>>(emptyList()) }
    var season by remember(ratingKey) { mutableStateOf<Int?>(null) }
    var error by remember(ratingKey) { mutableStateOf<String?>(null) }
    var seasonMenu by remember { mutableStateOf(false) }

    val isShow = item?.type == "show"
    val seasons = episodes.mapNotNull { it.parentIndex }.distinct().sorted()
    val nextUp: Item? = item?.let { i ->
        if (!isShow) i else episodes.firstOrNull { (it.viewOffset ?: 0) > 0 && (it.viewCount ?: 0) == 0 }
            ?: episodes.firstOrNull { (it.viewCount ?: 0) == 0 } ?: episodes.firstOrNull()
    }

    suspend fun load() {
        val api = app.api ?: return
        try {
            val loaded = api.metadata(ratingKey)
            val eps = if (loaded.type == "show") api.allLeaves(ratingKey) else emptyList()
            episodes = eps
            item = loaded
            val ss = eps.mapNotNull { it.parentIndex }.distinct().sorted()
            if (season == null || season !in ss) {
                val up = eps.firstOrNull { (it.viewOffset ?: 0) > 0 && (it.viewCount ?: 0) == 0 }
                    ?: eps.firstOrNull { (it.viewCount ?: 0) == 0 }
                season = up?.parentIndex ?: ss.firstOrNull()
            }
            error = null
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            error = e.message
        }
    }

    LaunchedEffect(ratingKey, app.refreshTick) { load() }

    val current = item
    LazyColumn(contentPadding = PaddingValues(bottom = 32.dp)) {
        item {
            Box(
                Modifier
                    .fillMaxWidth()
                    .height(232.dp),
            ) {
                PlexImage(app, current?.art ?: current?.thumb, 828, 466, Modifier.fillMaxSize())
                Box(
                    Modifier
                        .fillMaxSize()
                        .background(Brush.verticalGradient(0.5f to Color.Transparent, 1f to Bg)),
                )
                IconButton(
                    onClick = onBack,
                    modifier = Modifier
                        .padding(8.dp)
                        .background(Color.Black.copy(alpha = 0.6f), CircleShape),
                ) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") }
            }
        }
        if (current == null) {
            item {
                if (error != null) {
                    ErrorBox(error!!) { load() }
                } else {
                    Box(
                        Modifier
                            .fillMaxWidth()
                            .padding(40.dp),
                        contentAlignment = Alignment.Center,
                    ) { CircularProgressIndicator(color = Brand) }
                }
            }
            return@LazyColumn
        }
        item {
            Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(current.title, fontSize = 26.sp, fontWeight = FontWeight.Black)
                Text(current.metaLine, fontSize = 12.sp, color = Muted)
                nextUp?.let { t ->
                    val base = if ((t.viewOffset ?: 0) > 0) "Resume" else "Play"
                    Button(
                        onClick = { scope.launch { app.play(t) } },
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(44.dp),
                        shape = RoundedCornerShape(6.dp),
                        colors = ButtonDefaults.buttonColors(containerColor = Color.White, contentColor = Color.Black),
                    ) {
                        Icon(Icons.Filled.PlayArrow, null)
                        Text(if (t.type == "episode") "$base ${t.episodeLabel}" else base, fontWeight = FontWeight.Bold)
                    }
                    t.progress?.let { ProgressLine(it) }
                    DownloadButton(app, t, wide = true)
                }
                current.summary?.takeIf { it.isNotEmpty() }?.let { Text(it, fontSize = 14.sp, color = Color(0xFFD9D9D9)) }
                current.castLine?.let { Text(it, fontSize = 12.sp, color = Muted) }
                Row {
                    ActionButton(
                        if (current.isWatched) "Mark unwatched" else "Mark watched",
                        if (current.isWatched) Icons.Filled.VisibilityOff else Icons.Filled.Visibility,
                    ) {
                        scope.launch {
                            runCatching { app.api?.setWatched(current.ratingKey, !current.isWatched) }
                            load()
                        }
                    }
                    if (nextUp != null && (nextUp.viewOffset ?: 0) > 0) {
                        ActionButton("Start over", Icons.Filled.Replay) { scope.launch { app.play(nextUp, fromStart = true) } }
                    }
                    ActionButton("Refresh", Icons.Filled.Refresh) { scope.launch { load() } }
                }
            }
        }
        if (isShow) {
            item {
                HorizontalDivider(Modifier.padding(vertical = 8.dp))
                Box(Modifier.padding(horizontal = 16.dp)) {
                    Row(
                        Modifier
                            .clip(RoundedCornerShape(6.dp))
                            .background(CardBg)
                            .tvFocus()
                            .clickable { seasonMenu = true }
                            .padding(horizontal = 14.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(season?.let { if (it == 0) "Specials" else "Season $it" } ?: "Season", fontWeight = FontWeight.SemiBold)
                        Icon(Icons.Filled.ArrowDropDown, null)
                    }
                    DropdownMenu(expanded = seasonMenu, onDismissRequest = { seasonMenu = false }) {
                        seasons.forEach { s ->
                            DropdownMenuItem(text = { Text(if (s == 0) "Specials" else "Season $s") }, onClick = {
                                season = s
                                seasonMenu = false
                            })
                        }
                    }
                }
            }
            items(episodes.filter { it.parentIndex == season }, key = { it.ratingKey }) { ep ->
                EpisodeRow(app, ep)
            }
        }
    }
}

@Composable
private fun ActionButton(title: String, icon: androidx.compose.ui.graphics.vector.ImageVector, onClick: () -> Unit) {
    Column(
        Modifier
            .width(110.dp)
            .tvFocus()
            .clickable(onClick = onClick)
            .padding(vertical = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Icon(icon, null, tint = Color(0xFFD9D9D9))
        Text(title, fontSize = 11.sp, color = Color(0xFFD9D9D9))
    }
}

@Composable
private fun EpisodeRow(app: AppState, ep: Item) {
    val scope = rememberCoroutineScope()
    Column(
        Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Box(
                Modifier
                    .size(130.dp, 73.dp)
                    .clip(RoundedCornerShape(4.dp))
                    .tvFocus(RoundedCornerShape(4.dp))
                    .clickable { scope.launch { app.play(ep) } },
            ) {
                PlexImage(app, ep.thumb, 260, 146, Modifier.fillMaxSize())
                Icon(Icons.Filled.PlayCircle, "Play", tint = Color.White, modifier = Modifier.align(Alignment.Center))
                ep.progress?.let { ProgressLine(it, Modifier.align(Alignment.BottomCenter)) }
            }
            Column(Modifier.weight(1f)) {
                Text("${ep.index ?: 0}. ${ep.title}", fontWeight = FontWeight.SemiBold, fontSize = 14.sp, maxLines = 2)
                Text(formatDuration(ep.duration) + if (ep.isWatched) " · Watched" else "", fontSize = 12.sp, color = Muted)
            }
            DownloadButton(app, ep, wide = false)
        }
        ep.summary?.takeIf { it.isNotEmpty() }?.let { Text(it, fontSize = 12.sp, color = Muted, maxLines = 3, overflow = TextOverflow.Ellipsis) }
    }
}

// ---------- Library, search ----------

@Composable
fun LibraryScreen(app: AppState, section: Section, nav: (Route) -> Unit, onBack: () -> Unit) {
    var items by remember(section.key) { mutableStateOf<List<Item>>(emptyList()) }
    var total by remember(section.key) { mutableIntStateOf(Int.MAX_VALUE) }
    var loading by remember(section.key) { mutableStateOf(false) }
    var query by remember(section.key) { mutableStateOf(LibraryQuery()) }
    var genres by remember(section.key) { mutableStateOf<List<Genre>>(emptyList()) }
    var sortOpen by remember { mutableStateOf(false) }
    var genreOpen by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()

    fun more() {
        val api = app.api ?: return
        if (loading || items.size >= total) return
        loading = true
        val asked = query
        scope.launch {
            try {
                val (page, t) = api.sectionItems(section, asked, items.size, 60)
                if (asked != query) return@launch
                items = items + page
                total = if (page.isEmpty()) items.size else t
            } catch (_: Exception) {
            }
            if (asked == query) loading = false
        }
    }

    fun change(q: LibraryQuery) {
        if (q == query) return
        query = q
        items = emptyList()
        total = Int.MAX_VALUE
        loading = false
        more()
    }
    LaunchedEffect(section.key) { if (items.isEmpty()) more() }
    LaunchedEffect(section.key) { genres = app.api?.let { a -> runCatching { a.genres(section) }.getOrNull() } ?: emptyList() }

    Column {
        BackBar(section.title, onBack)
        // Sort, genre and unwatched
        Row(
            Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 6.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Box {
                Chip((LibraryQuery.sorts.firstOrNull { it.first == query.sort }?.second ?: "Sort") + " ▾", false) { sortOpen = true }
                DropdownMenu(sortOpen, { sortOpen = false }) {
                    LibraryQuery.sorts.forEach { (key, label) ->
                        DropdownMenuItem(
                            text = { Text(label) },
                            leadingIcon = { if (key == query.sort) Icon(Icons.Filled.Check, null) },
                            onClick = {
                                sortOpen = false
                                change(query.copy(sort = key))
                            },
                        )
                    }
                }
            }
            if (genres.isNotEmpty()) {
                Box {
                    Chip((genres.firstOrNull { it.key == query.genre }?.title ?: "Genre") + " ▾", query.genre != null) { genreOpen = true }
                    DropdownMenu(genreOpen, { genreOpen = false }) {
                        (listOf(Genre("", "All genres")) + genres).forEach { g ->
                            DropdownMenuItem(
                                text = { Text(g.title) },
                                leadingIcon = { if (g.key == (query.genre ?: "")) Icon(Icons.Filled.Check, null) },
                                onClick = {
                                    genreOpen = false
                                    change(query.copy(genre = g.key.ifEmpty { null }))
                                },
                            )
                        }
                    }
                }
            }
            Chip("Unwatched", query.unwatched) { change(query.copy(unwatched = !query.unwatched)) }
        }
        if (items.isEmpty() && !loading && total == 0) CenterNote("Nothing matches these filters.")
        LazyVerticalGrid(
            columns = GridCells.Adaptive(110.dp),
            contentPadding = PaddingValues(16.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            items(items, key = { it.ratingKey }) { item ->
                PosterCard(app, item, width = 120) { nav(Route.Detail(item.ratingKey)) }
                if (item.ratingKey == items.lastOrNull()?.ratingKey) LaunchedEffect(items.size) { more() }
            }
        }
    }
}

@Composable
fun SearchScreen(app: AppState, nav: (Route) -> Unit) {
    var query by remember { mutableStateOf("") }
    var results by remember { mutableStateOf<List<Item>>(emptyList()) }
    var searching by remember { mutableStateOf(false) }

    LaunchedEffect(query) {
        val q = query.trim()
        val api = app.api
        if (q.length < 2 || api == null) {
            results = emptyList()
            return@LaunchedEffect
        }
        delay(350)
        searching = true
        results = try {
            api.search(q)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            emptyList()
        }
        searching = false
    }

    Column(Modifier.fillMaxSize()) {
        OutlinedTextField(
            value = query,
            onValueChange = { query = it },
            singleLine = true,
            placeholder = { Text("Movies, shows, episodes") },
            modifier = Modifier
                .fillMaxWidth()
                .padding(16.dp),
        )
        when {
            query.trim().length < 2 -> CenterNote("Search your Plex libraries")
            results.isEmpty() && !searching -> CenterNote("No results for “$query”")
        }
        LazyVerticalGrid(
            columns = GridCells.Adaptive(110.dp),
            contentPadding = PaddingValues(16.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            items(results, key = { it.ratingKey }) { item ->
                PosterCard(app, item, width = 120) { nav(Route.Detail(item.detailKey)) }
            }
        }
    }
}

@Composable
private fun CenterNote(text: String) {
    Text(
        text, color = Muted, textAlign = TextAlign.Center,
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 60.dp),
    )
}

// ---------- Live TV ----------

@Composable
fun FavouriteStar(app: AppState, ch: LiveChannel) {
    val on = ch.id in app.favouriteChannels
    IconButton(onClick = { app.toggleFavourite(ch.id) }, Modifier.tvFocus(CircleShape)) {
        Icon(
            if (on) Icons.Filled.Star else Icons.Filled.StarBorder,
            if (on) "Remove ${ch.title} from favourites" else "Add ${ch.title} to favourites",
            tint = if (on) Brand else Muted,
        )
    }
}

@Composable
fun LiveTvScreen(app: AppState) {
    var channels by remember { mutableStateOf<List<LiveChannel>>(emptyList()) }
    var loading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }

    suspend fun load() {
        val api = app.api ?: return
        loading = true
        try {
            channels = api.liveChannels()
            error = null
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            error = e.message
        } finally {
            loading = false
        }
    }
    LaunchedEffect(app.server, app.refreshTick) { load() }

    LazyColumn(contentPadding = PaddingValues(bottom = 16.dp)) {
        item {
            Column(
                Modifier.padding(start = 16.dp, end = 16.dp, top = 20.dp, bottom = 8.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Text("Live TV", fontSize = 32.sp, fontWeight = FontWeight.ExtraBold)
                Text("From your tuner · guide for the next 4 hours", fontSize = 13.sp, color = Muted)
            }
        }
        if (loading && channels.isEmpty()) {
            item {
                Box(
                    Modifier
                        .fillMaxWidth()
                        .height(200.dp),
                    contentAlignment = Alignment.Center,
                ) { CircularProgressIndicator(color = Brand) }
            }
        }
        error?.let { e -> item { ErrorBox(e) { load() } } }
        val shown = if (app.onlyFavourites) channels.filter { it.id in app.favouriteChannels } else channels
        if (channels.isNotEmpty()) {
            item {
                Row(Modifier.padding(horizontal = 16.dp, vertical = 6.dp)) {
                    Chip("★ Favourites only", app.onlyFavourites) { app.toggleOnlyFavourites() }
                }
                if (shown.isEmpty()) CenterNote("No favourites yet. Turn this off and choose the star beside a channel.")
            }
        }
        items(shown, key = { it.dvrKey + "|" + it.id }) { ch ->
            Row(verticalAlignment = Alignment.CenterVertically) {
            Row(
                Modifier
                    .weight(1f)
                    .tvFocus()
                    .clickable { app.playLive(ch, channels) }
                    .padding(start = 16.dp, end = 8.dp, top = 14.dp, bottom = 14.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                PlexImage(app, ch.thumb, 160, 110, Modifier.size(64.dp, 44.dp).clip(RoundedCornerShape(10.dp)))
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        if (ch.number.isNotEmpty()) Text(ch.number, fontSize = 12.sp, color = Muted, fontFamily = FontFamily.Monospace)
                        Text(ch.title, fontWeight = FontWeight.Bold, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    val now = ch.now
                    if (now != null) {
                        Text(now.title, fontSize = 14.sp, color = Color(0xFFE5E5E5), maxLines = 1, overflow = TextOverflow.Ellipsis)
                        ProgressLine(
                            now.progress(),
                            Modifier
                                .widthIn(max = 180.dp)
                                .padding(vertical = 2.dp),
                        )
                        ch.next?.let { Text("Next: ${it.title}", fontSize = 12.sp, color = Muted, maxLines = 1, overflow = TextOverflow.Ellipsis) }
                    } else {
                        Text("No guide information", fontSize = 12.sp, color = Muted)
                    }
                }
                Box(
                    Modifier
                        .size(44.dp)
                        .clip(CircleShape)
                        .background(Color(0xFF1F1F1F)),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(Icons.Filled.PlayArrow, "Watch", tint = Color.White, modifier = Modifier.size(22.dp))
                }
            }
            FavouriteStar(app, ch)
            }
            HorizontalDivider(color = Color(0xFF1F1F1F))
        }
    }
}

// ---------- Downloads, more ----------

@Composable
fun DownloadsScreen(app: AppState) {
    val scope = rememberCoroutineScope()
    val dl = app.downloads
    LazyColumn(contentPadding = PaddingValues(bottom = 16.dp)) {
        item {
            Text("Downloads", fontSize = 26.sp, fontWeight = FontWeight.Black, modifier = Modifier.padding(16.dp))
            Text(
                "Using ${android.text.format.Formatter.formatShortFileSize(LocalContext.current, dl.usedBytes)} on this phone",
                fontSize = 12.sp, color = Muted, modifier = Modifier.padding(horizontal = 16.dp),
            )
        }
        if (dl.records.isEmpty()) {
            item { CenterNote("Nothing downloaded yet. Tap the download icon on a movie or episode.") }
        }
        dl.lastError?.let { e -> item { Text(e, color = Color(0xFFFF6B6B), modifier = Modifier.padding(16.dp)) } }
        items(dl.records, key = { it.item.ratingKey }) { r ->
            val item = r.item
            val state = dl.state(item)
            Row(
                Modifier
                    .fillMaxWidth()
                    .tvFocus()
                    .clickable(enabled = state is Downloads.State.Done) { scope.launch { app.play(item) } }
                    .padding(horizontal = 16.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                PlexImage(app, item.landscapePath, 240, 136, Modifier.size(120.dp, 68.dp).clip(RoundedCornerShape(4.dp)))
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(
                        if (item.type == "episode") "${item.displayTitle} · ${item.episodeLabel}" else item.title,
                        fontWeight = FontWeight.SemiBold, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
                    )
                    if (state is Downloads.State.Downloading) {
                        Text("Downloading ${(state.progress * 100).toInt()}%", fontSize = 12.sp, color = Muted)
                        ProgressLine(state.progress)
                    } else {
                        Text(formatDuration(item.duration), fontSize = 12.sp, color = Muted)
                    }
                }
                IconButton(onClick = { dl.delete(item.ratingKey) }) {
                    Icon(if (state is Downloads.State.Downloading) Icons.Filled.Close else Icons.Filled.Delete, "Remove")
                }
            }
        }
    }
}

@Composable
fun MoreScreen(app: AppState, nav: (Route) -> Unit) {
    val scope = rememberCoroutineScope()
    var sections by remember { mutableStateOf<List<Section>>(emptyList()) }
    var connecting by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(app.server) {
        app.api?.let { api -> runCatching { api.sections() }.getOrNull()?.let { sections = it } }
        runCatching { app.loadServers() }
    }

    val libraries = sections.filter { it.type == "movie" || it.type == "show" }

    LazyColumn(
        contentPadding = PaddingValues(top = 20.dp, bottom = 24.dp),
        verticalArrangement = Arrangement.spacedBy(20.dp),
    ) {
        item { Text("More", fontSize = 32.sp, fontWeight = FontWeight.ExtraBold, modifier = Modifier.padding(horizontal = 16.dp)) }
        if (libraries.isNotEmpty()) {
            item {
                Group("Libraries") {
                    libraries.forEachIndexed { i, s ->
                        GroupRow(
                            s.title,
                            if (s.type == "movie") Icons.Filled.Movie else Icons.Filled.Tv,
                            divider = i < libraries.lastIndex,
                        ) { nav(Route.Library(s)) }
                    }
                }
            }
        }
        item {
            Group("Profile") {
                Row(
                    Modifier
                        .fillMaxWidth()
                        .heightIn(min = 60.dp)
                        .padding(horizontal = 14.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Box(
                        Modifier
                            .size(36.dp)
                            .clip(RoundedCornerShape(8.dp))
                            .background(Brand),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(app.profileInitials, color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.Bold)
                    }
                    Column {
                        Text(app.profileName.ifEmpty { "Plex account" }, fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
                        Text("Current profile", fontSize = 12.sp, color = Muted)
                    }
                }
                GroupDivider()
                GroupRow("Switch profile", Icons.Filled.People, divider = false) { app.switchProfile() }
            }
        }
        item {
            Group("Server") {
                app.servers.forEach { s ->
                    val active = s.clientIdentifier == app.server?.machineId
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .tvFocus(RectangleShape)
                            .clickable {
                                scope.launch {
                                    connecting = s.clientIdentifier
                                    app.use(s)
                                    connecting = null
                                }
                            }
                            .heightIn(min = 52.dp)
                            .padding(horizontal = 14.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(14.dp),
                    ) {
                        Icon(Icons.Filled.Dns, null, tint = Color.White, modifier = Modifier.size(22.dp))
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                            Text(s.name, fontSize = 16.sp)
                            if (!s.owned) Text("Shared with you", fontSize = 12.sp, color = Muted)
                            val conn = app.server
                            if (active && conn != null) {
                                Text(
                                    "Connected via ${Uri.parse(conn.baseUrl).host}",
                                    fontSize = 12.sp, color = Muted, fontFamily = FontFamily.Monospace,
                                )
                            }
                        }
                        when {
                            connecting == s.clientIdentifier -> CircularProgressIndicator(Modifier.size(20.dp), color = Brand, strokeWidth = 2.dp)
                            active -> Icon(Icons.Filled.Check, "Connected", tint = Color(0xFF22C55E))
                        }
                    }
                    GroupDivider()
                }
                GroupRow("Reconnect", Icons.Filled.Refresh, divider = false, chevron = false) { scope.launch { app.reconnect() } }
            }
        }
        if (!app.isTv) {
            item {
                Group("Player") {
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .toggleable(value = app.levelBars, role = androidx.compose.ui.semantics.Role.Switch) { app.toggleLevelBars() }
                            .heightIn(min = 60.dp)
                            .padding(horizontal = 14.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        Column(Modifier.weight(1f)) {
                            Text("Brightness and volume bars", fontSize = 16.sp)
                            Text("Turn off if you keep touching them by accident.", fontSize = 12.sp, color = Muted)
                        }
                        androidx.compose.material3.Switch(checked = app.levelBars, onCheckedChange = null)
                    }
                }
            }
        }
        item { UpdateSection(app) }
        item {
            Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Row(
                    Modifier
                        .tvFocus()
                        .clickable { app.signOut() }
                        .heightIn(min = 44.dp)
                        .padding(horizontal = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Icon(Icons.AutoMirrored.Filled.Logout, null, tint = Color(0xFFFF5A5F), modifier = Modifier.size(20.dp))
                    Text("Sign out", color = Color(0xFFFF5A5F), fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
                }
                Text(
                    "PlexFlix · unofficial Plex client", fontSize = 12.sp, color = Color(0xFF8F8F8F),
                    modifier = Modifier.padding(horizontal = 4.dp),
                )
            }
        }
    }
}

/** A titled, rounded card of rows, as on the More screen of the wireframe. */
@Composable
internal fun Group(title: String, content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        GroupTitle(title)
        Column(
            Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(12.dp))
                .background(GroupBg),
            content = content,
        )
    }
}

@Composable
internal fun GroupTitle(title: String) {
    Text(
        title.uppercase(), fontSize = 12.sp, fontWeight = FontWeight.Bold, letterSpacing = 1.sp, color = Muted,
        modifier = Modifier.padding(horizontal = 4.dp),
    )
}

@Composable
private fun GroupDivider() {
    HorizontalDivider(Modifier.padding(start = 50.dp), color = Color(0xFF262626))
}

@Composable
private fun GroupRow(
    title: String,
    icon: ImageVector,
    divider: Boolean = true,
    chevron: Boolean = true,
    onClick: () -> Unit,
) {
    Row(
        Modifier
            .fillMaxWidth()
            .tvFocus(RectangleShape)
            .clickable(onClick = onClick)
            .heightIn(min = 52.dp)
            .padding(start = 14.dp, end = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Icon(icon, null, tint = Color.White, modifier = Modifier.size(22.dp))
        Text(
            title, fontSize = 16.sp, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        if (chevron) Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = Color(0xFF8F8F8F))
    }
    if (divider) GroupDivider()
}
