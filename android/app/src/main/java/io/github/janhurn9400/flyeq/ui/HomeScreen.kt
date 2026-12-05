package io.github.janhurn9400.flyeq.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Earbuds
import androidx.compose.material.icons.rounded.Equalizer
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.Terminal
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.ShortNavigationBar
import androidx.compose.material3.ShortNavigationBarItem
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.activity.compose.BackHandler
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.R

private enum class Tab(val title: Int) { OVERVIEW(R.string.tab_overview), EQUALIZER(R.string.tab_equalizer), SETTINGS(R.string.tab_settings) }

/** Three tabs like the iPhone app (overview, equalizer, settings); the debug log opens over them. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun HomeScreen(model: AppModel, onRequestPermission: () -> Unit) {
    var tab by rememberSaveable { mutableIntStateOf(0) }
    var showLog by rememberSaveable { mutableStateOf(false) }
    val snackbar = remember { SnackbarHostState() }
    val error by model.error.collectAsStateWithLifecycle()

    LaunchedEffect(error) {
        val message = error ?: return@LaunchedEffect
        snackbar.showSnackbar(message, withDismissAction = true)
        model.dismissError()
    }

    BackHandler(enabled = showLog) { showLog = false }

    AnimatedContent(targetState = showLog, label = "log") { log ->
        if (log) {
            LogScreen(model, onBack = { showLog = false })
        } else {
            Scaffold(
                snackbarHost = { SnackbarHost(snackbar) },
                bottomBar = {
                    ShortNavigationBar {
                        Tab.entries.forEachIndexed { i, t ->
                            ShortNavigationBarItem(
                                selected = tab == i,
                                onClick = { tab = i },
                                icon = {
                                    Icon(
                                        when (t) {
                                            Tab.OVERVIEW -> Icons.Rounded.Earbuds
                                            Tab.EQUALIZER -> Icons.Rounded.Equalizer
                                            Tab.SETTINGS -> Icons.Rounded.Settings
                                        },
                                        contentDescription = null,
                                    )
                                },
                                label = { Text(stringResource(t.title)) },
                            )
                        }
                    }
                },
            ) { padding ->
                when (Tab.entries[tab]) {
                    Tab.OVERVIEW -> OverviewScreen(model, padding, onRequestPermission, onShowLog = { showLog = true })
                    Tab.EQUALIZER, Tab.SETTINGS -> Placeholder(Tab.entries[tab], padding)
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Placeholder(tab: Tab, padding: PaddingValues) {
    Box(Modifier.fillMaxSize().padding(padding), contentAlignment = Alignment.Center) {
        Text(
            stringResource(R.string.coming_soon),
            style = MaterialTheme.typography.bodyLarge,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(24.dp),
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BackTopBar(title: String, onBack: () -> Unit) {
    TopAppBar(
        title = { Text(title) },
        navigationIcon = {
            IconButton(onClick = onBack) {
                Icon(Icons.AutoMirrored.Rounded.ArrowBack, contentDescription = stringResource(R.string.back))
            }
        },
    )
}

@Composable
fun LogAction(onClick: () -> Unit) {
    IconButton(onClick = onClick) {
        Icon(Icons.Rounded.Terminal, contentDescription = stringResource(R.string.debug_log))
    }
}
