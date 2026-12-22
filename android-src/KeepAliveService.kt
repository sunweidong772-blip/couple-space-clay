package com.xiaofangkuai.couple_space

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.content.BroadcastReceiver
import android.content.IntentFilter

// 前台服务保活: 常驻低调通知, 让系统别杀 Aimely, 双人消息/报备后台也能实时收
class KeepAliveService : Service() {
    companion object {
        @Volatile var running = false
        const val CH_KEEP = "aimely_keepalive"
        const val CH_MSG = "aimely_messages"

        fun ensureChannels(ctx: Context) {
            val nm = ctx.getSystemService(NotificationManager::class.java) ?: return
            nm.createNotificationChannel(
                NotificationChannel(CH_KEEP, "后台守护", NotificationManager.IMPORTANCE_LOW)
                    .apply { description = "Aimely 后台保活常驻通知，可在授权中心关闭" })
            nm.createNotificationChannel(
                NotificationChannel(CH_MSG, "对方消息", NotificationManager.IMPORTANCE_HIGH)
                    .apply { description = "Ta 的消息和报备提醒" })
        }

        private fun launchIntent(ctx: Context): PendingIntent {
            val i = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)
                ?: Intent(ctx, MainActivity::class.java)
            i.flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            return PendingIntent.getActivity(ctx, 0, i,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }

        fun showMessage(ctx: Context, title: String, body: String) {
            ensureChannels(ctx)
            val nm = ctx.getSystemService(NotificationManager::class.java) ?: return
            val n = Notification.Builder(ctx, CH_MSG)
                .setSmallIcon(android.R.drawable.ic_dialog_email)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(Notification.BigTextStyle().bigText(body))
                .setContentIntent(launchIntent(ctx))
                .setAutoCancel(true)
                .setCategory(Notification.CATEGORY_MESSAGE)
                .setVisibility(Notification.VISIBILITY_PUBLIC)
                .setDefaults(Notification.DEFAULT_SOUND or Notification.DEFAULT_VIBRATE)
                .setPriority(Notification.PRIORITY_HIGH)
                .build()
            nm.notify((System.currentTimeMillis() % 100000).toInt() + 2000, n)
        }
    }

    // 亮屏/熄屏/解锁事件入队 (SharedPreferences 持久化, 服务重启后时长可续算),
    // Dart 侧用 device 通道 drainEvents 取走并清空
    private val screenReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context, intent: Intent?) {
            val type = when (intent?.action) {
                Intent.ACTION_SCREEN_ON -> "screen_on"
                Intent.ACTION_SCREEN_OFF -> "screen_off"
                Intent.ACTION_USER_PRESENT -> "user_present"
                else -> return
            }
            DeviceEvents.enqueue(ctx, type)
        }
    }
    private var screenReceiverRegistered = false

    override fun onCreate() {
        super.onCreate()
        try {
            val filter = IntentFilter().apply {
                addAction(Intent.ACTION_SCREEN_ON)
                addAction(Intent.ACTION_SCREEN_OFF)
                addAction(Intent.ACTION_USER_PRESENT)
            }
            // 系统广播不受 NOT_EXPORTED 影响; Android 13+ 动态注册必须声明导出标志
            if (Build.VERSION.SDK_INT >= 33) {
                registerReceiver(screenReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                registerReceiver(screenReceiver, filter)
            }
            screenReceiverRegistered = true
        } catch (_: Exception) {
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        ensureChannels(this)
        val n = Notification.Builder(this, CH_KEEP)
            .setSmallIcon(android.R.drawable.ic_dialog_email)
            .setContentTitle("Aimely 正在守护你们的空间")
            .setContentText("消息、报备和定位实时送达中 · 在授权中心可关闭")
            .setContentIntent(launchIntent(this))
            .setOngoing(true)
            .build()
        try {
            if (Build.VERSION.SDK_INT >= 34) {
                // location 类型: 后台定位围栏判定不被系统拦;
                // 没授始终允许时系统会拒 location 类型, 回退 specialUse 保活
                try {
                    startForeground(1001, n,
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION or
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
                } catch (_: Exception) {
                    startForeground(1001, n,
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
                }
            } else if (Build.VERSION.SDK_INT >= 29) {
                try {
                    startForeground(1001, n,
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
                } catch (_: Exception) {
                    startForeground(1001, n)
                }
            } else {
                startForeground(1001, n)
            }
        } catch (_: Exception) {
            // 进不了前台就立刻停自己: 干等会被系统延迟杀进程连 App 一起退
            running = false
            stopSelf()
            return START_NOT_STICKY
        }
        running = true
        return START_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // 从最近任务划掉也自恢复守护 (用户在授权中心关掉才停)
        try {
            val i = Intent(this, KeepAliveService::class.java)
            if (Build.VERSION.SDK_INT >= 26) startForegroundService(i) else startService(i)
        } catch (_: Exception) {}
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        running = false
        if (screenReceiverRegistered) {
            try { unregisterReceiver(screenReceiver) } catch (_: Exception) {}
            screenReceiverRegistered = false
        }
        super.onDestroy()
    }
}

// 开机自启后台守护: 重启手机后不用先打开 App 也能收消息推送
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent?) {
        if (intent?.action != Intent.ACTION_BOOT_COMPLETED) return
        try {
            val i = Intent(ctx, KeepAliveService::class.java)
            if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i)
            else ctx.startService(i)
        } catch (_: Exception) {}
    }
}
