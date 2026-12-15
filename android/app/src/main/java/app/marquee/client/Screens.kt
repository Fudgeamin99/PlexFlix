package app.marquee.client

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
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
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.PlayCircle
import androidx.compose.material.icons.filled.Refresh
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
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private val Muted = Color(0xFFA3A3A3)

// ---------- Shared pieces ----------

/** White outline on whatever the TV remote has selected (phones never show it). Put it before clickable. */
fun Modifier.tvFocus(shape: Shape = RoundedCornerShape(6.dp)): Modifier = composed {
    var focused by remember { mutableStateOf(false) }
    this
        .onFocusChanged { focused = it.isFocused || it.hasFocus }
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
            .tvFocus()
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

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun LandscapeCard(app: AppState, item: Item, onClick: () -> Unit, onLongClick: () -> Unit) {
    Column(
        Modifier
            .width(200.dp)
            .tvFocus()
            .combinedClickable(onClick = onClick, onLongClick = onLongClick),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Box(
            Modifier
                .size(200.dp, 112.dp)
                .clip(RoundedCornerShape(6.dp)),
        ) {
            PlexImage(app, item.landscapePath, 400, 224, Modifier.fillMaxSize())
            Icon(Icons.Filled.PlayCircle, null, tint = Color.White.copy(alpha = 0.9f), modifier = Modifier.align(Alignment.Center).size(40.dp))
            item.progress?.let { ProgressLine(it, Modifier.align(Alignment.BottomCenter)) }
        }
        Text(item.displayTitle, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(item.cardSubtitle, fontSize = 12.sp, color = Muted, maxLines = 1)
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
        if (app.isTv && code != null) {
            Text("On your phone or computer, go to", color = Muted)
            Text("plex.tv/link", fontSize = 28.sp, fontWeight = FontWeight.Bold)
            Text("and enter this code", color = Muted)
            Text(code, fontSize = 48.sp, fontWeight = FontWeight.Black, color = Brand, letterSpacing = 8.sp)
        }
        if (waiting) {
            CircularProgressIndicator(color = Brand)
            Text("Waiting for you to sign in to Plex…", color = Muted)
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
fun HomeScreen(app: AppState, nav: (Route) -> Unit) {
    val scope = rememberCoroutineScope()
    var sections by remember { mutableStateOf<List<Section>>(emptyList()) }
    var selected by remember { mutableStateOf<String?>(null) }
    var hubs by remember { mutableStateOf<List<Hub>>(emptyList()) }
    var error by remember { mutableStateOf<String?>(null) }
    var loading by remember { mutableStateOf(true) }
    var menu by remember { mutableStateOf(false) }

    suspend fun load() {
        val api = app.api ?: return
        loading = true
        try {
            if (sections.isEmpty()) sections = api.sections()
            hubs = api.homeHubs(selected)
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

    LazyColumn(
        contentPadding = PaddingValues(bottom = 24.dp),
        verticalArrangement = Arrangement.spacedBy(22.dp),
    ) {
        item {
            Row(
                Modifier.padding(start = 16.dp, end = 4.dp, top = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Wordmark()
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
            }
            LaunchedEffect(Unit) { if (app.servers.isEmpty()) runCatching { app.loadServers() } }
        }
        item {
            LazyRow(
                contentPadding = PaddingValues(horizontal = 16.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                item { Chip("All", selected == null) { selected = null } }
                items(sections.filter { it.type == "movie" || it.type == "show" }, key = { it.key }) { s ->
                    Chip(s.title, selected == s.key) { selected = s.key }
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
        hero?.let { h -> item { Hero(app, h, nav) } }
        items(hubs) { hub -> HubRow(app, hub, nav) }
    }
}

@Composable
private fun Chip(title: String, on: Boolean, onClick: () -> Unit) {
    Box(
        Modifier
            .clip(RoundedCornerShape(16.dp))
            .then(if (on) Modifier.background(Color.White) else Modifier.border(1.dp, Color.Gray, RoundedCornerShape(16.dp)))
            .tvFocus(RoundedCornerShape(16.dp))
            .clickable(onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 7.dp),
    ) {
        Text(title, color = if (on) Color.Black else Color.White, fontSize = 14.sp, fontWeight = if (on) FontWeight.SemiBold else FontWeight.Normal)
    }
}

@Composable
private fun Hero(app: AppState, item: Item, nav: (Route) -> Unit) {
    val scope = rememberCoroutineScope()
    Box(
        Modifier
            .padding(horizontal = 16.dp)
            .fillMaxWidth()
            .height(480.dp)
            .clip(RoundedCornerShape(12.dp)),
    ) {
        PlexImage(app, item.posterPath, 760, 1140, Modifier.fillMaxSize())
        Box(
            Modifier
                .fillMaxSize()
                .background(Brush.verticalGradient(0.45f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.92f))),
        )
        Column(
            Modifier
                .align(Alignment.BottomCenter)
                .padding(16.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text(item.displayTitle, fontSize = 24.sp, fontWeight = FontWeight.Black, textAlign = TextAlign.Center)
            Text(item.metaLine, fontSize = 12.sp, color = Color(0xFFCCCCCC))
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Button(
                    onClick = { scope.launch { app.play(item) } },
                    modifier = Modifier
                        .weight(1f)
                        .height(44.dp),
                    shape = RoundedCornerShape(6.dp),
                    colors = ButtonDefaults.buttonColors(containerColor = Color.White, contentColor = Color.Black),
                ) {
                    Icon(Icons.Filled.PlayArrow, null)
                    Text("Play", fontWeight = FontWeight.Bold)
                }
                Button(
                    onClick = { nav(Route.Detail(item.detailKey)) },
                    modifier = Modifier
                        .weight(1f)
                        .height(44.dp),
                    shape = RoundedCornerShape(6.dp),
                    colors = ButtonDefaults.buttonColors(containerColor = Color.White.copy(alpha = 0.2f), contentColor = Color.White),
                ) {
                    Icon(Icons.Filled.Info, null)
                    Spacer(Modifier.width(6.dp))
                    Text("More info", fontWeight = FontWeight.Bold)
                }
            }
        }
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
                    PosterCard(app, item) { nav(Route.Detail(item.detailKey)) }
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
    val scope = rememberCoroutineScope()

    fun more() {
        val api = app.api ?: return
        if (loading || items.size >= total) return
        loading = true
        scope.launch {
            try {
                val (page, t) = api.sectionItems(section.key, items.size, 60)
                items = items + page
                total = if (page.isEmpty()) items.size else t
            } catch (_: Exception) {
            }
            loading = false
        }
    }
    LaunchedEffect(section.key) { if (items.isEmpty()) more() }

    Column {
        BackBar(section.title, onBack)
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
            Text("Live TV", fontSize = 26.sp, fontWeight = FontWeight.Black, modifier = Modifier.padding(16.dp))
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
        items(channels, key = { it.dvrKey + "|" + it.id }) { ch ->
            Row(
                Modifier
                    .fillMaxWidth()
                    .tvFocus()
                    .clickable { app.playLive(ch, channels) }
                    .padding(horizontal = 16.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                PlexImage(app, ch.thumb, 160, 100, Modifier.size(64.dp, 40.dp).clip(RoundedCornerShape(4.dp)))
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        if (ch.number.isNotEmpty()) Text(ch.number, fontSize = 12.sp, color = Muted)
                        Text(ch.title, fontWeight = FontWeight.SemiBold, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    val now = ch.now
                    if (now != null) {
                        Text(now.title, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        ProgressLine(now.progress(), Modifier.widthIn(max = 160.dp))
                        ch.next?.let { Text("Next: ${it.title}", fontSize = 12.sp, color = Muted, maxLines = 1) }
                    } else {
                        Text("No guide information", fontSize = 12.sp, color = Muted)
                    }
                }
                Icon(Icons.Filled.PlayCircle, "Watch", tint = Brand)
            }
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

    LazyColumn(contentPadding = PaddingValues(bottom = 16.dp)) {
        item { Text("More", fontSize = 26.sp, fontWeight = FontWeight.Black, modifier = Modifier.padding(16.dp)) }
        item { Header("Libraries") }
        items(sections.filter { it.type == "movie" || it.type == "show" }, key = { it.key }) { s ->
            MoreRow(s.title, if (s.type == "movie") Icons.Filled.Movie else Icons.Filled.Tv) { nav(Route.Library(s)) }
        }
        item { Header("Profile") }
        item { MoreRow(app.profileName.ifEmpty { "Plex account" }, null) {} }
        item { MoreRow("Switch profile", null) { app.switchProfile() } }
        item { Header("Server") }
        items(app.servers, key = { it.clientIdentifier }) { s ->
            Row(
                Modifier
                    .fillMaxWidth()
                    .tvFocus()
                    .clickable {
                        scope.launch {
                            connecting = s.clientIdentifier
                            app.use(s)
                            connecting = null
                        }
                    }
                    .heightIn(min = 48.dp)
                    .padding(horizontal = 16.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(Modifier.weight(1f)) {
                    Text(s.name)
                    if (!s.owned) Text("Shared with you", fontSize = 12.sp, color = Muted)
                }
                when {
                    connecting == s.clientIdentifier -> CircularProgressIndicator(Modifier.size(20.dp), color = Brand, strokeWidth = 2.dp)
                    s.clientIdentifier == app.server?.machineId -> Icon(Icons.Filled.Check, null, tint = Brand)
                }
            }
        }
        item {
            app.server?.let {
                Text(
                    "Connected via ${android.net.Uri.parse(it.baseUrl).host}", fontSize = 12.sp, color = Muted,
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp),
                )
            }
            MoreRow("Reconnect", null) { scope.launch { app.reconnect() } }
        }
        item { Header("") }
        item {
            Text(
                "Sign out", color = Color(0xFFFF6B6B),
                modifier = Modifier
                    .fillMaxWidth()
                    .tvFocus()
                    .clickable { app.signOut() }
                    .padding(16.dp),
            )
            UpdateSection(app)
            Text("PlexFlix · unofficial Plex client", fontSize = 12.sp, color = Muted, modifier = Modifier.padding(16.dp))
        }
    }
}

@Composable
private fun Header(text: String) {
    Text(
        text.uppercase(), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Muted,
        modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 20.dp, bottom = 6.dp),
    )
}

@Composable
private fun MoreRow(title: String, icon: androidx.compose.ui.graphics.vector.ImageVector?, onClick: () -> Unit) {
    Row(
        Modifier
            .fillMaxWidth()
            .tvFocus()
            .clickable(onClick = onClick)
            .heightIn(min = 48.dp)
            .padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        icon?.let { Icon(it, null, tint = Muted) }
        Text(title)
    }
}
