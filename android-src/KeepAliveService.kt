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
                .build()
            nm.notify((System.currentTimeMillis() % 100000).toInt() + 2000, n)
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
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(1001, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(1001, n)
        }
        running = true
        return START_STICKY
    }

    override fun onDestroy() {
        running = false
        super.onDestroy()
    }
}
