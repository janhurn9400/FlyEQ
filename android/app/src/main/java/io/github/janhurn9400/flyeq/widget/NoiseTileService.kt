package io.github.janhurn9400.flyeq.widget

import android.app.PendingIntent
import android.content.Intent
import android.graphics.drawable.Icon
import android.os.Build
import io.github.janhurn9400.flyeq.MainActivity
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import io.github.janhurn9400.flyeq.R
import io.github.janhurn9400.flyeq.flyEQ
import io.github.janhurn9400.flyeq.race.NoiseControl
import io.github.janhurn9400.flyeq.ui.title

/**
 * Quick Settings tile for noise control: each tap goes noise cancelling → transparency → off. Shows the last mode
 * the buds reported; the tap connects for a moment if the app is not running ([BudsActionService]).
 */
class NoiseTileService : TileService() {
    override fun onStartListening() {
        val state = WidgetState.load(this)
        val tile = qsTile ?: return
        tile.icon = Icon.createWithResource(this, R.drawable.ic_flyeq_glyph)
        tile.label = getString(R.string.tile_noise)
        tile.subtitle = state.noise?.let { getString(it.title()) } ?: getString(R.string.tile_unknown)
        tile.state = when (state.noise) {
            null -> Tile.STATE_INACTIVE
            NoiseControl.OFF -> Tile.STATE_INACTIVE
            else -> Tile.STATE_ACTIVE
        }
        tile.updateTile()
    }

    override fun onClick() {
        if (!BudsActionService.hasBluetoothPermission(this)) {
            openApp()
            return
        }
        // Shown right away; the buds confirm by reading back, and the tile redraws from what they report.
        qsTile?.let { t ->
            val next = flyEQ.nextNoise(WidgetState.load(this).noise)
            t.subtitle = getString(next.title())
            t.state = if (next == NoiseControl.OFF) Tile.STATE_INACTIVE else Tile.STATE_ACTIVE
            t.updateTile()
        }
        BudsActionService.start(this, BudsActionService.intent(this, BudsActionService.ACTION_NOISE_NEXT))
    }

    /** Opens FlyEQ (it asks for the Bluetooth permission) and closes the panel. */
    private fun openApp() {
        val intent = Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (Build.VERSION.SDK_INT >= 34) {
            startActivityAndCollapse(PendingIntent.getActivity(this, 0, intent, PendingIntent.FLAG_IMMUTABLE))
        } else {
            @Suppress("DEPRECATION", "StartActivityAndCollapseDeprecated")
            startActivityAndCollapse(intent)
        }
    }
}
