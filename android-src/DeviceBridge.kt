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
            "callLogPermission" to hasPermission(ctx, "android.permission.READ_CALL_LOG")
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

    // 常用应用包名对照: Android 11+ 包可见性限制下系统不给名称时,
    // 先查对照表显示中文名, 不把 com.tencent.mm 这种包名甩给用户。
    // 不申请 QUERY_ALL_PACKAGES (酷安/应用市场审核敏感), 只靠对照表+queries 声明。
    private val knownAppLabels = mapOf(
        "com.tencent.mm" to "微信", "com.tencent.mobileqq" to "QQ",
        "com.ss.android.ugc.aweme" to "抖音", "com.ss.android.ugc.aweme.lite" to "抖音极速版",
        "com.smile.gifmaker" to "快手", "com.kuaishou.nebula" to "快手极速版",
        "com.xingin.xhs" to "小红书", "tv.danmaku.bili" to "哔哩哔哩",
        "com.taobao.taobao" to "淘宝", "com.tmall.wireless" to "天猫",
        "com.jingdong.app.mall" to "京东", "com.xunmeng.pinduoduo" to "拼多多",
        "com.eg.android.AlipayGphone" to "支付宝", "com.unionpay" to "云闪付",
        "com.autonavi.minimap" to "高德地图", "com.baidu.BaiduMap" to "百度地图",
        "com.netease.cloudmusic" to "网易云音乐", "com.tencent.qqmusic" to "QQ音乐",
        "com.tencent.qqlive" to "腾讯视频", "com.qiyi.video" to "爱奇艺",
        "com.youku.phone" to "优酷", "com.sina.weibo" to "微博",
        "com.zhihu.android" to "知乎", "com.douban.frodo" to "豆瓣",
        "com.ss.android.article.news" to "今日头条", "com.tencent.news" to "腾讯新闻",
        "com.UCMobile" to "UC浏览器", "com.android.chrome" to "Chrome",
        "com.microsoft.emmx" to "Edge", "org.mozilla.firefox" to "Firefox",
        "com.tencent.tmgp.sgame" to "王者荣耀", "com.tencent.tmgp.pubgmhd" to "和平精英",
        "com.miHoYo.Yuanshen" to "原神", "com.mihoyo.hkrpg" to "崩坏：星穹铁道",
        "com.xiaomi.market" to "应用商店", "com.huawei.appmarket" to "应用市场",
        "com.oppo.market" to "软件商店", "com.bbk.appstore" to "应用商店",
        "com.android.settings" to "设置", "com.miui.securitycenter" to "手机管家",
        "com.huawei.systemmanager" to "手机管家", "com.coloros.safecenter" to "手机管家",
        "com.android.systemui" to "系统界面", "com.miui.home" to "系统桌面",
        "com.huawei.android.launcher" to "系统桌面", "com.oppo.launcher" to "系统桌面",
        "com.bbk.launcher2" to "系统桌面", "com.android.launcher3" to "系统桌面",
        "com.xiaofangkuai.couple_space" to "Aimely",
        "com.dragon.read" to "番茄免费小说", "com.android.incallui" to "电话",
        "com.miui.packageinstaller" to "应用包管理组件",
        "com.android.packageinstaller" to "应用包管理组件",
        "com.google.android.packageinstaller" to "应用包管理组件"
    )

    private fun appLabel(ctx: Context, pkg: String, cache: MutableMap<String, String>): String {
        cache[pkg]?.let { return it }
        knownAppLabels[pkg]?.let { cache[pkg] = it; return it }
        val label = try {
            val pm = ctx.packageManager
            @Suppress("DEPRECATION")
            val info = pm.getApplicationInfo(pkg, 0)
            pm.getApplicationLabel(info).toString()
        } catch (_: Exception) {
            pkg
        }
        // 系统只回包名时再查对照表兜底, 实在认不出才显示包名
        val fixed = if (label == pkg) knownAppLabels[pkg] ?: pkg else label
        cache[pkg] = fixed
        return fixed
    }

    private fun minutesOf(ms: Long): Double = round(ms / 6000.0) / 10.0

    private fun usageStats(ctx: Context, dayOffset: Int): Map<String, Any?> {
        val empty = linkedMapOf<String, Any?>(
            "apps" to emptyList<Map<String, Any?>>(),
            "timeline" to emptyList<Map<String, Any?>>()
        )
        val usm = ctx.getSystemService(Context.USAGE_STATS_SERVICE) as? UsageStatsManager
            ?: return empty
        val cal = Calendar.getInstance()
        cal.add(Calendar.DAY_OF_YEAR, -max(0, dayOffset))
        cal.set(Calendar.HOUR_OF_DAY, 0)
        cal.set(Calendar.MINUTE, 0)
        cal.set(Calendar.SECOND, 0)
        cal.set(Calendar.MILLISECOND, 0)
        val dayStart = cal.timeInMillis
        cal.add(Calendar.DAY_OF_YEAR, 1)
        val dayEnd = min(cal.timeInMillis, System.currentTimeMillis())
        if (dayEnd <= dayStart) return empty

        // 往前多查 12 小时, 才能接住零点前就已在前台、跨零点的会话
        val queryStart = dayStart - 12L * 60 * 60 * 1000
        val events = usm.queryEvents(queryStart, dayEnd)
            ?: return empty
        val event = UsageEvents.Event()
        // pkg -> 当前前台 Activity 层数 (同应用多 Activity 切换不重复计启动)
        val openDepth = HashMap<String, Int>()
        val openSince = HashMap<String, Long>()
        val totalMs = HashMap<String, Long>()
        val counts = HashMap<String, Int>()
        // hour -> pkg -> ms
        val hourly = Array(24) { HashMap<String, Long>() }
        // 真实会话: (pkg, 开始, 结束), 活动记录按时间线展示, 不再拼一段文字
        val sessions = mutableListOf<Triple<String, Long, Long>>()

        fun closeSession(pkg: String, since: Long, until: Long) {
            val s = max(since, dayStart)
            val e = min(until, dayEnd)
            if (e <= s) return
            totalMs[pkg] = (totalMs[pkg] ?: 0L) + (e - s)
            if (e - s >= 5000) sessions.add(Triple(pkg, s, e))
            var cursor = s
            while (cursor < e) {
                val hour = ((cursor - dayStart) / 3600000L).toInt().coerceIn(0, 23)
                val boundary = dayStart + (hour + 1) * 3600000L
                val segEnd = min(e, boundary)
                hourly[hour][pkg] = (hourly[hour][pkg] ?: 0L) + (segEnd - cursor)
                cursor = segEnd
            }
        }

        while (events.hasNextEvent()) {
            events.getNextEvent(event)
            val pkg = event.packageName ?: continue
            val ts = event.timeStamp
            when (event.eventType) {
                // 1 = MOVE_TO_FOREGROUND / ACTIVITY_RESUMED, 2 = MOVE_TO_BACKGROUND / ACTIVITY_PAUSED
                UsageEvents.Event.ACTIVITY_RESUMED -> {
                    val depth = (openDepth[pkg] ?: 0) + 1
                    openDepth[pkg] = depth
                    if (depth == 1) {
                        openSince[pkg] = ts
                        if (ts in dayStart until dayEnd) {
                            counts[pkg] = (counts[pkg] ?: 0) + 1
                        }
                    }
                }
                // 熄屏/锁屏: 关闭所有未结束会话。以前只等 ACTIVITY_PAUSED,
                // 进程被杀/熄屏漏事件时会话被截到当天结束, 出现微信0次
                // 却8小时、Aimely1次7小时这种假时长(2026-12-21视频)。
                UsageEvents.Event.SCREEN_NON_INTERACTIVE,
                UsageEvents.Event.KEYGUARD_SHOWN -> {
                    for ((p, since) in openSince.toList()) closeSession(p, since, ts)
                    openSince.clear(); openDepth.clear()
                }
                UsageEvents.Event.ACTIVITY_PAUSED -> {
                    val depth = (openDepth[pkg] ?: 0) - 1
                    if (depth <= 0) {
                        openDepth.remove(pkg)
                        val since = openSince.remove(pkg)
                        if (since != null) closeSession(pkg, since, ts)
                    } else {
                        openDepth[pkg] = depth
                    }
                }
            }
        }
        // 还没退出的会话截到现在/当天结束
        for ((pkg, since) in openSince) closeSession(pkg, since, dayEnd)

        val labelCache = HashMap<String, String>()
        val pkgs = (totalMs.keys + counts.keys).toSet()
        val apps = pkgs
            .sortedByDescending { totalMs[it] ?: 0L }
            .take(50)
            .map { pkg ->
                linkedMapOf<String, Any?>(
                    "name" to appLabel(ctx, pkg, labelCache),
                    "pkg" to pkg,
                    "count" to (counts[pkg] ?: 0),
                    "minutes" to minutesOf(totalMs[pkg] ?: 0L)
                )
            }
        // 活动时间线: 最近的在前, 同应用间隔 2 分钟内的会话合并, 最多 60 条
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
                "pkg" to pkg,
                "start" to st, "end" to en,
                "minutes" to minutesOf(en - st)
            )
        }
        return linkedMapOf<String, Any?>(
            "apps" to apps, "timeline" to timeline,
            "totalMinutes" to minutesOf(totalMs.values.sum()))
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
