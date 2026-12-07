package io.github.janhurn9400.flyeq.ui

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.core.graphics.drawable.toBitmap

/** A music app installed on this phone, for Find my sound: it needs music playing, so it offers a way there. */
class MusicApp(val name: String, val packageName: String, val icon: ImageBitmap?) {
    fun open(context: Context) {
        context.packageManager.getLaunchIntentForPackage(packageName)
            ?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            ?.let(context::startActivity)
    }

    companion object {
        /** Streaming apps by package (listed in the manifest's `<queries>`), first in this order. */
        private val known = listOf(
            "com.spotify.music", "com.google.android.apps.youtube.music", "com.apple.android.music",
            "com.amazon.mp3", "deezer.android.app", "com.aspiro.tidal", "com.soundcloud.android",
            "com.qobuz.music", "com.pandora.android",
        )

        /** The known streaming apps that are installed, then any other app that calls itself a music player. */
        fun installed(context: Context): List<MusicApp> {
            val pm = context.packageManager
            val players = pm.queryIntentActivities(
                Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_APP_MUSIC), PackageManager.MATCH_ALL,
            ).map { it.activityInfo.packageName }
            return (known + players).distinct().mapNotNull { pkg ->
                if (pm.getLaunchIntentForPackage(pkg) == null) return@mapNotNull null
                val info = runCatching { pm.getApplicationInfo(pkg, 0) }.getOrNull() ?: return@mapNotNull null
                val icon = runCatching { pm.getApplicationIcon(info).toBitmap(96, 96).asImageBitmap() }.getOrNull()
                MusicApp(pm.getApplicationLabel(info).toString(), pkg, icon)
            }
        }
    }
}

/**
 * Opens a music app: straight away when there is one, as a menu when there are several, nothing when there is none
 * (unless [labelWithoutApps], then [content] shows without an action).
 */
@Composable
fun MusicAppButton(
    labelWithoutApps: Boolean = false,
    content: @Composable (single: MusicApp?, onClick: () -> Unit) -> Unit,
) {
    val context = LocalContext.current
    val apps = remember { MusicApp.installed(context) }
    var menu by remember { mutableStateOf(false) }
    when {
        apps.size == 1 -> content(apps.first()) { apps.first().open(context) }
        apps.size > 1 -> Box {
            content(null) { menu = true }
            DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                apps.forEach { app ->
                    DropdownMenuItem(
                        text = { Text(app.name) },
                        leadingIcon = app.icon?.let { { Image(it, null, Modifier.size(24.dp)) } },
                        onClick = { menu = false; app.open(context) },
                    )
                }
            }
        }
        labelWithoutApps -> content(null) {}
    }
}
