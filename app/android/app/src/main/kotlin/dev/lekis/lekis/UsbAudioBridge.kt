package dev.lekis.lekis

import android.Manifest
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbDeviceConnection
import android.hardware.usb.UsbManager
import android.media.AudioAttributes
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioMixerAttributes
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Base64
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject

/**
 * USB DAC 直出（PLY-05）的 Java 侧：Rust 核心通过 JNI 调 [call]，这里负责：
 *
 * 1. Android 14+（API 34）`AudioManager.getSupportedMixerAttributes` / `setPreferredMixerAttributes`；
 * 2. Android USB Host（`UsbManager`）权限请求与 `UsbDeviceConnection` 生命周期管理，
 *    为 Rust 侧纯 usbfs UAC1/UAC2 直出驱动提供借用的文件描述符与原始描述符字节。
 *
 * 文件描述符所有权始终归 [openConnection] 所有：Rust 侧只借用 `fd` 做 `ioctl`，绝不 `close(fd)`。
 */
object UsbAudioBridge {
    private const val TAG = "lekis-usb"
    private const val USB_SUBCLASS_AUDIOSTREAMING = 2
    private const val PERMISSION_SUFFIX = ".USB_AUDIO_PERMISSION"

    private var appContext: Context? = null
    private var audioManager: AudioManager? = null
    private var usbManager: UsbManager? = null
    private var callbackRegistered = false
    private var usbReceiverRegistered = false

    private val usbLock = Any()
    private var openDeviceId: Int? = null
    private var openConnection: UsbDeviceConnection? = null
    private val permissionPending = mutableSetOf<Int>()
    private val permissionDenied = mutableSetOf<Int>()

    // 必须和 AAudio 流的 usage / content type 是同一组属性，首选混音器才会挂上。
    private val mediaAttributes: AudioAttributes by lazy {
        AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
            .build()
    }

    // 0.8.12 及更早（以及部分只认纯 USAGE_MEDIA 的 ROM）使用的属性。
    private val legacyMediaAttributes: AudioAttributes by lazy {
        AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).build()
    }

    private fun permissionAction(ctx: Context): String = ctx.packageName + PERMISSION_SUFFIX

    private val deviceCallback = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>) {
            if (isUsbHostOpen()) return
            if (addedDevices.any { isUsbOutput(it) }) notifyChanged()
        }

        override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>) {
            // usbfs 接管 DAC 时会剥离内核 snd-usb-audio，触发 AudioDeviceInfo 移除；
            // 此时忽略 AudioManager 抖动，真实拔出由 ACTION_USB_DEVICE_DETACHED 通知。
            if (isUsbHostOpen()) return
            if (removedDevices.any { isUsbOutput(it) }) notifyChanged()
        }
    }

    private fun isUsbHostOpen(): Boolean = synchronized(usbLock) {
        openConnection != null
    }

    private val usbReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val action = intent.action ?: return
            val device = extractUsbDevice(intent)
            when (action) {
                permissionAction(context) -> {
                    val granted = intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)
                    val id = device?.deviceId
                    synchronized(usbLock) {
                        if (id != null) {
                            permissionPending.remove(id)
                            if (granted) {
                                permissionDenied.remove(id)
                            } else {
                                permissionDenied.add(id)
                            }
                        } else {
                            permissionPending.clear()
                        }
                    }
                    Log.i(
                        TAG,
                        "USB permission result: granted=$granted device=${device?.productName ?: id}",
                    )
                    notifyChanged()
                }
                UsbManager.ACTION_USB_DEVICE_ATTACHED -> {
                    if (device != null && isUsbAudioOutputHostDevice(device)) {
                        synchronized(usbLock) {
                            permissionDenied.remove(device.deviceId)
                            permissionPending.remove(device.deviceId)
                        }
                        Log.i(TAG, "USB host audio device attached: ${deviceDisplayName(device)} (id=${device.deviceId})")
                        notifyChanged()
                    }
                }
                UsbManager.ACTION_USB_DEVICE_DETACHED -> {
                    val id = device?.deviceId
                    var shouldNotify = device != null && isUsbAudioOutputHostDevice(device)
                    synchronized(usbLock) {
                        if (id != null) {
                            permissionDenied.remove(id)
                            permissionPending.remove(id)
                            // 不在这里直接 close(fd)：Rust 流线程可能仍在 ioctl(fd) 上，
                            // 内核已对拔出设备返回 ENODEV，等 Rust 停流并调 usb_close 后再关，避免 fd 复用竞态。
                            if (openDeviceId == id) {
                                shouldNotify = true
                            }
                        }
                    }
                    if (shouldNotify) {
                        Log.i(TAG, "USB host audio device detached: id=$id")
                        notifyChanged()
                    }
                }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun extractUsbDevice(intent: Intent): UsbDevice? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(UsbManager.EXTRA_DEVICE, UsbDevice::class.java)
        } else {
            intent.getParcelableExtra(UsbManager.EXTRA_DEVICE)
        }

    /** MainActivity.onCreate 里调用（在 initRustAndroidContext 之后）。 */
    fun init(context: Context) {
        val ctx = context.applicationContext
        appContext = ctx
        val am = ctx.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        if (am != null) {
            audioManager = am
            if (!callbackRegistered) {
                am.registerAudioDeviceCallback(deviceCallback, Handler(Looper.getMainLooper()))
                callbackRegistered = true
            }
        }
        val um = ctx.getSystemService(Context.USB_SERVICE) as? UsbManager
        if (um != null) {
            usbManager = um
            if (!usbReceiverRegistered) {
                val filter = IntentFilter().apply {
                    addAction(permissionAction(ctx))
                    addAction(UsbManager.ACTION_USB_DEVICE_ATTACHED)
                    addAction(UsbManager.ACTION_USB_DEVICE_DETACHED)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    ctx.registerReceiver(usbReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
                } else {
                    @Suppress("UnspecifiedRegisterReceiverFlag")
                    ctx.registerReceiver(usbReceiver, filter)
                }
                usbReceiverRegistered = true
            }
        }
    }

    /**
     * Activity 结束时调用：通知 Rust 在后台无活跃播放流时归还首选混音器属性并释放 usbfs 会话。
     *
     * 绝不在此处直接 `closeOpenConnectionLocked()`：当 `AudioService` 正在后台使用 USB DAC 播放时，
     * `lekis-usbfs-out` 线程仍在对该 fd 执行 `ioctl`/`poll`，强行 `conn.close()` 会立刻打断后台播放
     * 并引发 fd 复用竞态。`openConnection` 统一由 Rust `OwnedUsbHostSession::drop` 在流线程 `join()`
     * 完成后通过 `usb_close` 关闭。
     */
    fun release() {
        try {
            nativeRelease()
        } catch (e: Throwable) {
            Log.w(TAG, "release failed", e)
        }
    }

    private fun closeOpenConnectionLocked() {
        val conn = openConnection
        openConnection = null
        openDeviceId = null
        if (conn != null) {
            try {
                conn.close()
            } catch (e: Throwable) {
                Log.w(TAG, "UsbDeviceConnection.close failed", e)
            }
        }
    }

    private fun notifyChanged() {
        try {
            nativeUsbDevicesChanged()
        } catch (e: Throwable) {
            Log.w(TAG, "hotplug notify failed", e)
        }
    }

    private fun isUsbOutput(d: AudioDeviceInfo): Boolean =
        d.isSink && (d.type == AudioDeviceInfo.TYPE_USB_DEVICE || d.type == AudioDeviceInfo.TYPE_USB_HEADSET)

    /** 判断 `UsbDevice` 是否包含带等时输出端点的 AudioStreaming 接口（UAC1 / UAC2 播放设备）。 */
    internal fun isUsbAudioOutputHostDevice(device: UsbDevice): Boolean {
        for (i in 0 until device.interfaceCount) {
            val iface = device.getInterface(i)
            if (iface.interfaceClass != UsbConstants.USB_CLASS_AUDIO ||
                iface.interfaceSubclass != USB_SUBCLASS_AUDIOSTREAMING
            ) {
                continue
            }
            for (e in 0 until iface.endpointCount) {
                val ep = iface.getEndpoint(e)
                if (ep.type == UsbConstants.USB_ENDPOINT_XFER_ISOC &&
                    ep.direction == UsbConstants.USB_DIR_OUT
                ) {
                    return true
                }
            }
        }
        return false
    }

    private fun deviceDisplayName(device: UsbDevice): String {
        val product = device.productName?.trim().orEmpty()
        val manufacturer = device.manufacturerName?.trim().orEmpty()
        return when {
            product.isNotEmpty() && manufacturer.isNotEmpty() &&
                !product.startsWith(manufacturer, ignoreCase = true) -> "$manufacturer $product"
            product.isNotEmpty() -> product
            manufacturer.isNotEmpty() -> manufacturer
            else -> "USB DAC (${device.vendorId.toString(16)}:${device.productId.toString(16)})"
        }
    }

    private fun hasModifyAudioSettings(): Boolean {
        val ctx = appContext ?: return false
        return ctx.checkSelfPermission(Manifest.permission.MODIFY_AUDIO_SETTINGS) ==
            PackageManager.PERMISSION_GRANTED
    }

    /** Rust 唯一的入口：命令字符串进，结果字符串出。任何异常都变成 `error: ...`。 */
    @JvmStatic
    fun call(cmd: String): String = try {
        val parts = cmd.trim().split(' ')
        when (parts[0]) {
            "probe" -> probe()
            "set" -> setPreferred(
                parts[1].toInt(),
                parts[2].toInt(),
                parts[3].toInt(),
                parts[4].toInt(),
            )
            "clear" -> clearPreferred(parts[1].toInt())
            "usb_request" -> requestUsbPermission(
                parts[1].toInt(),
                force = parts.getOrNull(2) == "force",
            )
            "usb_open" -> openUsbHost(parts[1].toInt())
            "usb_close" -> closeUsbHost(parts.getOrNull(1)?.toIntOrNull())
            "usb_reset_denied" -> resetDeniedPermissions()
            else -> "error: unknown command ${parts[0]}"
        }
    } catch (e: Throwable) {
        Log.w(TAG, "call($cmd) failed", e)
        "error: ${e.javaClass.simpleName}: ${e.message}"
    }

    private fun usbOutputs(): List<AudioDeviceInfo> {
        val am = audioManager ?: return emptyList()
        return am.getDevices(AudioManager.GET_DEVICES_OUTPUTS).filter { isUsbOutput(it) }
    }

    private fun usbHostAudioDevices(): List<UsbDevice> {
        val um = usbManager ?: return emptyList()
        return try {
            um.deviceList.values
                .filter { isUsbAudioOutputHostDevice(it) }
                .sortedBy { it.deviceId }
        } catch (e: Throwable) {
            Log.w(TAG, "usbManager.deviceList failed", e)
            emptyList()
        }
    }

    private fun probe(): String {
        val root = JSONObject()
        root.put("sdk", Build.VERSION.SDK_INT)
        root.put("modifyAudioSettings", hasModifyAudioSettings())
        val devices = JSONArray()
        for (d in usbOutputs()) {
            val obj = JSONObject()
            obj.put("id", d.id)
            obj.put("name", d.productName?.toString() ?: "USB audio")
            obj.put("type", d.type)
            val rates = JSONArray()
            for (r in d.sampleRates) rates.put(r)
            obj.put("rates", rates)
            val encodings = JSONArray()
            for (e in d.encodings) encodings.put(e)
            obj.put("encodings", encodings)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                try {
                    val profiles = JSONArray()
                    for (p in d.audioProfiles) {
                        val pRates = JSONArray()
                        for (r in p.sampleRates) pRates.put(r)
                        val pMasks = JSONArray()
                        for (cm in p.channelMasks) pMasks.put(cm)
                        profiles.put(
                            JSONObject()
                                .put("format", p.format)
                                .put("encapsulation", p.encapsulationType)
                                .put("rates", pRates)
                                .put("masks", pMasks),
                        )
                    }
                    obj.put("profiles", profiles)
                } catch (e: Throwable) {
                    Log.w(TAG, "getAudioProfiles(${d.id}) failed", e)
                }
            }
            val mixers = JSONArray()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                val am = audioManager
                if (am != null) {
                    try {
                        for (m in am.getSupportedMixerAttributes(d)) {
                            val f = m.format
                            mixers.put(
                                JSONObject()
                                    .put("encoding", f.encoding)
                                    .put("rate", f.sampleRate)
                                    .put("mask", f.channelMask)
                                    .put("behavior", m.mixerBehavior),
                            )
                        }
                        val pref = am.getPreferredMixerAttributes(mediaAttributes, d)
                            ?: am.getPreferredMixerAttributes(legacyMediaAttributes, d)
                        if (pref != null) {
                            val pf = pref.format
                            obj.put(
                                "preferred",
                                JSONObject()
                                    .put("encoding", pf.encoding)
                                    .put("rate", pf.sampleRate)
                                    .put("mask", pf.channelMask)
                                    .put("behavior", pref.mixerBehavior),
                            )
                        }
                    } catch (e: Throwable) {
                        Log.w(TAG, "getSupportedMixerAttributes(${d.id}) failed", e)
                    }
                }
            }
            obj.put("mixers", mixers)
            devices.put(obj)
        }
        root.put("devices", devices)

        val hostArray = JSONArray()
        val um = usbManager
        if (um != null) {
            val hostDevices = usbHostAudioDevices()
            synchronized(usbLock) {
                val activeIds = hostDevices.mapTo(mutableSetOf()) { it.deviceId }
                permissionPending.retainAll(activeIds)
                permissionDenied.retainAll(activeIds)
                for (dev in hostDevices) {
                    val hasPerm = try {
                        um.hasPermission(dev)
                    } catch (_: Throwable) {
                        false
                    }
                    if (hasPerm) {
                        permissionPending.remove(dev.deviceId)
                        permissionDenied.remove(dev.deviceId)
                    }
                    hostArray.put(
                        JSONObject()
                            .put("deviceId", dev.deviceId)
                            .put("name", deviceDisplayName(dev))
                            .put("vid", dev.vendorId)
                            .put("pid", dev.productId)
                            .put("hasPermission", hasPerm)
                            .put("permissionPending", permissionPending.contains(dev.deviceId))
                            .put("permissionDenied", permissionDenied.contains(dev.deviceId))
                            .put("opened", openDeviceId == dev.deviceId && openConnection != null),
                    )
                }
            }
        }
        root.put("usbHost", hostArray)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val am = audioManager
            if (am != null) {
                try {
                    val direct = JSONArray()
                    for (p in am.getDirectProfilesForAttributes(mediaAttributes)) {
                        val pRates = JSONArray()
                        for (r in p.sampleRates) pRates.put(r)
                        val pMasks = JSONArray()
                        for (cm in p.channelMasks) pMasks.put(cm)
                        direct.put(
                            JSONObject()
                                .put("format", p.format)
                                .put("encapsulation", p.encapsulationType)
                                .put("rates", pRates)
                                .put("masks", pMasks),
                        )
                    }
                    root.put("directProfiles", direct)
                } catch (e: Throwable) {
                    Log.w(TAG, "getDirectProfilesForAttributes failed", e)
                }
            }
        }
        return root.toString()
    }

    private fun requestUsbPermission(usbDeviceId: Int, force: Boolean): String {
        val ctx = appContext ?: return "error: no context"
        val um = usbManager ?: return "error: no UsbManager"
        val device = usbHostAudioDevices().firstOrNull { it.deviceId == usbDeviceId }
            ?: return "error: USB host device $usbDeviceId is gone"
        if (um.hasPermission(device)) {
            synchronized(usbLock) {
                permissionPending.remove(usbDeviceId)
                permissionDenied.remove(usbDeviceId)
            }
            return "granted"
        }
        synchronized(usbLock) {
            if (force) {
                permissionDenied.remove(usbDeviceId)
            } else if (permissionDenied.contains(usbDeviceId)) {
                return "denied"
            }
            if (permissionPending.contains(usbDeviceId)) {
                return "pending"
            }
            permissionPending.add(usbDeviceId)
        }
        val intent = Intent(permissionAction(ctx)).apply {
            setPackage(ctx.packageName)
        }
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pi = PendingIntent.getBroadcast(ctx, usbDeviceId, intent, flags)
        return try {
            um.requestPermission(device, pi)
            Log.i(TAG, "Requested USB permission for ${deviceDisplayName(device)} (id=$usbDeviceId)")
            "requested"
        } catch (e: Throwable) {
            synchronized(usbLock) { permissionPending.remove(usbDeviceId) }
            "error: requestPermission failed: ${e.javaClass.simpleName}: ${e.message}"
        }
    }

    private fun resetDeniedPermissions(): String {
        synchronized(usbLock) {
            permissionDenied.clear()
        }
        return "ok"
    }

    private fun openUsbHost(usbDeviceId: Int): String {
        val um = usbManager ?: return "error: no UsbManager"
        val device = usbHostAudioDevices().firstOrNull { it.deviceId == usbDeviceId }
            ?: return "error: USB host device $usbDeviceId is gone"
        if (!um.hasPermission(device)) {
            return "error: USB permission not granted for ${deviceDisplayName(device)}"
        }
        val conn: UsbDeviceConnection
        synchronized(usbLock) {
            val existing = openConnection
            if (openDeviceId == usbDeviceId && existing != null && existing.fileDescriptor >= 0) {
                conn = existing
            } else {
                closeOpenConnectionLocked()
                val opened = um.openDevice(device)
                    ?: return "error: UsbManager.openDevice returned null for ${deviceDisplayName(device)}"
                if (opened.fileDescriptor < 0) {
                    opened.close()
                    return "error: UsbDeviceConnection returned invalid fd"
                }
                openDeviceId = usbDeviceId
                openConnection = opened
                conn = opened
            }
        }
        val raw = conn.rawDescriptors ?: ByteArray(0)
        return JSONObject()
            .put("deviceId", usbDeviceId)
            .put("fd", conn.fileDescriptor)
            .put("name", deviceDisplayName(device))
            .put("vid", device.vendorId)
            .put("pid", device.productId)
            .put("rawDescriptors", Base64.encodeToString(raw, Base64.NO_WRAP))
            .toString()
    }

    private fun closeUsbHost(expectedDeviceId: Int?): String {
        synchronized(usbLock) {
            if (expectedDeviceId == null || openDeviceId == expectedDeviceId) {
                closeOpenConnectionLocked()
            }
        }
        return "ok"
    }

    private fun setPreferred(deviceId: Int, encoding: Int, rate: Int, mask: Int): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            return "error: requires Android 14"
        }
        if (!hasModifyAudioSettings()) {
            return "error: missing MODIFY_AUDIO_SETTINGS permission"
        }
        val am = audioManager ?: return "error: no AudioManager"
        val device = usbOutputs().firstOrNull { it.id == deviceId }
            ?: return "error: device $deviceId is gone"
        // 用 HAL 自己返回的那条属性。ColorOS 这类系统只给 MIXER_BEHAVIOR_DEFAULT，
        // 自己造一条 BIT_PERFECT 会被拒绝，DAC 就停在最高采样率。
        val supported = am.getSupportedMixerAttributes(device)
        fun formatMatches(attr: AudioMixerAttributes): Boolean {
            val format = attr.format
            if (format.encoding != encoding || format.sampleRate != rate) return false
            val channelMask = format.channelMask
            return channelMask == mask || channelMask == 0 || mask == 0
        }
        val matched = supported
            .filter { formatMatches(it) }
            .sortedWith(
                compareBy<AudioMixerAttributes>(
                    {
                        when (it.mixerBehavior) {
                            AudioMixerAttributes.MIXER_BEHAVIOR_BIT_PERFECT -> 0
                            AudioMixerAttributes.MIXER_BEHAVIOR_DEFAULT -> 1
                            else -> 2
                        }
                    },
                    { if (it.format.channelMask == mask) 0 else 1 },
                ),
            )
        val candidates = if (matched.isNotEmpty()) {
            matched
        } else {
            listOf(
                AudioMixerAttributes.Builder(
                    AudioFormat.Builder()
                        .setEncoding(encoding)
                        .setSampleRate(rate)
                        .setChannelMask(mask)
                        .build(),
                ).setMixerBehavior(AudioMixerAttributes.MIXER_BEHAVIOR_DEFAULT).build(),
            )
        }
        am.clearPreferredMixerAttributes(legacyMediaAttributes, device)
        for (attrs in candidates) {
            for (audioAttrs in listOf(mediaAttributes, legacyMediaAttributes)) {
                if (am.setPreferredMixerAttributes(audioAttrs, device, attrs)) {
                    val active = try {
                        am.getPreferredMixerAttributes(audioAttrs, device)
                    } catch (_: Throwable) {
                        null
                    }
                    if (active != null) {
                        val af = active.format
                        Log.i(
                            TAG,
                            "preferred mixer active on $deviceId: enc=${af.encoding} rate=${af.sampleRate} mask=${af.channelMask} behavior=${active.mixerBehavior}",
                        )
                    }
                    return "ok"
                }
            }
        }
        val first = candidates.first()
        return "error: setPreferredMixerAttributes rejected $encoding/$rate/$mask behavior ${first.mixerBehavior} (candidates=${candidates.size})"
    }

    private fun clearPreferred(deviceId: Int): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) return "ok"
        val am = audioManager ?: return "error: no AudioManager"
        // 设备已经拔掉时系统会自己清掉首选属性。
        val device = usbOutputs().firstOrNull { it.id == deviceId } ?: return "ok"
        val cleared = am.clearPreferredMixerAttributes(mediaAttributes, device)
        val clearedLegacy = am.clearPreferredMixerAttributes(legacyMediaAttributes, device)
        return if (cleared || clearedLegacy) "ok" else "error: clear rejected"
    }

    @JvmStatic
    private external fun nativeUsbDevicesChanged()

    @JvmStatic
    private external fun nativeRelease()
}
