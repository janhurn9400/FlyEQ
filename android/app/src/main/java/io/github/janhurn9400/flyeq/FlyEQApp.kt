package io.github.janhurn9400.flyeq

import android.app.Application
import android.os.Build
import androidx.glance.appwidget.GlanceAppWidgetManager
import io.github.janhurn9400.flyeq.widget.FlyEQWidgetReceiver
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/** Holds the one [AppModel] of the process: the screens, the widget and the Quick Settings tile share it. */
class FlyEQApp : Application() {
    companion object {
        /** For drawing code without a context (the app mark in QR codes and posters). */
        lateinit var instance: FlyEQApp
            private set
    }

    /** Created on first use, so the activity can switch on the demo mode (debug builds) before. */
    val model: AppModel by lazy { AppModel(this) }

    /** In-app updates from the GitHub releases. */
    val updater: io.github.janhurn9400.flyeq.update.Updater by lazy { io.github.janhurn9400.flyeq.update.Updater(this) }

    override fun onCreate() {
        super.onCreate()
        instance = this
        publishWidgetPreview()
        io.github.janhurn9400.flyeq.popup.BatteryPopups.watch(this)
    }

    /** The widget picker shows a rendered preview from Android 15 on. Published once per app version (rate-limited). */
    private fun publishWidgetPreview() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.VANILLA_ICE_CREAM) return
        val prefs = getSharedPreferences("widget", 0)
        if (prefs.getInt("previewVersion", 0) == BuildConfig.VERSION_CODE) return
        CoroutineScope(SupervisorJob() + Dispatchers.Default).launch {
            val ok = runCatching { GlanceAppWidgetManager(this@FlyEQApp).setWidgetPreviews(FlyEQWidgetReceiver::class) }.isSuccess
            if (ok) prefs.edit().putInt("previewVersion", BuildConfig.VERSION_CODE).apply()
        }
    }
}

val android.content.Context.flyEQ: AppModel get() = (applicationContext as FlyEQApp).model
val android.content.Context.flyEQUpdater: io.github.janhurn9400.flyeq.update.Updater get() = (applicationContext as FlyEQApp).updater
