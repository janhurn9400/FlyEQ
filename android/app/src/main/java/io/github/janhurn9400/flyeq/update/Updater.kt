package io.github.janhurn9400.flyeq.update

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.util.Log
import io.github.janhurn9400.flyeq.BuildConfig
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest

/**
 * In-app updates from the GitHub releases (Android only). The app asks GitHub for the latest release, offers it when
 * it is newer than this build, downloads the APK, checks it against the release's SHA256SUMS.txt and against the
 * signing certificate of the installed app, and hands it to the system installer (the user confirms there).
 * Nothing about the user or the earbuds is sent: the only requests are the public release API and the files.
 */
class Updater(private val context: Context) {

    data class Release(val version: String, val pageUrl: String, val apkUrl: String?, val sumsUrl: String?, val apkName: String?)

    sealed interface State {
        data object Idle : State
        data object Checking : State
        data object UpToDate : State
        data class Available(val release: Release) : State
        data class Downloading(val release: Release, val progress: Float?) : State
        data class Installing(val release: Release) : State
        data class Failed(val reason: Reason, val release: Release?) : State
    }

    enum class Reason { NETWORK, CHECKSUM, SIGNATURE, INSTALL }

    private val prefs = context.getSharedPreferences("update", 0)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var job: Job? = null

    private val _state = MutableStateFlow<State>(State.Idle)
    val state: StateFlow<State> = _state.asStateFlow()

    private val _autoCheck = MutableStateFlow(prefs.getBoolean(KEY_AUTO, true))
    val autoCheck: StateFlow<Boolean> = _autoCheck.asStateFlow()

    /** The version the user closed the offer for; it is not offered again (a newer one is). */
    private val _dismissed = MutableStateFlow(prefs.getString(KEY_DISMISSED, null))
    val dismissed: StateFlow<String?> = _dismissed.asStateFlow()

    /** Only the release build can update itself: the debug build has its own package name and signing key. */
    val canInstall: Boolean get() = BuildConfig.APPLICATION_ID == RELEASE_ID

    fun setAutoCheck(on: Boolean) {
        _autoCheck.value = on
        prefs.edit().putBoolean(KEY_AUTO, on).apply()
    }

    fun dismiss(version: String) {
        _dismissed.value = version
        prefs.edit().putString(KEY_DISMISSED, version).apply()
    }

    /** Called when the app opens: checks at most once a day, and only while the automatic check is on. */
    fun checkIfDue() {
        if (!_autoCheck.value) return
        if (System.currentTimeMillis() - prefs.getLong(KEY_LAST, 0) < DAY_MILLIS) {
            // Still show an offer found earlier today.
            prefs.getString(KEY_FOUND, null)?.let(::parse)?.takeIf { isNewer(it.version) }?.let {
                if (_state.value == State.Idle) _state.value = State.Available(it)
            }
            return
        }
        check()
    }

    fun check() {
        if (job?.isActive == true) return
        job = scope.launch {
            _state.value = State.Checking
            val json = withContext(Dispatchers.IO) {
                runCatching { get(LATEST_URL) }.onFailure { Log.w(TAG, "Update check failed: $it") }.getOrNull()
            }
            val release = json?.let(::parse)
            _state.value = when {
                release == null -> State.Failed(Reason.NETWORK, null)
                isNewer(release.version) -> State.Available(release)
                else -> State.UpToDate
            }
            if (release != null) {
                prefs.edit().putLong(KEY_LAST, System.currentTimeMillis()).putString(KEY_FOUND, json).apply()
            }
        }
    }

    /** Downloads, verifies and installs [release]. */
    fun install(release: Release) {
        if (job?.isActive == true) return
        val apkUrl = release.apkUrl ?: return
        job = scope.launch {
            _state.value = State.Downloading(release, null)
            val file = File(context.cacheDir, "update/FlyEQ.apk")
            val result = withContext(Dispatchers.IO) {
                runCatching {
                    file.parentFile?.mkdirs()
                    download(apkUrl, file) { p -> _state.value = State.Downloading(release, p) }
                    val expected = release.sumsUrl?.let { sumFor(get(it), release.apkName) }
                    when {
                        expected == null || !expected.equals(sha256(file), ignoreCase = true) -> Reason.CHECKSUM
                        !sameSigner(file) -> Reason.SIGNATURE
                        else -> null
                    }
                }.getOrElse { Reason.NETWORK }
            }
            if (result != null) {
                file.delete()
                _state.value = State.Failed(result, release)
                return@launch
            }
            _state.value = State.Installing(release)
            val ok = withContext(Dispatchers.IO) { runCatching { commit(file) }.isSuccess }
            if (!ok) _state.value = State.Failed(Reason.INSTALL, release)
        }
    }

    /** The system installer reports back through [UpdateReceiver]; anything but success ends here. */
    internal fun installFinished(success: Boolean, aborted: Boolean = false) {
        val s = _state.value
        if (!success && s is State.Installing) {
            // Cancelled in the system dialog: offer it again instead of showing an error.
            _state.value = if (aborted) State.Available(s.release) else State.Failed(Reason.INSTALL, s.release)
        }
        File(context.cacheDir, "update/FlyEQ.apk").delete()
    }

    // MARK: Network

    private fun open(url: String): HttpURLConnection = (URL(url).openConnection() as HttpURLConnection).apply {
        connectTimeout = 15_000
        readTimeout = 30_000
        instanceFollowRedirects = true
        setRequestProperty("Accept", "application/vnd.github+json")
        setRequestProperty("User-Agent", "FlyEQ-Android")
    }

    private fun get(url: String): String {
        val c = open(url)
        try {
            if (c.responseCode !in 200..299) error("HTTP ${c.responseCode}")
            return c.inputStream.bufferedReader().use { it.readText() }
        } finally { c.disconnect() }
    }

    private fun download(url: String, to: File, progress: (Float?) -> Unit) {
        val c = open(url)
        c.setRequestProperty("Accept", "application/octet-stream")
        try {
            if (c.responseCode !in 200..299) error("HTTP ${c.responseCode}")
            val total = c.contentLengthLong.takeIf { it > 0 }
            if (total != null && total > MAX_APK_BYTES) error("too large")
            var done = 0L
            var shown = -1
            c.inputStream.use { input ->
                to.outputStream().use { out ->
                    val buf = ByteArray(64 * 1024)
                    while (true) {
                        val n = input.read(buf)
                        if (n < 0) break
                        out.write(buf, 0, n)
                        done += n
                        if (done > MAX_APK_BYTES) error("too large")
                        val pct = total?.let { (done * 100 / it).toInt() }
                        if (pct != shown) { shown = pct ?: -1; progress(total?.let { done.toFloat() / it }) }
                    }
                }
            }
        } finally { c.disconnect() }
    }

    // MARK: Checks

    private fun sha256(file: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buf = ByteArray(64 * 1024)
            while (true) { val n = input.read(buf); if (n < 0) break; md.update(buf, 0, n) }
        }
        return md.digest().joinToString("") { "%02x".format(it) }
    }

    /** The downloaded APK must be signed with the same certificate as the running app (the system would refuse it too). */
    private fun sameSigner(apk: File): Boolean {
        val pm = context.packageManager
        val archive = packageInfo { pm.getPackageArchiveInfo(apk.path, it) } ?: return false
        if (archive.packageName != context.packageName) return false
        val installed = packageInfo { pm.getPackageInfo(context.packageName, it) } ?: return false
        fun certs(info: PackageInfo) = info.signingInfo?.apkContentsSigners
            ?.map { sig -> MessageDigest.getInstance("SHA-256").digest(sig.toByteArray()).joinToString("") { "%02x".format(it) } }
            ?.toSet().orEmpty()
        val mine = certs(installed)
        return mine.isNotEmpty() && mine == certs(archive)
    }

    @Suppress("DEPRECATION")
    private fun packageInfo(get: (Int) -> PackageInfo?): PackageInfo? = get(PackageManager.GET_SIGNING_CERTIFICATES)

    // MARK: Install

    private fun commit(apk: File) {
        val installer = context.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
            setAppPackageName(context.packageName)
            setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_REQUIRED)
        }
        val id = installer.createSession(params)
        installer.openSession(id).use { session ->
            session.openWrite("FlyEQ.apk", 0, apk.length()).use { out ->
                apk.inputStream().use { it.copyTo(out) }
                session.fsync(out)
            }
            val intent = Intent(context, UpdateReceiver::class.java).setPackage(context.packageName)
            val pending = PendingIntent.getBroadcast(context, id, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE)
            session.commit(pending.intentSender)
        }
    }

    // MARK: Parsing

    private fun parse(json: String): Release? = runCatching {
        val o = JSONObject(json)
        val tag = o.getString("tag_name")
        val version = tag.removePrefix("v")
        val assets = o.optJSONArray("assets")
        var apkUrl: String? = null
        var apkName: String? = null
        var sumsUrl: String? = null
        for (i in 0 until (assets?.length() ?: 0)) {
            val a = assets!!.getJSONObject(i)
            val name = a.getString("name")
            val url = a.getString("browser_download_url")
            if (name.endsWith(".apk", ignoreCase = true)) { apkUrl = url; apkName = name }
            if (name == "SHA256SUMS.txt") sumsUrl = url
        }
        Release(version, o.optString("html_url", RELEASES_PAGE), apkUrl, sumsUrl, apkName)
    }.getOrNull()

    companion object {
        private const val TAG = "FlyEQUpdate"
        const val RELEASE_ID = "io.github.janhurn9400.flyeq"
        const val RELEASES_PAGE = "https://github.com/janhurn9400/FlyEQ/releases/latest"
        private const val LATEST_URL = "https://api.github.com/repos/janhurn9400/FlyEQ/releases/latest"
        private const val DAY_MILLIS = 24L * 60 * 60 * 1000
        private const val MAX_APK_BYTES = 200L * 1024 * 1024
        private const val KEY_AUTO = "autoCheck"
        private const val KEY_LAST = "lastCheck"
        private const val KEY_FOUND = "lastRelease"
        private const val KEY_DISMISSED = "dismissed"

        /** "0.7.0" > "0.6.10" > "0.6.9"; extra text after the numbers (e.g. "-beta") is ignored. */
        fun compare(a: String, b: String): Int {
            fun parts(v: String) = v.split('.').map { p -> p.takeWhile(Char::isDigit).toIntOrNull() ?: 0 }
            val x = parts(a)
            val y = parts(b)
            for (i in 0 until maxOf(x.size, y.size)) {
                val d = (x.getOrElse(i) { 0 }).compareTo(y.getOrElse(i) { 0 })
                if (d != 0) return d
            }
            return 0
        }

        fun isNewer(version: String, current: String = BuildConfig.VERSION_NAME) = compare(version, current) > 0

        /** The hash for [file] from a `sha256sum` listing ("<hash>  <name>" or "<hash> *<name>"). */
        fun sumFor(listing: String, file: String?): String? {
            file ?: return null
            return listing.lineSequence().map { it.trim().split(Regex("\\s+"), limit = 2) }
                .firstOrNull { it.size == 2 && it[1].removePrefix("*") == file }?.get(0)
                ?.takeIf { it.length == 64 }
        }
    }
}
