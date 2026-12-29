package io.github.janhurn9400.flyeq.ui

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.ListItemDefaults
import androidx.compose.foundation.background
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.race.LogEntry
import io.github.janhurn9400.flyeq.race.hex
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** Everything sent and received (RACE frames with a description), newest on top. Selectable for copying. */
@Composable
fun LogScreen(model: AppModel, onBack: () -> Unit) {
    val log by model.log.collectAsStateWithLifecycle()
    val list = rememberLazyListState()
    LaunchedEffect(log.size) { if (list.firstVisibleItemIndex <= 2) list.scrollToItem(0) }
    val time = SimpleDateFormat("HH:mm:ss.SSS", Locale.ROOT)

    // The bar lifts (takes the pane colour) once the list scrolls under it.
    val scroll = androidx.compose.material3.TopAppBarDefaults.pinnedScrollBehavior()
    Scaffold(Modifier.nestedScroll(scroll.nestedScrollConnection),
        topBar = { BackTopBar(stringResource(R.string.debug_log), onBack, scroll) }) { padding ->
        if (log.isEmpty()) {
            Column(Modifier.fillMaxSize().padding(padding), Arrangement.Center, Alignment.CenterHorizontally) {
                Text(stringResource(R.string.log_empty), color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            return@Scaffold
        }
        SelectionContainer {
            LazyColumn(state = list, contentPadding = padding, modifier = Modifier.fillMaxSize().fadesUnderBar(scroll, padding.calculateTopPadding()),
                verticalArrangement = Arrangement.spacedBy(ListItemDefaults.SegmentedGap)) {
                itemsIndexed(log.asReversed(), key = { _, e -> e.id }) { i, e ->
                    Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp).clip(ListItemDefaults.segmentedShapes(i, log.size).shape)
                        .background(paneColor()).padding(horizontal = 16.dp, vertical = 8.dp)) {
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text(time.format(Date(e.time)), style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant)
                            Text(e.direction.name, style = MaterialTheme.typography.labelSmall,
                                color = when (e.direction) {
                                    LogEntry.Direction.TX -> MaterialTheme.colorScheme.primary
                                    LogEntry.Direction.RX -> MaterialTheme.colorScheme.tertiary
                                    LogEntry.Direction.INFO -> MaterialTheme.colorScheme.secondary
                                })
                        }
                        Text(e.text, style = MaterialTheme.typography.bodyMedium)
                        if (e.bytes.isNotEmpty()) {
                            Text(e.bytes.hex(), style = MaterialTheme.typography.bodySmall, fontFamily = FontFamily.Monospace,
                                color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                }
            }
        }
    }
}

