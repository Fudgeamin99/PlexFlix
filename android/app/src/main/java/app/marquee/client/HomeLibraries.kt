package app.marquee.client

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch

/** One library, A to Z, fetched a page at a time as it is scrolled. */
class LibraryPager(val section: Section) {
    var items by mutableStateOf<List<Item>>(emptyList()); private set
    var loading by mutableStateOf(false); private set
    var failed by mutableStateOf(false); private set
    var done by mutableStateOf(false); private set
    private var fetched = 0
    private val seen = HashSet<String>()
    val listState = LazyListState()

    val isEmpty: Boolean get() = done && items.isEmpty()

    fun more(app: AppState) {
        val api = app.api ?: return
        if (loading || done) return
        loading = true
        failed = false
        app.scope.launch {
            try {
                val (page, total) = api.sectionItems(section, LibraryQuery(), fetched, 60)
                fetched += page.size
                // The list can shift between pages if the server adds something meanwhile.
                items = items + page.filter { seen.add(it.ratingKey) }
                done = page.isEmpty() || fetched >= total
            } catch (_: Exception) {
                failed = true
            } finally {
                loading = false
            }
        }
    }
}

/** What Home is showing. Kept outside the screen so coming back from a title returns to the same place. */
class HomeState {
    var sections by mutableStateOf<List<Section>>(emptyList())
    var selected by mutableStateOf<String?>(null); private set
    var hubs by mutableStateOf<List<Hub>>(emptyList())
    val listState = LazyListState()
    private val pagers = HashMap<String, LibraryPager>()

    val libraries: List<Section> get() = sections.filter { it.type == "movie" || it.type == "show" }

    fun pager(s: Section): LibraryPager = pagers.getOrPut(s.key) { LibraryPager(s) }

    fun select(key: String?) {
        if (key == selected) return
        pagers.clear()
        selected = key
    }
}

@Composable
private fun LibraryTitle(section: Section, link: String, nav: (Route) -> Unit) {
    Row(
        Modifier
            .fillMaxWidth()
            .padding(start = 16.dp, end = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            "All ${section.title}", fontWeight = FontWeight.Bold, fontSize = 17.sp,
            maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f),
        )
        Box(
            Modifier
                .tvFocus()
                .clickable { nav(Route.Library(section)) }
                .heightIn(min = 44.dp)
                .padding(horizontal = 10.dp),
            contentAlignment = Alignment.Center,
        ) { Text("$link ›", color = Color(0xFFCCCCCC), fontSize = 13.sp, fontWeight = FontWeight.SemiBold) }
    }
}

@Composable
private fun LoadingOrRetry(app: AppState, pager: LibraryPager, modifier: Modifier) {
    Box(modifier, contentAlignment = Alignment.Center) {
        if (pager.failed) {
            Text(
                "Couldn't load. Try again", color = Color.White, fontSize = 14.sp, fontWeight = FontWeight.SemiBold,
                modifier = Modifier
                    .tvFocus()
                    .clickable { pager.more(app) }
                    .padding(14.dp),
            )
        } else {
            CircularProgressIndicator(Modifier.size(28.dp), color = Brand)
        }
    }
}

/** On "All": one library as a row that scrolls sideways through everything in it. */
@Composable
fun LibraryShelf(app: AppState, pager: LibraryPager, nav: (Route) -> Unit) {
    LaunchedEffect(pager) { if (pager.items.isEmpty()) pager.more(app) }
    Column {
        LibraryTitle(pager.section, "See all", nav)
        LazyRow(
            state = pager.listState,
            contentPadding = PaddingValues(horizontal = 16.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            itemsIndexed(pager.items, key = { _, it -> it.ratingKey }) { i, item ->
                if (i == pager.items.size - 10 || i == pager.items.lastIndex) {
                    LaunchedEffect(pager.items.size) { if (!pager.failed) pager.more(app) }
                }
                PosterCard(app, item, width = if (app.isTv) 120 else 110) { nav(Route.Detail(item.detailKey)) }
            }
            if (!pager.done) item { LoadingOrRetry(app, pager, Modifier.height(180.dp).padding(horizontal = 24.dp)) }
        }
    }
}

/** On one category: everything in that library, as rows of posters inside Home's own list. */
fun LazyListScope.libraryGrid(app: AppState, pager: LibraryPager, width: Int, nav: (Route) -> Unit) {
    val columns = maxOf((width - 22) / 120, 3)
    val card = (width - 32 - 10 * (columns - 1)) / columns
    val rows = pager.items.chunked(columns)
    item(key = "library-title") {
        LaunchedEffect(pager) { if (pager.items.isEmpty()) pager.more(app) }
        LibraryTitle(pager.section, "Sort and filter", nav)
    }
    itemsIndexed(rows, key = { _, row -> "library-" + row.first().ratingKey }) { i, row ->
        if (i == rows.size - 4 || i == rows.lastIndex) {
            LaunchedEffect(pager.items.size) { if (!pager.failed) pager.more(app) }
        }
        Row(Modifier.padding(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            row.forEach { item -> PosterCard(app, item, width = card) { nav(Route.Detail(item.detailKey)) } }
        }
    }
    if (!pager.done) item(key = "library-more") { LoadingOrRetry(app, pager, Modifier.fillMaxWidth().height(80.dp)) }
}
