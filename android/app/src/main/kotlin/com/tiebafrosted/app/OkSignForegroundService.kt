package com.tiebafrosted.app

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat

/// 手动一键签到（单账号 / 全部账号）的 Android 前台保活服务。
///
/// 与 Dart 侧 [OkSignNotifier] 共用同一个渠道（`tieba_frosted_oksign`）与通知 ID
/// （`1089`），避免系统通知栏同时出现两条重复进度通知。签到结束后调用 [stop]
/// 移除前台状态，再由 Dart 侧发一条可滑走的「签到完成」普通通知。
class OkSignForegroundService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action
        if (action == ACTION_STOP) {
            stopForegroundSafely()
            stopSelf()
            return START_NOT_STICKY
        }

        val title = intent?.getStringExtra(EXTRA_TITLE)?.takeIf { it.isNotBlank() } ?: "一键签到"
        val body = intent?.getStringExtra(EXTRA_BODY)?.takeIf { it.isNotBlank() } ?: "正在签到…"
        val current = intent?.getIntExtra(EXTRA_CURRENT, 0) ?: 0
        val total = intent?.getIntExtra(EXTRA_TOTAL, 0) ?: 0
        val indeterminate = intent?.getBooleanExtra(EXTRA_INDETERMINATE, total <= 0) ?: (total <= 0)
        val accent = if (intent?.hasExtra(EXTRA_ACCENT) == true) {
            intent.getIntExtra(EXTRA_ACCENT, 0)
        } else {
            null
        }

        ensureChannel()
        val notification = buildNotification(title, body, current, total, indeterminate, accent)

        if (action == ACTION_START) {
            val started = try {
                val serviceType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
                } else {
                    0
                }
                ServiceCompat.startForeground(this, NOTIFICATION_ID, notification, serviceType)
                true
            } catch (_: Throwable) {
                false
            }
            if (!started) {
                stopSelf()
                return START_NOT_STICKY
            }
            isRunning = true
        } else if (action == ACTION_UPDATE) {
            notifySafely(notification)
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        isRunning = false
        super.onDestroy()
    }

    private fun stopForegroundSafely() {
        isRunning = false
        try {
            ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        } catch (_: Throwable) {
        }
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            CHANNEL_NAME,
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = CHANNEL_DESCRIPTION
            setShowBadge(false)
            enableLights(false)
            enableVibration(false)
            setSound(null, null)
        }
        manager.createNotificationChannel(channel)
    }

    private fun buildNotification(
        title: String,
        body: String,
        current: Int,
        total: Int,
        indeterminate: Boolean,
        accent: Int?,
    ): Notification {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentIntent = PendingIntent.getActivity(
            this,
            NOTIFICATION_ID,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val safeTotal = total.coerceAtLeast(0)
        val safeCurrent = if (safeTotal > 0) current.coerceIn(0, safeTotal) else 0
        val useIndeterminate = indeterminate || safeTotal <= 0

        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_oksign)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().setBigContentTitle(title).bigText(body))
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setAutoCancel(false)
            .setShowWhen(false)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setContentIntent(contentIntent)
            .setProgress(
                if (useIndeterminate) 0 else safeTotal,
                if (useIndeterminate) 0 else safeCurrent,
                useIndeterminate,
            )
        if (accent != null && accent != 0) {
            builder.setColor(accent)
        }
        return builder.build()
    }

    private fun notifySafely(notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        try {
            manager.notify(NOTIFICATION_ID, notification)
        } catch (_: Throwable) {
        }
    }

    companion object {
        const val CHANNEL_ID = "tieba_frosted_oksign"
        private const val CHANNEL_NAME = "一键签到"
        private const val CHANNEL_DESCRIPTION = "一键全签与定时签到的进度与结果"
        const val NOTIFICATION_ID = 1089

        const val ACTION_START = "com.tiebafrosted.app.action.OKSIGN_START"
        const val ACTION_UPDATE = "com.tiebafrosted.app.action.OKSIGN_UPDATE"
        const val ACTION_STOP = "com.tiebafrosted.app.action.OKSIGN_STOP"

        const val EXTRA_TITLE = "title"
        const val EXTRA_BODY = "body"
        const val EXTRA_CURRENT = "current"
        const val EXTRA_TOTAL = "total"
        const val EXTRA_INDETERMINATE = "indeterminate"
        const val EXTRA_ACCENT = "accent"

        @Volatile
        var isRunning: Boolean = false
            private set

        fun start(
            context: Context,
            title: String,
            body: String,
            current: Int,
            total: Int,
            indeterminate: Boolean,
            accent: Int?,
        ): Boolean {
            val intent = Intent(context, OkSignForegroundService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_BODY, body)
                putExtra(EXTRA_CURRENT, current)
                putExtra(EXTRA_TOTAL, total)
                putExtra(EXTRA_INDETERMINATE, indeterminate)
                if (accent != null && accent != 0) putExtra(EXTRA_ACCENT, accent)
            }
            return try {
                ContextCompat.startForegroundService(context, intent)
                true
            } catch (_: Throwable) {
                false
            }
        }

        fun update(
            context: Context,
            title: String,
            body: String,
            current: Int,
            total: Int,
            indeterminate: Boolean,
            accent: Int?,
        ): Boolean {
            if (!isRunning) return false
            val intent = Intent(context, OkSignForegroundService::class.java).apply {
                action = ACTION_UPDATE
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_BODY, body)
                putExtra(EXTRA_CURRENT, current)
                putExtra(EXTRA_TOTAL, total)
                putExtra(EXTRA_INDETERMINATE, indeterminate)
                if (accent != null && accent != 0) putExtra(EXTRA_ACCENT, accent)
            }
            return try {
                context.startService(intent)
                true
            } catch (_: Throwable) {
                false
            }
        }

        fun stop(context: Context): Boolean {
            if (!isRunning) return false
            val intent = Intent(context, OkSignForegroundService::class.java).apply {
                action = ACTION_STOP
            }
            return try {
                context.startService(intent)
                true
            } catch (_: Throwable) {
                try {
                    context.stopService(Intent(context, OkSignForegroundService::class.java))
                    isRunning = false
                    true
                } catch (_: Throwable) {
                    false
                }
            }
        }
    }
}
