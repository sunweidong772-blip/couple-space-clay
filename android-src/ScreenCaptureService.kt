package com.xiaofangkuai.couple_space

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

// MediaProjection 专用前台服务 (类型 mediaProjection):
// Android 10+ 建 VirtualDisplay 前必须有此类前台服务在跑, 截一帧即停
class ScreenCaptureService : Service() {
    companion object {
        private const val CH_CAPTURE = "aimely_capture"
        private const val NOTIF_CAPTURE = 1003
        @Volatile var running = false
        @Volatile private var readyLatch: CountDownLatch? = null

        // 启动服务并等 startForeground 真正完成, 避免与 createVirtualDisplay 抢跑
        fun startAndAwait(ctx: Context): Boolean {
            val latch = CountDownLatch(1)
            readyLatch = latch
            return try {
                val i = Intent(ctx, ScreenCaptureService::class.java)
                if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i)
                else ctx.startService(i)
                latch.await(3, TimeUnit.SECONDS) && running
            } catch (_: Exception) {
                false
            }
        }

        fun stop(ctx: Context) {
            try {
                ctx.stopService(Intent(ctx, ScreenCaptureService::class.java))
            } catch (_: Exception) {
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            val nm = getSystemService(NotificationManager::class.java)
            nm?.createNotificationChannel(
                NotificationChannel(CH_CAPTURE, "屏幕共享", NotificationManager.IMPORTANCE_LOW)
                    .apply { description = "Ta 查看屏幕时短暂显示" }
            )
            val n = Notification.Builder(this, CH_CAPTURE)
                .setSmallIcon(android.R.drawable.ic_dialog_email)
                .setContentTitle("Aimely 正在共享屏幕")
                .setContentText("Ta 正在看你的屏幕 · 截完自动停止")
                .setOngoing(true)
                .build()
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(
                    NOTIF_CAPTURE, n,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
                )
            } else {
                startForeground(NOTIF_CAPTURE, n)
            }
            running = true
        } catch (_: Exception) {
            running = false
            stopSelf() // 同 KeepAlive: 进不了前台立刻停, 防系统延迟杀进程
        } finally {
            readyLatch?.countDown()
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        running = false
        super.onDestroy()
    }
}
