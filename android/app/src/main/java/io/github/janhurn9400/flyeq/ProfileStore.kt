package io.github.janhurn9400.flyeq

import android.content.Context
import io.github.janhurn9400.flyeq.race.DeviceProfile

/**
 * The device profiles and which one is shown (mirror of `ProfileStore` on iOS and the Mac). Each profile's EQs and
 * Personal Tuning sit in [CustomEQStore] under keys ending in `@<id>`, its factory tunings in `stock@<id>`, its model
 * choice under `cloneModel.<chip>@<id>` and its battery log under `profile:<id>`. Demo mode keeps its own.
 */
class ProfileStore(private val context: Context, private val demo: Boolean) {
    private val prefs = context.getSharedPreferences(if (demo) "profiles.demo" else "profiles", 0)

    fun load(): List<DeviceProfile> = DeviceProfile.listFromJson(prefs.getString("list.v1", null))

    fun save(list: List<DeviceProfile>) {
        prefs.edit().putString("list.v1", DeviceProfile.listToJson(list)).apply()
    }

    var currentID: String?
        get() = prefs.getString("current.v1", null)
        set(v) = prefs.edit().putString("current.v1", v).apply()

    /** The factory tunings of a profile (null: the preferences of app versions without profiles). */
    fun stockPrefs(profile: String?) =
        context.getSharedPreferences(if (profile == null) "stock" else "stock@$profile", 0)

    /**
     * App versions without profiles kept one set of EQs for every pair: when there is anything, it becomes one profile
     * that earbuds with the chip of its factory tunings take over ([io.github.janhurn9400.flyeq.race.ProfileMatch.Adopt]).
     * Looked at once only (not again after the user deleted every profile). The old keys stay.
     */
    fun migrateIfNeeded(name: String): List<DeviceProfile> {
        val list = load()
        val done = prefs.getBoolean("migrated", false)
        prefs.edit().putBoolean("migrated", true).apply()
        if (list.isNotEmpty() || done || demo) return list
        val old = CustomEQStore(context, demo)
        if (!old.hasData()) return emptyList()
        // The factory tunings' owner ("<chip> <firmware>") tells which earbuds the EQs were made with.
        val oldStock = stockPrefs(null)
        val chip = oldStock.getString("owner", null)?.substringBefore(' ')?.takeIf { it.isNotEmpty() }
        val profile = DeviceProfile(name = name, chip = chip)
        old.copy(CustomEQStore(context, demo, profile.id))
        stockPrefs(profile.id).edit().apply { oldStock.all.forEach { (k, v) -> if (v is String) putString(k, v) } }.apply()
        // The model picked per chip goes to this profile.
        val ui = context.getSharedPreferences("ui", 0)
        ui.edit().apply {
            ui.all.forEach { (k, v) ->
                if (k.startsWith("cloneModel.") && '@' !in k && k != "cloneModel.huilian" && v is String) putString("$k@${profile.id}", v)
            }
        }.apply()
        save(listOf(profile))
        currentID = profile.id
        return listOf(profile)
    }

    /** Removes everything a profile kept here (its battery log goes with [BatteryLog.remove]). */
    fun removeData(id: String) {
        CustomEQStore(context, demo, id).clear()
        stockPrefs(id).edit().clear().apply()
        val ui = context.getSharedPreferences("ui", 0)
        ui.edit().apply { ui.all.keys.filter { it.startsWith("cloneModel.") && it.endsWith("@$id") }.forEach(::remove) }.apply()
    }
}
