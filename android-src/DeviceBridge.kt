package com.xiaofangkuai.couple_space

import android.app.Activity
import android.app.AppOpsManager
import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.admin.DevicePolicyManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.AudioAttributes
import android.media.ImageReader
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.PowerManager
import android.os.Process
import android.provider.CallLog
import android.provider.Settings
import android.speech.tts.TextToSpeech
import android.util.Base64
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.Calendar
import java.util.Locale
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference
import kotlin.concurrent.thread
import kotlin.math.max
import kotlin.math.min
import kotlin.math.round

// 设备事件队列: SharedPreferences 持久化, 服务被杀/重启后上次事件时间仍在, 时长可续算
object DeviceEvents {
    private const val PREFS = "aimely_device_events"
    private const val KEY_QUEUE = "queue"
    private const val KEY_LAST_AT = "last_at"
    private const val KEY_LAST_TYPE = "last_type"
    private const val MAX_QUEUE = 500
    private val lock = Any()

    fun enqueue(ctx: Context, type: String) {
        synchronized(lock) {
            try {
                val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                val now = System.currentTimeMillis()
                val lastAt = prefs.getLong(KEY_LAST_AT, 0L)
                val lastType = prefs.getString(KEY_LAST_TYPE, null)
                val since = if (lastAt > 0L) max(0L, now - lastAt) else 0L
                val ev = JSONObject()
                ev.put("type", type)
                ev.put("at", now)
                ev.put("sinceLastMs", since)
                if (lastType != null) ev.put("prevType", lastType)
                // 常用时长直接给好: 熄屏时这次亮屏多久 / 亮屏时刚熄了多久
                if (type == "screen_off" && (lastType == "screen_on" || lastType == "user_present")) {
                    ev.put("screenOnMs", since)
                }
                if ((type == "screen_on" || type == "user_present") && lastType == "screen_off") {
                    ev.put("screenOffMs", since)
                }
                val queue = try {
                    JSONArray(prefs.getString(KEY_QUEUE, "[]") ?: "[]")
                } catch (_: Exception) {
                    JSONArray()
                }
                queue.put(ev)
                while (queue.length() > MAX_QUEUE) queue.remove(0)
                // commit 同步落盘: 广播不频繁, 进程随时被杀也不能丢
                prefs.edit()
                    .putString(KEY_QUEUE, queue.toString())
                    .putLong(KEY_LAST_AT, now)
                    .putString(KEY_LAST_TYPE, type)
                    .commit()
            } catch (_: Exception) {
            }
        }
    }

    fun drain(ctx: Context): List<Map<String, Any?>> {
        synchronized(lock) {
            val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val raw = prefs.getString(KEY_QUEUE, "[]") ?: "[]"
            // 只清队列, 保留 last_at/last_type 供下次算时长
            prefs.edit().remove(KEY_QUEUE).commit()
            val out = mutableListOf<Map<String, Any?>>()
            try {
                val queue = JSONArray(raw)
                for (i in 0 until queue.length()) {
                    val ev = queue.optJSONObject(i) ?: continue
                    val map = LinkedHashMap<String, Any?>()
                    val keys = ev.keys()
                    while (keys.hasNext()) {
                        val k = keys.next()
                        map[k] = ev.opt(k)
                    }
                    out.add(map)
                }
            } catch (_: Exception) {
            }
            return out
        }
    }
}

// Aimely 原生设备桥: MethodChannel com.xiaofangkuai.couple_space/device
object DeviceBridge {
    const val CHANNEL = "com.xiaofangkuai.couple_space/device"
    private const val REQ_CAPTURE = 9101
    private const val REQ_CALL_LOG = 9102
    private const val CH_LOCK_CARD = "aimely_lock_card"
    private const val NOTIF_LOCK_CARD = 1002

    @Volatile private var pendingCapture: MethodChannel.Result? = null
    @Volatile private var pendingCallLog: MethodChannel.Result? = null
    @Volatile private var captureResultCode: Int = Activity.RESULT_CANCELED
    @Volatile private var captureData: Intent? = null
    private val capturing = AtomicBoolean(false)

    @Volatile private var tts: TextToSpeech? = null
    @Volatile private var ttsReady = false
    @Volatile private var pendingSpeak: String? = null

    fun attach(activity: Activity, flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                try {
                    handle(activity, call.method, call.arguments, result)
                } catch (e: Exception) {
                    result.error("DEVICE_ERROR", e.message, null)
                }
            }
    }

    private fun argMap(arguments: Any?): Map<*, *>? = arguments as? Map<*, *>

    private fun handle(activity: Activity, method: String, arguments: Any?, result: MethodChannel.Result) {
        when (method) {
            "getState" -> result.success(state(activity))
            "openUsageAccess" -> result.success(openUsageAccess(activity))
            "appLabels" -> {
                val pkgs = (argMap(arguments)?.get("pkgs") as? List<*>)?.mapNotNull { it as? String } ?: emptyList()
                val cache = HashMap<String, String>()
                result.success(pkgs.associateWith { appLabel(activity, it, cache) })
            }
            "getUsageStats" -> {
                val dayOffset = (argMap(arguments)?.get("dayOffset") as? Number)?.toInt() ?: 0
                thread {
                    try {
                        val stats = usageStats(activity, dayOffset)
                        postMain { result.success(stats) }
                    } catch (e: Exception) {
                        postMain { result.error("USAGE_ERROR", e.message, null) }
                    }
                }
            }
            "requestCallLogPermission" -> requestCallLogPermission(activity, result)
            "getCallLogs" -> thread {
                try {
                    val logs = callLogs(activity)
                    postMain { result.success(logs) }
                } catch (e: Exception) {
                    postMain { result.error("CALL_LOG_ERROR", e.message, null) }
                }
            }
            "isDeviceAdmin" -> result.success(isDeviceAdmin(activity))
            "requestDeviceAdmin" -> result.success(requestDeviceAdmin(activity))
            "lockNow" -> result.success(lockNow(activity))
            "speak" -> {
                val text = argMap(arguments)?.get("text") as? String ?: ""
                result.success(speak(activity, text))
            }
            "startRecord" -> result.success(startRecord(activity))
            "stopRecord" -> thread {
                val r = try { stopRecord() } catch (_: Exception) { null }
                postMain { result.success(r) }
            }
            "cancelRecord" -> result.success(cancelRecord())
            "playAudio" -> {
                val data = argMap(arguments)?.get("data") as? String ?: ""
                playAudio(activity, data, result)
            }
            "requestScreenCapture" -> requestScreenCapture(activity, result)
            "captureScreen" -> thread {
                val b64 = try {
                    captureScreen(activity)
                } catch (_: Exception) {
                    null
                }
                postMain { result.success(b64) }
            }
            "updateLockCard" -> {
                val title = argMap(arguments)?.get("title") as? String ?: "Aimely"
                val body = argMap(arguments)?.get("body") as? String ?: ""
                result.success(updateLockCard(activity, title, body))
            }
            // 与 Dart 侧约定: {events: [...]} 并清空队列
            "drainEvents" -> result.success(
                linkedMapOf<String, Any?>("events" to DeviceEvents.drain(activity)))
            else -> result.notImplemented()
        }
    }

    private fun postMain(block: () -> Unit) {
        Handler(Looper.getMainLooper()).post(block)
    }

    // ---------- 状态 ----------

    private fun hasPermission(ctx: Context, permission: String): Boolean =
        ctx.checkPermission(permission, Process.myPid(), Process.myUid()) ==
            PackageManager.PERMISSION_GRANTED

    private fun hasUsageAccess(ctx: Context): Boolean {
        return try {
            val appOps = ctx.getSystemService(Context.APP_OPS_SERVICE) as? AppOpsManager
                ?: return false
            val mode = if (Build.VERSION.SDK_INT >= 29) {
                appOps.unsafeCheckOpNoThrow(
                    AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), ctx.packageName)
            } else {
                @Suppress("DEPRECATION")
                appOps.checkOpNoThrow(
                    AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), ctx.packageName)
            }
            mode == AppOpsManager.MODE_ALLOWED ||
                (mode == AppOpsManager.MODE_DEFAULT &&
                    hasPermission(ctx, "android.permission.PACKAGE_USAGE_STATS"))
        } catch (_: Exception) {
            false
        }
    }

    private fun adminComponent(ctx: Context): ComponentName =
        ComponentName(ctx, AimelyDeviceAdminReceiver::class.java)

    private fun isDeviceAdmin(ctx: Context): Boolean {
        return try {
            val dpm = ctx.getSystemService(Context.DEVICE_POLICY_SERVICE) as? DevicePolicyManager
            dpm?.isAdminActive(adminComponent(ctx)) == true
        } catch (_: Exception) {
            false
        }
    }

    private fun state(ctx: Context): Map<String, Any?> {
        val pm = ctx.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val interactive = pm?.isInteractive == true
        val km = ctx.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
        val locked = km?.isKeyguardLocked == true
        var battery = -1
        var charging = false
        try {
            val intent = ctx.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
            if (intent != null) {
                val level = intent.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
                val scale = intent.getIntExtra(BatteryManager.EXTRA_SCALE, -1)
                if (level >= 0 && scale > 0) battery = level * 100 / scale
                val status = intent.getIntExtra(BatteryManager.EXTRA_STATUS, -1)
                charging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
                    status == BatteryManager.BATTERY_STATUS_FULL
            }
        } catch (_: Exception) {
        }
        return linkedMapOf<String, Any?>(
            "interactive" to interactive,
            "screenOn" to interactive,
            "locked" to locked,
            "battery" to battery,
            "charging" to charging,
            "usageAccess" to hasUsageAccess(ctx),
            "deviceAdmin" to isDeviceAdmin(ctx),
            "callLogPermission" to hasPermission(ctx, "android.permission.READ_CALL_LOG"),
            "backgroundLocation" to hasPermission(ctx, "android.permission.ACCESS_BACKGROUND_LOCATION")
        )
    }

    private fun openUsageAccess(activity: Activity): Boolean {
        return try {
            activity.startActivity(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS))
            true
        } catch (_: Exception) {
            try {
                activity.startActivity(Intent(Settings.ACTION_SETTINGS))
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    // ---------- 使用情况 (UsageStatsManager 真实事件聚合) ----------

    // 应用名动态查询(2026-12-21 东东定版: 有多少软件弄多少, 不写死对照表):
    // AndroidManifest 的 <queries> 声明 MAIN/LAUNCHER 意图后, 所有带桌面图标的
    // 已装应用对本 App 可见, PackageManager 直接给真实应用名(中文系统即中文名),
    // 发送端把真实名随统计一起同步, 接收端照显示。不申请 QUERY_ALL_PACKAGES。
    @Volatile private var launcherLabels: Map<String, String>? = null
    @Volatile private var launcherLabelsAt = 0L

    private fun loadLauncherLabels(ctx: Context): Map<String, String> {
        // 缓存 1 小时: 新装应用不用重启 App 也能查到名字
        launcherLabels?.let {
            if (System.currentTimeMillis() - launcherLabelsAt < 3600000L) return it
        }
        val map = HashMap<String, String>()
        try {
            val pm = ctx.packageManager
            for (category in listOf(Intent.CATEGORY_LAUNCHER, Intent.CATEGORY_HOME)) {
                val intent = Intent(Intent.ACTION_MAIN).addCategory(category)
                @Suppress("DEPRECATION")
                val infos = pm.queryIntentActivities(intent, 0)
                for (info in infos) {
                    val pkg = info.activityInfo?.packageName ?: continue
                    val label = info.loadLabel(pm)?.toString()?.trim().orEmpty()
                    if (label.isNotEmpty() && label != pkg) map.putIfAbsent(pkg, label)
                }
            }
        } catch (_: Exception) {
        }
        launcherLabels = map
        launcherLabelsAt = System.currentTimeMillis()
        return map
    }

    private fun appLabel(ctx: Context, pkg: String, cache: MutableMap<String, String>): String {
        cache[pkg]?.let { return it }
        var label = loadLauncherLabels(ctx)[pkg].orEmpty()
        if (label.isEmpty()) {
            // 无桌面图标的系统组件(电话界面/系统界面等)再直查 PackageManager,
            // queries 意图覆盖到的(DIAL 等)也能拿到真实名
            label = try {
                val pm = ctx.packageManager
                @Suppress("DEPRECATION")
                pm.getApplicationLabel(pm.getApplicationInfo(pkg, 0)).toString().trim()
            } catch (_: Exception) {
                ""
            }
        }
        // 实在查不到(对方旧版/无图标系统组件)也不把英文包名甩给用户
        val fixed = if (label.isEmpty() || label == pkg) "其他应用" else label
        cache[pkg] = fixed
        return fixed
    }

    private fun minutesOf(ms: Long): Double = round(ms / 6000.0) / 10.0

    private fun usageStats(ctx: Context, dayOffset: Int): Map<String, Any?> {
        val empty = linkedMapOf<String, Any?>(
            "apps" to emptyList<Map<String, Any?>>(),
            "timeline" to emptyList<Map<String, Any?>>(),
            "totalMinutes" to 0.0, "usageVersion" to 2,
            "generatedAt" to System.currentTimeMillis()
        )
        val usm = ctx.getSystemService(Context.USAGE_STATS_SERVICE) as? UsageStatsManager
            ?: return empty
        val cal = Calendar.getInstance()
        cal.add(Calendar.DAY_OF_YEAR, -max(0, dayOffset))
        cal.set(Calendar.HOUR_OF_DAY, 0); cal.set(Calendar.MINUTE, 0)
        cal.set(Calendar.SECOND, 0); cal.set(Calendar.MILLISECOND, 0)
        val dayStart = cal.timeInMillis
        cal.add(Calendar.DAY_OF_YEAR, 1)
        val dayEnd = min(cal.timeInMillis, System.currentTimeMillis())
        if (dayEnd <= dayStart) return empty
        val elapsedMs = dayEnd - dayStart

        // 往前多查 12 小时接住跨零点会话。关键修正(2026-12-21 东东截图:
        // 微信0次16.5h、Aimely1次15.8h、总34h): 手机同一时刻只有一个前台
        // 应用, 按单前台配对 RESUMED/PAUSED。旧版按 Activity 层数计数,
        // 同一 Activity 重复 RESUMED 或 PAUSED 漏报时层数永不归零, 会话
        // 被截到当天结束, 多个应用重叠计时总和超过一天。
        val queryStart = dayStart - 12L * 60 * 60 * 1000
        val events = usm.queryEvents(queryStart, dayEnd) ?: return empty
        val event = UsageEvents.Event()
        var fgPkg: String? = null
        var fgSince = 0L
        var fgCounted = false
        val openActivities = HashSet<String>() // pkg/class, 同 Activity 重复 RESUMED 去重
        val totalMs = HashMap<String, Long>()
        val counts = HashMap<String, Int>()
        val sessions = mutableListOf<Triple<String, Long, Long>>()
        var lastClosedPkg: String? = null
        var lastClosedAt = 0L

        fun closeForeground(until: Long) {
            val pkg = fgPkg ?: return
            val s = max(fgSince, dayStart)
            val e = min(until, dayEnd)
            if (e > s) {
                totalMs[pkg] = (totalMs[pkg] ?: 0L) + (e - s)
                if (e - s >= 5000) sessions.add(Triple(pkg, s, e))
                // 跨零点会话: 今天确实在用, 次数至少记 1, 不再 0 次却十几小时
                if (!fgCounted) counts[pkg] = (counts[pkg] ?: 0) + 1
            }
            lastClosedPkg = pkg; lastClosedAt = until
            fgPkg = null; openActivities.clear()
        }
        fun openForeground(pkg: String, ts: Long) {
            fgPkg = pkg; fgSince = ts
            // 同应用 5 秒内关了又开是 Activity 切换, 不重复计次数
            val reopen = pkg == lastClosedPkg && ts - lastClosedAt in 0..5000
            fgCounted = reopen
            if (!reopen && ts in dayStart until dayEnd) {
                counts[pkg] = (counts[pkg] ?: 0) + 1
                fgCounted = true
            }
        }

        while (events.hasNextEvent()) {
            events.getNextEvent(event)
            val pkg = event.packageName ?: continue
            val ts = event.timeStamp
            if (ts > dayEnd) continue
            when (event.eventType) {
                UsageEvents.Event.ACTIVITY_RESUMED -> {
                    val key = pkg + "/" + (event.className ?: "")
                    if (pkg == fgPkg) {
                        openActivities.add(key) // 同应用内切换, 会话不断、次数不加
                    } else {
                        closeForeground(ts) // 切到新应用, 旧的在这一刻结束
                        openForeground(pkg, ts)
                        openActivities.add(key)
                    }
                }
                // 不用 ACTIVITY_STOPPED 关会话: 旧实例的 STOPPED 可能在同类新实例
                // RESUMED 之后才到, 会误关正在前台的应用; PAUSED 必在它之前。
                UsageEvents.Event.ACTIVITY_PAUSED -> {
                    if (pkg == fgPkg) {
                        openActivities.remove(pkg + "/" + (event.className ?: ""))
                        if (openActivities.isEmpty()) closeForeground(ts)
                    }
                    // 非前台应用的 PAUSED 是迟到/漏配对事件, 忽略, 不制造负时长
                }
                // 熄屏/锁屏/关机: 前台会话到此结束, 不截到当天结束硬算
                UsageEvents.Event.SCREEN_NON_INTERACTIVE,
                UsageEvents.Event.KEYGUARD_SHOWN,
                UsageEvents.Event.DEVICE_SHUTDOWN -> closeForeground(ts)
            }
        }
        closeForeground(dayEnd)

        val labelCache = HashMap<String, String>()
        // 封顶: 单应用和总和都不超过今天已流逝时间(<=24h), 单前台配对本已保证
        val capped = totalMs.mapValues { min(it.value, elapsedMs) }
        val apps = (capped.keys + counts.keys).toSet()
            .filter { (capped[it] ?: 0L) > 0L || (counts[it] ?: 0) > 0 }
            .sortedByDescending { capped[it] ?: 0L }
            .take(50)
            .map { pkg ->
                val ms = capped[pkg] ?: 0L
                linkedMapOf<String, Any?>(
                    "name" to appLabel(ctx, pkg, labelCache),
                    "pkg" to pkg,
                    "count" to max(counts[pkg] ?: 0, if (ms >= 60000) 1 else 0),
                    "minutes" to minutesOf(ms)
                )
            }
        val merged = mutableListOf<Triple<String, Long, Long>>()
        for (sess in sessions.sortedBy { it.second }) {
            val last = merged.lastOrNull()
            if (last != null && last.first == sess.first &&
                sess.second - last.third <= 120000) {
                merged[merged.lastIndex] = Triple(last.first, last.second, sess.third)
            } else merged.add(sess)
        }
        val timeline = merged.sortedByDescending { it.second }.take(60).map { (pkg, st, en) ->
            linkedMapOf<String, Any?>(
                "name" to appLabel(ctx, pkg, labelCache),
                "pkg" to pkg, "start" to st, "end" to en,
                "minutes" to minutesOf(en - st)
            )
        }
        return linkedMapOf<String, Any?>(
            "apps" to apps, "timeline" to timeline,
            "totalMinutes" to minutesOf(min(capped.values.sum(), elapsedMs)),
            "usageVersion" to 2, "generatedAt" to System.currentTimeMillis())
    }

    // ---------- 通话记录 (有备注: 备注名+尾号; 无备注: 全部号码, 东东定版) ----------

    private fun requestCallLogPermission(activity: Activity, result: MethodChannel.Result) {
        if (hasPermission(activity, "android.permission.READ_CALL_LOG")) {
            result.success(true)
            return
        }
        if (pendingCallLog != null || Build.VERSION.SDK_INT < 23) {
            result.success(false)
            return
        }
        pendingCallLog = result
        try {
            activity.requestPermissions(
                arrayOf("android.permission.READ_CALL_LOG"), REQ_CALL_LOG)
        } catch (_: Exception) {
            pendingCallLog = null
            result.success(false)
        }
    }

    private fun callLogs(ctx: Context): Map<String, Any?> {
        val calls = mutableListOf<Map<String, Any?>>()
        if (!hasPermission(ctx, "android.permission.READ_CALL_LOG")) {
            return linkedMapOf<String, Any?>("calls" to calls)
        }
        val projection = arrayOf(
            CallLog.Calls.NUMBER, CallLog.Calls.TYPE,
            CallLog.Calls.DURATION, CallLog.Calls.DATE,
            CallLog.Calls.CACHED_NAME
        )
        ctx.contentResolver.query(
            CallLog.Calls.CONTENT_URI, projection, null, null,
            CallLog.Calls.DATE + " DESC"
        )?.use { cursor ->
            val iNumber = cursor.getColumnIndex(CallLog.Calls.NUMBER)
            val iType = cursor.getColumnIndex(CallLog.Calls.TYPE)
            val iDuration = cursor.getColumnIndex(CallLog.Calls.DURATION)
            val iDate = cursor.getColumnIndex(CallLog.Calls.DATE)
            val iName = cursor.getColumnIndex(CallLog.Calls.CACHED_NAME)
            while (cursor.moveToNext() && calls.size < 100) {
                val rawNumber = if (iNumber >= 0) cursor.getString(iNumber) else null
                val digits = rawNumber?.filter { it.isDigit() } ?: ""
                val remark = if (iName >= 0) cursor.getString(iName)?.trim() else null
                // 有备注只给尾号; 无备注给全部号码(双方同意+Plus+自有通道才同步)
                val masked: String? = when {
                    rawNumber.isNullOrEmpty() -> null
                    !remark.isNullOrEmpty() && digits.length >= 4 ->
                        "****" + digits.takeLast(4)
                    else -> rawNumber.trim()
                }
                val type = when (if (iType >= 0) cursor.getInt(iType) else -1) {
                    CallLog.Calls.INCOMING_TYPE -> "incoming"
                    CallLog.Calls.OUTGOING_TYPE -> "outgoing"
                    CallLog.Calls.MISSED_TYPE -> "missed"
                    CallLog.Calls.VOICEMAIL_TYPE -> "voicemail"
                    CallLog.Calls.REJECTED_TYPE -> "rejected"
                    CallLog.Calls.BLOCKED_TYPE -> "blocked"
                    CallLog.Calls.ANSWERED_EXTERNALLY_TYPE -> "answered_externally"
                    else -> "unknown"
                }
                calls.add(
                    linkedMapOf<String, Any?>(
                        "type" to type,
                        "name" to remark?.takeIf { it.isNotEmpty() },
                        "number" to masked,
                        "duration" to if (iDuration >= 0) cursor.getInt(iDuration) else 0,
                        "at" to if (iDate >= 0) cursor.getLong(iDate) else 0L
                    )
                )
            }
        }
        return linkedMapOf<String, Any?>("calls" to calls)
    }

    // ---------- 设备管理员 / 锁屏 ----------

    private fun requestDeviceAdmin(activity: Activity): Boolean {
        if (isDeviceAdmin(activity)) return true
        return try {
            val intent = Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN)
            intent.putExtra(DevicePolicyManager.EXTRA_DEVICE_ADMIN, adminComponent(activity))
            intent.putExtra(
                DevicePolicyManager.EXTRA_ADD_EXPLANATION,
                "开启后，Ta 才能远程帮你锁屏（只能锁屏，不能擦除数据）")
            activity.startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun lockNow(ctx: Context): Boolean {
        if (!isDeviceAdmin(ctx)) return false
        return try {
            val dpm = ctx.getSystemService(Context.DEVICE_POLICY_SERVICE) as? DevicePolicyManager
                ?: return false
            dpm.lockNow()
            true
        } catch (_: Exception) {
            false
        }
    }

    // ---------- TTS 中文朗读 ----------

    private fun speak(ctx: Context, text: String): Boolean {
        if (text.isBlank()) return false
        val existing = tts
        if (existing != null && ttsReady) {
            return speakNow(existing, text)
        }
        pendingSpeak = text
        if (existing == null) {
            val appCtx = ctx.applicationContext
            tts = TextToSpeech(appCtx) { status ->
                if (status == TextToSpeech.SUCCESS) {
                    val engine = tts
                    if (engine != null) {
                        val langResult = engine.setLanguage(Locale.SIMPLIFIED_CHINESE)
                        if (langResult == TextToSpeech.LANG_MISSING_DATA ||
                            langResult == TextToSpeech.LANG_NOT_SUPPORTED
                        ) {
                            engine.setLanguage(Locale.CHINA)
                        }
                        engine.setSpeechRate(1.0f)
                        ttsReady = true
                        pendingSpeak?.let { queued ->
                            pendingSpeak = null
                            speakNow(engine, queued)
                        }
                    }
                } else {
                    // 初始化失败清掉, 下次 speak 重新尝试
                    tts = null
                    ttsReady = false
                    pendingSpeak = null
                }
            }
        }
        return true
    }

    private fun speakNow(engine: TextToSpeech, text: String): Boolean {
        return try {
            engine.speak(
                text, TextToSpeech.QUEUE_FLUSH, null,
                "aimely-" + System.currentTimeMillis()
            ) == TextToSpeech.SUCCESS
        } catch (_: Exception) {
            false
        }
    }

    // ---------- 录音播报: 按住录音 AAC, 对方自动播放 ----------

    @Volatile private var recorder: MediaRecorder? = null
    @Volatile private var recordFile: File? = null
    @Volatile private var recordStartAt: Long = 0
    @Volatile private var player: MediaPlayer? = null

    private fun startRecord(ctx: Context): Boolean {
        if (!hasPermission(ctx, "android.permission.RECORD_AUDIO")) return false
        cancelRecord()
        return try {
            val f = File(ctx.cacheDir, "aimely_voice_${System.currentTimeMillis()}.m4a")
            @Suppress("DEPRECATION")
            val rec = if (Build.VERSION.SDK_INT >= 31) MediaRecorder(ctx) else MediaRecorder()
            rec.setAudioSource(MediaRecorder.AudioSource.MIC)
            rec.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            rec.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            rec.setAudioSamplingRate(16000)
            rec.setAudioChannels(1)
            rec.setAudioEncodingBitRate(32000)
            rec.setMaxDuration(60000)
            rec.setOutputFile(f.absolutePath)
            rec.prepare()
            rec.start()
            recorder = rec
            recordFile = f
            recordStartAt = System.currentTimeMillis()
            true
        } catch (_: Exception) {
            recorder = null
            false
        }
    }

    private fun stopRecord(): Map<String, Any?>? {
        val rec = recorder ?: return null
        recorder = null
        val durMs = System.currentTimeMillis() - recordStartAt
        try { rec.stop() } catch (_: Exception) {}
        try { rec.release() } catch (_: Exception) {}
        val f = recordFile
        recordFile = null
        if (f == null || !f.exists() || f.length() == 0L) return null
        val bytes = f.readBytes()
        try { f.delete() } catch (_: Exception) {}
        return linkedMapOf(
            "data" to Base64.encodeToString(bytes, Base64.NO_WRAP),
            "durMs" to durMs
        )
    }

    private fun cancelRecord(): Boolean {
        val rec = recorder
        recorder = null
        if (rec != null) {
            try { rec.stop() } catch (_: Exception) {}
            try { rec.release() } catch (_: Exception) {}
        }
        try { recordFile?.delete() } catch (_: Exception) {}
        recordFile = null
        return true
    }

    // 播放完成才回调 result(true), 失败 result(false), Dart 侧据此发播放完提示
    private fun playAudio(ctx: Context, b64: String, result: MethodChannel.Result) {
        if (b64.isBlank()) { result.success(false); return }
        thread {
            var done = false
            fun finish(ok: Boolean) {
                if (done) return
                done = true
                postMain { result.success(ok) }
            }
            try {
                val bytes = Base64.decode(b64, Base64.DEFAULT)
                val f = File(ctx.cacheDir, "aimely_voice_play_${System.currentTimeMillis()}.m4a")
                f.writeBytes(bytes)
                postMain {
                    try {
                        player?.release()
                        val mp = MediaPlayer()
                        player = mp
                        mp.setAudioAttributes(
                            AudioAttributes.Builder()
                                .setUsage(AudioAttributes.USAGE_MEDIA)
                                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                                .build()
                        )
                        mp.setDataSource(f.absolutePath)
                        mp.setOnCompletionListener {
                            try { it.release() } catch (_: Exception) {}
                            if (player === it) player = null
                            try { f.delete() } catch (_: Exception) {}
                            finish(true)
                        }
                        mp.setOnErrorListener { p, _, _ ->
                            try { p.release() } catch (_: Exception) {}
                            if (player === p) player = null
                            try { f.delete() } catch (_: Exception) {}
                            finish(false)
                            true
                        }
                        mp.prepare()
                        mp.start()
                    } catch (_: Exception) {
                        try { f.delete() } catch (_: Exception) {}
                        finish(false)
                    }
                }
            } catch (_: Exception) {
                finish(false)
            }
        }
    }

    // ---------- 截屏 (MediaProjection, 单帧 JPEG base64) ----------

    private fun requestScreenCapture(activity: Activity, result: MethodChannel.Result) {
        if (pendingCapture != null) {
            result.success(false)
            return
        }
        val mpm = activity.getSystemService(Context.MEDIA_PROJECTION_SERVICE)
            as? MediaProjectionManager
        if (mpm == null) {
            result.success(false)
            return
        }
        pendingCapture = result
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(mpm.createScreenCaptureIntent(), REQ_CAPTURE)
        } catch (_: Exception) {
            pendingCapture = null
            result.success(false)
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQ_CAPTURE) return false
        val granted = resultCode == Activity.RESULT_OK && data != null
        if (granted) {
            captureResultCode = resultCode
            captureData = data
        }
        val pending = pendingCapture
        pendingCapture = null
        pending?.success(granted)
        return true
    }

    fun onRequestPermissionsResult(
        requestCode: Int,
        @Suppress("UNUSED_PARAMETER") permissions: Array<out String>,
        grantResults: IntArray
    ): Boolean {
        if (requestCode != REQ_CALL_LOG) return false
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        val pending = pendingCallLog
        pendingCallLog = null
        pending?.success(granted)
        return true
    }

    private fun captureScreen(activity: Activity): String? {
        if (!capturing.compareAndSet(false, true)) return null
        var wakeLock: PowerManager.WakeLock? = null
        var projection: MediaProjection? = null
        var virtualDisplay: VirtualDisplay? = null
        var imageReader: ImageReader? = null
        var handlerThread: HandlerThread? = null
        try {
            val data = captureData ?: return null
            val code = captureResultCode
            if (code != Activity.RESULT_OK) return null
            // Android 14 起授权令牌只能用一次, 用前先消费掉, 下次截屏须重新 requestScreenCapture
            captureData = null
            captureResultCode = Activity.RESULT_CANCELED

            val pm = activity.getSystemService(Context.POWER_SERVICE) as? PowerManager
            wakeLock = pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "aimely:capture")
            try {
                wakeLock?.acquire(15000L)
            } catch (_: Exception) {
            }

            // Android 10+ 必须先有 mediaProjection 类型前台服务在跑, 才能建 VirtualDisplay
            if (!ScreenCaptureService.startAndAwait(activity)) return null

            val mpm = activity.getSystemService(Context.MEDIA_PROJECTION_SERVICE)
                as? MediaProjectionManager ?: return null
            projection = mpm.getMediaProjection(code, data) ?: return null

            handlerThread = HandlerThread("aimely-capture").apply { start() }
            val handler = Handler(handlerThread.looper)
            // Android 14 强制建 VirtualDisplay 前注册 Callback
            projection.registerCallback(object : MediaProjection.Callback() {
                override fun onStop() {}
            }, handler)

            val metrics = activity.resources.displayMetrics
            val width = max(1, metrics.widthPixels)
            val height = max(1, metrics.heightPixels)
            val scale = min(1f, 900f / max(width, height).toFloat())
            val vw = max(1, (width * scale).toInt())
            val vh = max(1, (height * scale).toInt())

            imageReader = ImageReader.newInstance(vw, vh, PixelFormat.RGBA_8888, 2)
            val frameLatch = CountDownLatch(1)
            val frameBitmap = AtomicReference<Bitmap?>(null)
            val frameCount = java.util.concurrent.atomic.AtomicInteger(0)
            imageReader.setOnImageAvailableListener({ reader ->
                var image: android.media.Image? = null
                try {
                    image = reader.acquireLatestImage()
                    if (image != null) {
                        val bmp = imageToBitmap(image, vw, vh)
                        if (bmp != null) {
                            val n = frameCount.incrementAndGet()
                            val previous = frameBitmap.getAndSet(bmp)
                            previous?.recycle()
                            // 首帧偶发全黑/透明, 等下一帧; 最多等 3 帧, 超时用最后一帧兜底
                            if (n >= 3 || !isBlank(bmp)) {
                                frameLatch.countDown()
                            }
                        }
                    }
                } catch (_: Exception) {
                    frameLatch.countDown()
                } finally {
                    try {
                        image?.close()
                    } catch (_: Exception) {
                    }
                }
            }, handler)

            virtualDisplay = projection.createVirtualDisplay(
                "aimely-capture", vw, vh, metrics.densityDpi,
                DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
                imageReader.surface, null, handler
            ) ?: return null

            frameLatch.await(5, TimeUnit.SECONDS)
            val bitmap = frameBitmap.get() ?: return null
            val out = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.JPEG, 65, out)
            bitmap.recycle()
            return Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP)
        } catch (_: Exception) {
            return null
        } finally {
            try {
                virtualDisplay?.release()
            } catch (_: Exception) {
            }
            try {
                imageReader?.close()
            } catch (_: Exception) {
            }
            try {
                projection?.stop()
            } catch (_: Exception) {
            }
            ScreenCaptureService.stop(activity)
            try {
                handlerThread?.quitSafely()
            } catch (_: Exception) {
            }
            try {
                if (wakeLock?.isHeld == true) wakeLock.release()
            } catch (_: Exception) {
            }
            capturing.set(false)
        }
    }

    private fun imageToBitmap(image: android.media.Image, width: Int, height: Int): Bitmap? {
        val planes = image.planes
        if (planes.isEmpty()) return null
        val plane = planes[0]
        val buffer = plane.buffer ?: return null
        val pixelStride = plane.pixelStride
        val rowStride = plane.rowStride
        val rowPadding = rowStride - pixelStride * width
        val paddedWidth = width + if (pixelStride > 0) rowPadding / pixelStride else 0
        val bitmap = Bitmap.createBitmap(paddedWidth, height, Bitmap.Config.ARGB_8888)
        buffer.rewind()
        bitmap.copyPixelsFromBuffer(buffer)
        return if (paddedWidth != width) {
            val cropped = Bitmap.createBitmap(bitmap, 0, 0, width, height)
            bitmap.recycle()
            cropped
        } else {
            bitmap
        }
    }

    private fun isBlank(bitmap: Bitmap): Boolean {
        return try {
            val stepX = max(1, bitmap.width / 16)
            val stepY = max(1, bitmap.height / 16)
            var y = stepY / 2
            while (y < bitmap.height) {
                var x = stepX / 2
                while (x < bitmap.width) {
                    val pixel = bitmap.getPixel(x, y)
                    // 任一采样点非全黑/全透明即视为有内容
                    if ((pixel and 0x00FFFFFF) != 0) return false
                    x += stepX
                }
                y += stepY
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    // ---------- 锁屏卡片 (常驻通知, 锁屏可见) ----------

    private fun updateLockCard(ctx: Context, title: String, body: String): Boolean {
        return try {
            val nm = ctx.getSystemService(NotificationManager::class.java) ?: return false
            val channel = NotificationChannel(
                CH_LOCK_CARD, "锁屏卡片", NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "Ta 留在你锁屏上的话"
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                setSound(null, null)
                enableVibration(false)
            }
            nm.createNotificationChannel(channel)
            val launch = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)
                ?: Intent(ctx, MainActivity::class.java)
            launch.flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            val pending = PendingIntent.getActivity(
                ctx, 1, launch,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            val notification = Notification.Builder(ctx, CH_LOCK_CARD)
                .setSmallIcon(android.R.drawable.ic_dialog_email)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(Notification.BigTextStyle().bigText(body))
                .setContentIntent(pending)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setAutoCancel(false)
                .setCategory(Notification.CATEGORY_STATUS)
                .setVisibility(Notification.VISIBILITY_PUBLIC)
                .build()
            nm.notify(NOTIF_LOCK_CARD, notification)
            true
        } catch (_: Exception) {
            false
        }
    }
}
