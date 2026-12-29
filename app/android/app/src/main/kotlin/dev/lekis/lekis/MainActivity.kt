package dev.lekis.lekis

import android.app.SearchManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.ConnectivityManager
import android.net.Uri
import android.net.wifi.WifiInfo
import android.net.wifi.WifiManager
import android.os.BatteryManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.ResultReceiver
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import android.webkit.MimeTypeMap
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

// audio_service 要求 Activity 继承 AudioServiceActivity，Flutter 引擎才能和后台媒体服务共用。
class MainActivity : AudioServiceActivity() {
    // Android 默认丢弃 Wi-Fi 组播包；mDNS / SSDP 扫描期间要短暂持有这把锁。
    private var multicastLock: WifiManager.MulticastLock? = null
    private var videoChannel: MethodChannel? = null
    private var pendingVideo: MethodChannel.Result? = null
    private var exportChannel: MethodChannel? = null
    private var openAudioChannel: MethodChannel? = null
    private val openAudioLock = Any()
    private val pendingOpenAudioFiles = mutableListOf<String>()
    private var pendingPlayFromSearch: Map<String, String>? = null
    private var openAudioDartReady = false
    private val openAudioExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        // Rust 核心的音频输出（cpal → AAudio）需要 JavaVM 和 Context，必须在 Dart 调用核心之前登记。
        System.loadLibrary("lekis_bridge")
        initRustAndroidContext(applicationContext)
        // PLY-05：USB DAC 直出（比特完美混音器属性 + USB 插拔通知）。
        UsbAudioBridge.init(applicationContext)
        super.onCreate(savedInstanceState)
        handleIncomingAudioIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingAudioIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        openAudioChannel = MethodChannel(messenger, OPEN_AUDIO_CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialFiles" -> {
                        val drained = synchronized(openAudioLock) {
                            openAudioDartReady = true
                            val copy = pendingOpenAudioFiles.toList()
                            pendingOpenAudioFiles.clear()
                            copy
                        }
                        result.success(drained)
                    }
                    "getInitialSearchQuery" -> {
                        val drained = synchronized(openAudioLock) {
                            openAudioDartReady = true
                            val copy = pendingPlayFromSearch
                            pendingPlayFromSearch = null
                            copy
                        }
                        result.success(drained)
                    }
                    "openDefaultAppsSettings" -> result.success(openDefaultAppsSettings())
                    else -> result.notImplemented()
                }
            }
        }
        exportChannel = MethodChannel(messenger, "dev.lekis/music_export",
            io.flutter.plugin.common.StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue()).apply {
            setMethodCallHandler { call, result ->
                if (call.method != "publish") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    val tree = Uri.parse(requireNotNull(call.argument<String>("tree")))
                    val file = requireNotNull(call.argument<String>("file"))
                    result.success(MusicExportDocuments.publish(applicationContext, tree, file).toString())
                } catch (error: Exception) {
                    result.error("export_failed", error.localizedMessage, null)
                }
            }
        }
        videoChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.lekis/video").apply {
            setMethodCallHandler { call, result ->
                if (call.method != "open") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val page = VideoPage.fromArguments(call.arguments)
                if (page == null) {
                    result.error("invalid_args", "Expected an HTTPS page URL", null)
                    return@setMethodCallHandler
                }
                pendingVideo?.error("replaced", "Player replaced", null)
                pendingVideo = result
                val reply = object : ResultReceiver(Handler(Looper.getMainLooper())) {
                    override fun onReceiveResult(resultCode: Int, data: Bundle?) {
                        if (pendingVideo !== result) return
                        pendingVideo = null
                        if (resultCode == RESULT_OK) result.success(null)
                        else result.error(data?.getString("code") ?: "closed", "Player unavailable", null)
                    }
                }
                try {
                    startActivity(Intent(this@MainActivity, VideoPageActivity::class.java)
                        .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP)
                        .putExtra("url", page.url).putExtra("title", page.title).putExtra("reply", reply))
                } catch (error: RuntimeException) {
                    pendingVideo = null
                    result.error("open_failed", error.localizedMessage, null)
                }
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            DISCOVERY_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "acquire" -> result.success(acquireMulticastLock())
                "release" -> {
                    releaseMulticastLock()
                    result.success(true)
                }
                "deviceName" -> result.success(deviceName())
                "wifiSsid" -> result.success(currentWifiSsid())
                "isLowBattery" -> result.success(isLowBattery())
                "openUrl" -> {
                    val url = call.argument<String>("url").orEmpty()
                    result.success(openExternalUrl(url))
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        synchronized(openAudioLock) {
            openAudioDartReady = false
        }
        openAudioChannel?.setMethodCallHandler(null)
        openAudioChannel = null
        exportChannel?.setMethodCallHandler(null)
        exportChannel = null
        pendingVideo?.error("closed", "Player host closed", null)
        pendingVideo = null
        videoChannel?.setMethodCallHandler(null)
        videoChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    // 用户在系统设置里起的名字（"Fold5"）；拿不到就用厂商 + 型号。
    // Connect 设备列表里显示它，比 "Android 设备" 好认。
    private fun deviceName(): String {
        val named = runCatching {
            Settings.Global.getString(contentResolver, Settings.Global.DEVICE_NAME)
        }.getOrNull()
        if (!named.isNullOrBlank()) return named.trim()
        val model = Build.MODEL.orEmpty().trim()
        val maker = Build.MANUFACTURER.orEmpty().trim()
        return when {
            model.isEmpty() -> maker
            maker.isEmpty() || model.startsWith(maker, ignoreCase = true) -> model
            else -> "${maker.replaceFirstChar { it.uppercase() }} $model"
        }
    }

    private fun handlePlayFromSearchIntent(intent: Intent) {
        val rawQuery = intent.getStringExtra(SearchManager.QUERY).orEmpty().trim()
        val focus = intent.getStringExtra(MediaStore.EXTRA_MEDIA_FOCUS).orEmpty().trim()
        val title = intent.getStringExtra(MediaStore.EXTRA_MEDIA_TITLE).orEmpty().trim()
        val artist = intent.getStringExtra(MediaStore.EXTRA_MEDIA_ARTIST).orEmpty().trim()
        val album = intent.getStringExtra(MediaStore.EXTRA_MEDIA_ALBUM).orEmpty().trim()
        val effectiveQuery = rawQuery.ifBlank {
            listOf(title, artist, album).filter { it.isNotBlank() }.joinToString(" ")
        }
        val payload = buildMap<String, String> {
            put("query", effectiveQuery)
            if (focus.isNotEmpty()) put("focus", focus)
            if (title.isNotEmpty()) put("title", title)
            if (artist.isNotEmpty()) put("artist", artist)
            if (album.isNotEmpty()) put("album", album)
        }
        mainHandler.post {
            val channel = synchronized(openAudioLock) {
                if (openAudioDartReady && openAudioChannel != null) {
                    openAudioChannel
                } else {
                    pendingPlayFromSearch = payload
                    null
                }
            }
            channel?.invokeMethod("onPlayFromSearch", payload)
        }
    }

    private fun currentWifiSsid(): String? = runCatching {
        var raw: String? = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val cm = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            val caps = cm?.getNetworkCapabilities(cm.activeNetwork)
            val info = caps?.transportInfo as? WifiInfo
            raw = info?.ssid
        }
        if (raw.isNullOrBlank() || raw.equals("<unknown ssid>", ignoreCase = true)) {
            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            @Suppress("DEPRECATION")
            raw = wifi?.connectionInfo?.ssid
        }
        val cleaned = raw?.trim()?.removeSurrounding("\"")?.trim().orEmpty()
        if (cleaned.isEmpty() ||
            cleaned.equals("<unknown ssid>", ignoreCase = true) ||
            cleaned.equals("0x", ignoreCase = true)
        ) {
            null
        } else {
            cleaned
        }
    }.getOrNull()

    private fun isLowBattery(): Boolean = runCatching {
        val pm = applicationContext.getSystemService(Context.POWER_SERVICE) as? PowerManager
        if (pm?.isPowerSaveMode == true) return@runCatching true

        val intent = applicationContext.registerReceiver(
            null,
            IntentFilter(Intent.ACTION_BATTERY_CHANGED),
        )
        val status = intent?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
        val plugged = (intent?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0) != 0
        val charging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
            status == BatteryManager.BATTERY_STATUS_FULL
        if (charging || plugged) return@runCatching false

        val level = intent?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = intent?.getIntExtra(BatteryManager.EXTRA_SCALE, -1) ?: -1
        val pct = if (level >= 0 && scale > 0) {
            (level * 100) / scale
        } else {
            val bm = applicationContext.getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
            bm?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY) ?: -1
        }
        pct in 0..20
    }.getOrDefault(false)

    private fun openExternalUrl(rawUrl: String): Boolean {
        val uri = runCatching { Uri.parse(rawUrl.trim()) }.getOrNull() ?: return false
        val scheme = uri.scheme?.lowercase()
        if (scheme != "https" && scheme != "http") return false
        return runCatching {
            val intent = Intent(Intent.ACTION_VIEW, uri).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        }.getOrDefault(false)
    }

    private fun handleIncomingAudioIntent(intent: Intent?) {
        if (intent == null) return
        if (intent.action == MediaStore.INTENT_ACTION_MEDIA_PLAY_FROM_SEARCH) {
            handlePlayFromSearchIntent(intent)
            return
        }
        val uris = mutableListOf<Uri>()
        when (intent.action) {
            Intent.ACTION_VIEW -> {
                intent.data?.let { uris.add(it) }
            }
            Intent.ACTION_SEND -> {
                @Suppress("DEPRECATION")
                val stream = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM)
                }
                if (stream != null) uris.add(stream)
            }
        }
        if (uris.isEmpty()) return
        val mimeHint = intent.type
        openAudioExecutor.execute {
            val resolved = uris.mapNotNull { resolveAudioUriToLocalPath(it, mimeHint) }
            if (resolved.isEmpty()) return@execute
            mainHandler.post {
                val channel = synchronized(openAudioLock) {
                    if (openAudioDartReady && openAudioChannel != null) {
                        openAudioChannel
                    } else {
                        pendingOpenAudioFiles.addAll(resolved)
                        null
                    }
                }
                channel?.invokeMethod("onOpenAudioFiles", resolved)
            }
        }
    }

    private fun resolveAudioUriToLocalPath(uri: Uri, mimeHint: String?): String? {
        if (uri.scheme.equals("file", ignoreCase = true)) {
            val path = uri.path ?: return null
            return if (File(path).isFile) path else null
        }
        if (!uri.scheme.equals("content", ignoreCase = true)) return null
        return runCatching {
            val dir = File(cacheDir, "open_with").apply { mkdirs() }
            pruneOpenWithCache(dir)
            val displayName = queryDisplayName(uri)
            val rawMime = contentResolver.getType(uri) ?: mimeHint
            val ext = inferAudioExtension(displayName, rawMime)
            val base = (displayName?.substringBeforeLast('.') ?: "audio")
                .replace(Regex("[^A-Za-z0-9._\\-\\u4E00-\\u9FFF]"), "_")
                .take(48)
                .ifBlank { "audio" }
            val target = File(dir, "${System.currentTimeMillis()}_${base}.${ext}")
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(target).use { output -> input.copyTo(output) }
            } ?: return null
            if (target.length() > 0L) target.absolutePath else null
        }.getOrNull()
    }

    private fun queryDisplayName(uri: Uri): String? = runCatching {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { cursor ->
                if (cursor.moveToFirst()) cursor.getString(0) else null
            }
    }.getOrNull()

    private fun inferAudioExtension(displayName: String?, mimeType: String?): String {
        val fromName = displayName?.substringAfterLast('.', "")?.lowercase().orEmpty()
        if (fromName.length in 2..5 && fromName.all { it.isLetterOrDigit() }) {
            return fromName
        }
        val mime = mimeType?.lowercase().orEmpty()
        val fromMime = when {
            mime.contains("flac") -> "flac"
            mime.contains("mpeg") || mime.contains("mp3") -> "mp3"
            mime.contains("mp4") || mime.contains("m4a") -> "m4a"
            mime.contains("aac") -> "aac"
            mime.contains("opus") -> "opus"
            mime.contains("ogg") -> "ogg"
            mime.contains("wav") -> "wav"
            mime.contains("aiff") -> "aiff"
            else -> MimeTypeMap.getSingleton().getExtensionFromMimeType(mime).orEmpty()
        }
        return fromMime.ifBlank { "mp3" }
    }

    private fun pruneOpenWithCache(dir: File) {
        val files = dir.listFiles()?.sortedByDescending { it.lastModified() } ?: return
        if (files.size <= 24) return
        files.drop(24).forEach { runCatching { it.delete() } }
    }

    private fun openDefaultAppsSettings(): Boolean {
        val pkgUri = Uri.parse("package:$packageName")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val openByDefault = Intent(Settings.ACTION_APP_OPEN_BY_DEFAULT_SETTINGS, pkgUri)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            if (runCatching { startActivity(openByDefault); true }.getOrDefault(false)) {
                return true
            }
        }
        val details = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkgUri)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return runCatching { startActivity(details); true }.getOrDefault(false)
    }

    override fun onDestroy() {
        releaseMulticastLock()
        openAudioExecutor.shutdownNow()
        // UI 退出时仅当后台没有活跃 USB 播放流才归还混音器属性/usbfs 会话；
        // 若 AudioService 仍在后台通过 USB DAC 播放，则保持会话存活并由 Rust 流停止后自动释放。
        if (isFinishing) UsbAudioBridge.release()
        super.onDestroy()
    }

    /// 拿不到锁（没有 Wi-Fi、系统限制……）时返回 false，但扫描仍然继续。
    private fun acquireMulticastLock(): Boolean = try {
        val lock = multicastLock ?: run {
            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            wifi?.createMulticastLock(MULTICAST_LOCK_TAG)?.also {
                it.setReferenceCounted(false)
                multicastLock = it
            }
        }
        if (lock != null && !lock.isHeld) lock.acquire()
        lock?.isHeld == true
    } catch (e: Exception) {
        false
    }

    private fun releaseMulticastLock() {
        try {
            multicastLock?.let { if (it.isHeld) it.release() }
        } catch (_: Exception) {
            // 释放失败也不影响扫描结果，进程退出时系统会回收。
        }
        multicastLock = null
    }

    companion object {
        private const val DISCOVERY_CHANNEL = "dev.lekis.lekis/discovery"
        private const val OPEN_AUDIO_CHANNEL = "dev.lekis/open_audio"
        private const val MULTICAST_LOCK_TAG = "lekis-discovery"

        @JvmStatic
        external fun initRustAndroidContext(context: Context)
    }
}
