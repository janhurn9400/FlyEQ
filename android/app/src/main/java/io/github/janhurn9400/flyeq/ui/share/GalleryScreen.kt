package io.github.janhurn9400.flyeq.ui.share

import io.github.janhurn9400.flyeq.ui.fadesUnderBar
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.material3.TextField
import io.github.janhurn9400.flyeq.ui.cardShape
import io.github.janhurn9400.flyeq.ui.ConnectedChoice
import io.github.janhurn9400.flyeq.ui.MenuAction
import io.github.janhurn9400.flyeq.ui.ExpressiveMenu
import androidx.compose.material.icons.rounded.FilterList
import io.github.janhurn9400.flyeq.ui.IconButton
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import io.github.janhurn9400.flyeq.race.from
import io.github.janhurn9400.flyeq.race.CustomEQ
import io.github.janhurn9400.flyeq.race.ranked
import io.github.janhurn9400.flyeq.race.SoundMatch
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.material.icons.rounded.LibraryMusic
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.Brush
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.Groups
import androidx.compose.material.icons.rounded.Verified
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Surface
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import io.github.janhurn9400.flyeq.ui.paneColor
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CloudOff
import androidx.compose.material.icons.rounded.GridView
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material3.FilterChip
import io.github.janhurn9400.flyeq.race.CloneModel
import io.github.janhurn9400.flyeq.race.CloneModels
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItem
import androidx.compose.material3.LoadingIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import io.github.janhurn9400.flyeq.ui.TextButton
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.AirohaPEQ
import io.github.janhurn9400.flyeq.race.PresetGallery
import io.github.janhurn9400.flyeq.race.SharedPreset
import io.github.janhurn9400.flyeq.race.displayBands
import io.github.janhurn9400.flyeq.ui.BackTopBar
import io.github.janhurn9400.flyeq.ui.MiniCurve
import io.github.janhurn9400.flyeq.ui.miniFreqs
import io.github.janhurn9400.flyeq.ui.transparentItem
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

/** Loads the gallery over HTTPS from GitHub and keeps the last copy for offline use. Mirror of GalleryLoader (iOS). */
private object GalleryLoader {
    sealed interface State {
        data object Loading : State
        data class Loaded(val gallery: PresetGallery, val offline: Boolean) : State
        data object Failed : State
    }

    private fun cache(context: Context) = File(context.cacheDir, "gallery-index.json")

    fun cached(context: Context): PresetGallery? =
        runCatching { PresetGallery.parse(cache(context).readBytes()) }.getOrNull()

    suspend fun load(context: Context): State = withContext(Dispatchers.IO) {
        // Debug builds: a local index (cache/gallery-test.json) instead of the download, to try entries before they
        // are published.
        if (io.github.janhurn9400.flyeq.BuildConfig.DEBUG) {
            File(context.cacheDir, "gallery-test.json").takeIf { it.exists() }
                ?.let { f -> runCatching { PresetGallery.parse(f.readBytes()) }.getOrNull() }
                ?.let { return@withContext State.Loaded(it, offline = false) }
        }
        runCatching {
            val c = URL(PresetGallery.URL).openConnection() as HttpURLConnection
            c.connectTimeout = 15_000
            c.readTimeout = 15_000
            c.useCaches = false
            c.setRequestProperty("User-Agent", "FlyEQ")
            try {
                check(c.responseCode == 200)
                val data = c.inputStream.use { it.readUpTo(PresetGallery.MAX_FILE_SIZE + 1) }
                val gallery = PresetGallery.parse(data)
                runCatching { cache(context).writeBytes(data) }
                State.Loaded(gallery, offline = false)
            } finally {
                c.disconnect()
            }
        }.getOrElse { cached(context)?.let { State.Loaded(it, offline = true) } ?: State.Failed }
    }
}

/** Community EQs to browse, listen to and add. A tap opens the usual import preview, which asks before storing. */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun GalleryScreen(model: AppModel, onBack: () -> Unit, onFindSound: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val custom by model.customEQs.collectAsStateWithLifecycle()
    var state by remember { mutableStateOf(GalleryLoader.cached(context)?.let { GalleryLoader.State.Loaded(it, false) } ?: GalleryLoader.State.Loading) }
    var refreshing by remember { mutableStateOf(false) }
    var query by rememberSaveable { mutableStateOf("") }
    val stock by model.stockCurves.collectAsStateWithLifecycle()
    // Newest first, or closest to the user's own sound first (kept like the iPhone's setting).
    val ui = remember { context.getSharedPreferences("ui", 0) }
    var bestMatch by remember { mutableStateOf(ui.getBoolean("gallery.bestMatch", false)) }
    // Every EQ, or only those made on the user's model or on the same factory tuning.
    var mineOnly by remember { mutableStateOf(ui.getBoolean("gallery.mine", false)) }
    var filter by remember { mutableStateOf(false) }
    fun showMine(on: Boolean) { mineOnly = on; ui.edit().putBoolean("gallery.mine", on).apply() }
    val picked by model.cloneModels.collectAsStateWithLifecycle()
    val buds by model.buds.collectAsStateWithLifecycle()
    val myModel = remember(picked, buds.chip) { model.myModel() }
    // The user's own sound: the newest EQ "Find My Sound" made, as it is now (adjustments included).
    val mine = remember(custom) {
        custom.filter { it.found != null }.maxByOrNull { it.found!!.date }?.let { SoundMatch.Sound(it.bands, it.base) }
    }
    LaunchedEffect(Unit) { state = GalleryLoader.load(context) }

    val scroll = TopAppBarDefaults.pinnedScrollBehavior()
    Scaffold(Modifier.nestedScroll(scroll.nestedScrollConnection), containerColor = Color.Transparent,
        topBar = { BackTopBar(stringResource(R.string.gallery_title), onBack, scroll) {
            Box {
                IconButton({ filter = true }) {
                    Icon(Icons.Rounded.FilterList, stringResource(R.string.gallery_filter),
                        tint = if (mineOnly) MaterialTheme.colorScheme.primary else androidx.compose.material3.LocalContentColor.current)
                }
                ExpressiveMenu(filter, { filter = false }, listOf(listOf(
                    MenuAction(stringResource(R.string.gallery_all), Icons.Rounded.GridView, selected = !mineOnly) { showMine(false) },
                    MenuAction(stringResource(R.string.gallery_my_earbuds), io.github.janhurn9400.flyeq.ui.budsIcon(model), selected = mineOnly) { showMine(true) },
                )))
            }
        } }) { padding ->
        when (val s = state) {
            GalleryLoader.State.Loading -> Box(Modifier.fillMaxSize().padding(padding), Alignment.Center) { LoadingIndicator() }
            GalleryLoader.State.Failed -> Column(Modifier.fillMaxSize().padding(padding).padding(32.dp), Arrangement.Center,
                Alignment.CenterHorizontally) {
                Icon(Icons.Rounded.CloudOff, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
                Text(stringResource(R.string.gallery_unavailable), style = MaterialTheme.typography.titleMedium,
                    modifier = Modifier.padding(top = 12.dp))
                Text(stringResource(R.string.gallery_unavailable_detail), color = MaterialTheme.colorScheme.onSurfaceVariant,
                    style = MaterialTheme.typography.bodyMedium, modifier = Modifier.padding(top = 4.dp))
                TextButton({ state = GalleryLoader.State.Loading; scope.launch { state = GalleryLoader.load(context) } }) {
                    Text(stringResource(R.string.try_again))
                }
            }
            is GalleryLoader.State.Loaded -> PullToRefreshBox(
                isRefreshing = refreshing,
                onRefresh = { refreshing = true; scope.launch { state = GalleryLoader.load(context); refreshing = false } },
                modifier = Modifier.fillMaxSize().padding(top = padding.calculateTopPadding()),
            ) {
                // How far each entry is from the user's sound (dB); none without a sound or an unknown factory tuning.
                val distances = remember(s.gallery, mine, stock) {
                    if (mine == null) emptyMap() else s.gallery.entries.mapNotNull { e ->
                        val eq = CustomEQ.from(e.preset)
                        SoundMatch.distance(mine, SoundMatch.Sound(eq.bands, eq.base), stock)?.let { e.id to it }
                    }.toMap()
                }
                val entries = remember(s.gallery, query, bestMatch, distances, mineOnly, myModel, stock) {
                    val found = PresetGallery(s.gallery.search(query).filter { !mineOnly || it.preset.isMadeFor(myModel, stock) })
                    if (bestMatch) found.ranked(distances) else found.entries
                }
                LazyVerticalGrid(
                    columns = GridCells.Adaptive(160.dp),
                    contentPadding = PaddingValues(16.dp, 4.dp, 16.dp, padding.calculateBottomPadding() + 24.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    modifier = Modifier.fillMaxSize().fadesUnderBar(scroll),
                ) {
                    item(span = { GridItemSpan(maxLineSpan) }) {
                        // Material's search field: a filled pill.
                        TextField(query, { query = it }, Modifier.fillMaxWidth(), singleLine = true, shape = CircleShape,
                            colors = TextFieldDefaults.colors(focusedContainerColor = paneColor(), unfocusedContainerColor = paneColor(),
                                focusedIndicatorColor = Color.Transparent, unfocusedIndicatorColor = Color.Transparent),
                            leadingIcon = { Icon(Icons.Rounded.Search, null) },
                            placeholder = { Text(stringResource(R.string.gallery_search)) })
                    }
                    item(span = { GridItemSpan(maxLineSpan) }) {
                        ConnectedChoice(listOf(stringResource(R.string.gallery_newest), stringResource(R.string.gallery_best_match)),
                            if (bestMatch) 1 else 0) {
                            bestMatch = it == 1
                            ui.edit().putBoolean("gallery.bestMatch", bestMatch).apply()
                        }
                    }
                    if (bestMatch && mine == null) item(span = { GridItemSpan(maxLineSpan) }) {
                        FindMySoundHint(onFindSound)
                    }
                    if (mineOnly) item(span = { GridItemSpan(maxLineSpan) }) {
                        io.github.janhurn9400.flyeq.ui.ModelQuestion(model)
                    }
                    if (mineOnly) item(span = { GridItemSpan(maxLineSpan) }) {
                        MineHint(CloneModels.model(myModel), stock.isEmpty()) { showMine(false) }
                    }
                    if (s.offline) item(span = { GridItemSpan(maxLineSpan) }) {
                        Text(stringResource(R.string.gallery_offline), style = MaterialTheme.typography.labelMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    if (entries.isEmpty()) item(span = { GridItemSpan(maxLineSpan) }) {
                        Text(stringResource(if (mineOnly && query.isEmpty()) R.string.gallery_none_mine else R.string.gallery_no_match), color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(vertical = 32.dp), textAlign = TextAlign.Center)
                    }
                    items(entries, key = { it.id }) { e ->
                        GalleryTile(e, matches = (distances[e.id] ?: Double.MAX_VALUE) <= SoundMatch.CLOSE,
                            mine = e.preset.isMadeFor(myModel, stock),
                            modifier = Modifier.animateItem()) { model.showIncoming(e.preset) }
                    }
                    item(span = { GridItemSpan(maxLineSpan) }) {
                        Text(stringResource(R.string.gallery_footer) + "\n\n" + stringResource(R.string.gallery_share_hint),
                            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(horizontal = 4.dp))
                    }
                }
            }
        }
    }
}

/** A tile: badge (community or FlyEQ), the curve, name, what it is for, and who shared it. */
@Composable
private fun GalleryTile(entry: PresetGallery.Entry, matches: Boolean, mine: Boolean, enabled: Boolean = true, modifier: Modifier, onClick: () -> Unit) {
    val preset = entry.preset
    val db = remember(preset) { AirohaPEQ.responseDB(preset.displayBands, miniFreqs).toList() }
    val dark = io.github.janhurn9400.flyeq.ui.LocalAppLook.current.dark
    // Same light as the simple EQ's blob: a soft cyan–violet–pink glow, turned a little differently per tile.
    val turn = remember(entry.id) { (entry.id.fold(0) { h, c -> (h * 31 + c.code) and 0xFFFF } % 360).toFloat() }
    Card(onClick = onClick, enabled = enabled, modifier = modifier.fillMaxWidth(), shape = RoundedCornerShape(22.dp),
        colors = CardDefaults.cardColors(containerColor = baseColor(dark).copy(alpha = if (dark) 0.7f else 0.8f))) {
        Box {
        androidx.compose.foundation.Canvas(Modifier.matchParentSize().graphicsLayer {
            renderEffect = androidx.compose.ui.graphics.BlurEffect(26.dp.toPx(), 26.dp.toPx(), androidx.compose.ui.graphics.TileMode.Decal)
            alpha = if (dark) 0.42f else 0.5f
        }) {
            val c = androidx.compose.ui.geometry.Offset(size.width / 2, size.height * 0.4f)
            rotate(turn, pivot = c) {
                drawOval(Brush.sweepGradient(io.github.janhurn9400.flyeq.ui.GLOW, c),
                    topLeft = androidx.compose.ui.geometry.Offset(size.width * 0.025f, size.height * 0.1f),
                    size = androidx.compose.ui.geometry.Size(size.width * 0.95f, size.height * 0.6f))
            }
        }
        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                val community = !entry.official
                val tint = if (community) MaterialTheme.colorScheme.tertiary else MaterialTheme.colorScheme.primary
                Surface(shape = CircleShape, color = tint.copy(alpha = 0.15f)) {
                    Row(Modifier.padding(horizontal = 7.dp, vertical = 3.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(if (community) Icons.Rounded.Groups else Icons.Rounded.Verified, null, Modifier.size(12.dp), tint = tint)
                        Text(if (community) stringResource(R.string.gallery_community) else "FlyEQ",
                            style = MaterialTheme.typography.labelSmall, color = tint, modifier = Modifier.padding(start = 4.dp))
                    }
                }
                Spacer(Modifier.weight(1f))
                if (matches) {
                    // In place of the base: the one thing that matters more on a matching tile.
                    val fits = stringResource(R.string.gallery_fits_you_detail)
                    Row(Modifier.semantics(mergeDescendants = true) { contentDescription = fits },
                        verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Rounded.LibraryMusic, null, Modifier.size(14.dp), tint = MaterialTheme.colorScheme.primary)
                        Text(stringResource(R.string.gallery_fits_you), style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.primary, maxLines = 1, modifier = Modifier.padding(start = 3.dp))
                    }
                } else {
                    Text(preset.posterBaseTitle, style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
                }
            }
            MiniCurve(db, MaterialTheme.colorScheme.primary, centered = false, height = 40.dp, modifier = Modifier.fillMaxWidth(),
                brush = Brush.horizontalGradient(listOf(io.github.janhurn9400.flyeq.ui.GLOW[0], io.github.janhurn9400.flyeq.ui.GLOW[2], io.github.janhurn9400.flyeq.ui.GLOW[3])))
            Text(preset.name, style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(entry.description, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                minLines = 3, maxLines = 3, overflow = TextOverflow.Ellipsis)
            entry.preset.origin?.device?.let { device ->
                // Where it was made: on other earbuds the same curve keeps its character but sounds a little different.
                val color = if (mine) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(io.github.janhurn9400.flyeq.ui.budsIcon(CloneModels.model(entry.preset.origin?.model)), null, Modifier.size(14.dp), tint = color)
                    Text(device, style = MaterialTheme.typography.labelMedium, color = color, maxLines = 1,
                        overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(start = 4.dp))
                }
            }
            Text("@${entry.github}", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        }
    }
}

/**
 * "My earbuds": what the filter goes by. Same chip is not enough: earbuds with one chip are often tuned differently, so it
 * takes the same model or exactly the same factory tuning.
 */
@Composable
private fun MineHint(mine: CloneModel?, noTuning: Boolean, onShowAll: () -> Unit) {
    Card(shape = cardShape, colors = CardDefaults.cardColors(containerColor = paneColor())) {
        Row(Modifier.padding(16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Icon(io.github.janhurn9400.flyeq.ui.budsIcon(mine), null, tint = MaterialTheme.colorScheme.primary)
            Column { Text(when {
                mine != null -> stringResource(R.string.gallery_mine_model, mine.name)
                noTuning -> stringResource(R.string.gallery_mine_connect)
                else -> stringResource(R.string.gallery_mine_tuning)
            }, style = MaterialTheme.typography.bodyMedium)
                TextButton(onShowAll, contentPadding = PaddingValues(0.dp)) { Text(stringResource(R.string.gallery_show_all)) }
            }
        }
    }
}

/** "Best match" before there is a sound to match: what it needs, and the way there. */
@Composable
private fun FindMySoundHint(onFindSound: () -> Unit) {
    Card(shape = cardShape, colors = CardDefaults.cardColors(containerColor = paneColor())) {
        Row(Modifier.padding(16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Icon(Icons.Rounded.LibraryMusic, null, tint = MaterialTheme.colorScheme.primary)
            Column {
                Text(stringResource(R.string.gallery_match_hint), style = MaterialTheme.typography.bodyMedium)
                TextButton(onFindSound, contentPadding = PaddingValues(0.dp)) { Text(stringResource(R.string.sound_finder_title)) }
            }
        }
    }
}

/** The row on the Equalizer tab that opens the gallery. */
@Composable
fun GalleryEntryRow(onOpen: () -> Unit) {
    ListItem(
        onClick = onOpen,
        leadingContent = { Icon(Icons.Rounded.GridView, null) },
        trailingContent = { Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null) },
        colors = transparentItem(),
    ) { Text(stringResource(R.string.gallery_title)) }
}

/** "Submit to gallery": asks what the EQ is for, then opens a prefilled GitHub issue; the user creates it there. */
@Composable
fun GallerySubmitDialog(preset: SharedPreset, onDismiss: () -> Unit) {
    val context = LocalContext.current
    var text by rememberSaveable { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.gallery_submit)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(stringResource(R.string.gallery_submit_detail))
                OutlinedTextField(text, { if (it.length <= PresetGallery.MAX_DESCRIPTION) text = it },
                    placeholder = { Text(stringResource(R.string.gallery_submit_placeholder)) }, maxLines = 3)
            }
        },
        confirmButton = {
            TextButton(enabled = PresetGallery.cleanDescription(text).isNotEmpty(), onClick = {
                runCatching { PresetGallery.submission(preset, text) }.getOrNull()?.let {
                    runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(it.url))) }
                }
                onDismiss()
            }) { Text(stringResource(R.string.gallery_submit_continue)) }
        },
        dismissButton = { TextButton(onDismiss) { Text(stringResource(android.R.string.cancel)) } },
    )
}

/** `InputStream.readNBytes` exists only from Android 13 on. */
private fun java.io.InputStream.readUpTo(limit: Int): ByteArray {
    val out = java.io.ByteArrayOutputStream()
    val buffer = ByteArray(8192)
    while (out.size() < limit) {
        val n = read(buffer, 0, minOf(buffer.size, limit - out.size()))
        if (n < 0) break
        out.write(buffer, 0, n)
    }
    return out.toByteArray()
}
