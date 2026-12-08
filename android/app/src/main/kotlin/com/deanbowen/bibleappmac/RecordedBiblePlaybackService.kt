package com.deanbowen.bibleappmac

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

internal class AndroidBibleBackgroundPlayback(private val context: Context) : BibleBackgroundPlayback {
    private var started = false

    override fun start() {
        if (started) return
        BiblePlaybackKeepAlive.hold(context, "recorded")
        started = true
    }

    override fun stop() {
        if (!started) return
        BiblePlaybackKeepAlive.release(context, "recorded")
        started = false
    }
}

class RecordedBiblePlaybackService : Service() {
    private var playbackWakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    @SuppressLint("WakelockTimeout") // The bridge stops the service when Bible playback ends.
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // Prefer the media notification, so the lock screen shows controls.
        val media = NarrationMediaBridge.current?.takeIf { NarrationMediaBridge.keepsNotification }
        val notification = media?.notification() ?: playbackNotification()
        try {
            startForeground(NOTIFICATION_ID, notification)
        } catch (error: IllegalStateException) {
            // Android 12+ can refuse from the background; play unprotected.
            stopSelf()
            return START_NOT_STICKY
        }
        if (playbackWakeLock == null) {
            val power = getSystemService(PowerManager::class.java)
            playbackWakeLock = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "$packageName:bible-playback")
                .apply { acquire() }
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        playbackWakeLock?.release()
        playbackWakeLock = null
        // A paused narration session keeps its notification as lock screen
        // controls; otherwise the notification goes with the service.
        stopForeground(
            if (NarrationMediaBridge.keepsNotification) STOP_FOREGROUND_DETACH else STOP_FOREGROUND_REMOVE,
        )
        super.onDestroy()
    }

    @Suppress("DEPRECATION") // API 24 and 25 do not support notification channels.
    private fun playbackNotification(): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Bible audio", NotificationManager.IMPORTANCE_LOW),
            )
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this)
        }
        packageManager.getLaunchIntentForPackage(packageName)?.let { openApp ->
            builder.setContentIntent(
                PendingIntent.getActivity(this, 0, openApp, PendingIntent.FLAG_IMMUTABLE),
            )
        }
        return builder.setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle("Bible audio")
            .setContentText("Tap to return to Biblical Heritage")
            .setCategory(Notification.CATEGORY_SERVICE)
            .setOnlyAlertOnce(true)
            .setOngoing(true)
            .build()
    }

    internal companion object {
        const val CHANNEL_ID = "bible_audio_playback"
        const val NOTIFICATION_ID = 190
    }
}
