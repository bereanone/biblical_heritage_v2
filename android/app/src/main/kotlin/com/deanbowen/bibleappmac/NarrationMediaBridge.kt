package com.deanbowen.bibleappmac

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Android half of `studybible/narration_media` (iOS: NarrationMediaBridge.swift).
 *
 * Dart owns the playlist. This bridge mirrors what Dart reports (now playing,
 * play state) into a MediaSession and a media notification, which is what the
 * lock screen, notification shade and headset buttons drive. It reports back
 * what the system did: `command`, `interruptionBegan`, `interruptionEnded`
 * and `routeLost`. While narration plays it keeps [BiblePlaybackKeepAlive]
 * held, so the foreground service stops Android from suspending speech when
 * the screen turns off.
 */
internal class NarrationMediaBridge(
    engine: FlutterEngine,
    private val context: Context,
) {
    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "studybible/narration_media")
    private val audio = context.getSystemService(AudioManager::class.java)
    private val notifications = context.getSystemService(NotificationManager::class.java)
    private val session = MediaSession(context, "StudyBibleNarration")
    private var active = false
    private var playing = false
    private var title = "Bible audio"
    private var subtitle: String? = null
    private var focusRequest: AudioFocusRequest? = null
    private var receiversRegistered = false

    private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
        when (change) {
            AudioManager.AUDIOFOCUS_LOSS -> send("command", "pause")
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT,
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> send("interruptionBegan", null)
            AudioManager.AUDIOFOCUS_GAIN -> send("interruptionEnded", mapOf("shouldResume" to true))
        }
    }

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.action) {
                AudioManager.ACTION_AUDIO_BECOMING_NOISY -> send("routeLost", null)
                ACTION_COMMAND -> intent.getStringExtra(EXTRA_COMMAND)?.let { send("command", it) }
            }
        }
    }

    init {
        @Suppress("DEPRECATION") // Required before API 26; ignored after.
        session.setFlags(
            MediaSession.FLAG_HANDLES_MEDIA_BUTTONS or MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS,
        )
        session.setCallback(object : MediaSession.Callback() {
            override fun onPlay() = send("command", "play")
            override fun onPause() = send("command", "pause")
            override fun onStop() = send("command", "pause")
            override fun onSkipToNext() = send("command", "next")
            override fun onSkipToPrevious() = send("command", "previous")
        })
        openApp()?.let { session.setSessionActivity(it) }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "begin" -> { begin(); result.success(null) }
                "end" -> { end(); result.success(null) }
                "updateNowPlaying" -> {
                    (call.arguments as? Map<*, *>)?.let { update(it) }
                    result.success(null)
                }
                "setBuffering" -> result.success(null)
                "activate" -> result.success(requestFocus())
                else -> result.notImplemented()
            }
        }
        current = this
    }

    private fun send(event: String, argument: Any?) {
        if (!active) return
        if (event == "command") channel.invokeMethod("command", argument)
        else channel.invokeMethod(event, argument)
    }

    private fun begin() {
        if (active) return
        active = true
        session.isActive = true
        val filter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY).apply { addAction(ACTION_COMMAND) }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            context.registerReceiver(receiver, filter)
        }
        receiversRegistered = true
    }

    private fun end() {
        if (!active) return
        active = false
        playing = false
        session.isActive = false
        if (receiversRegistered) {
            context.unregisterReceiver(receiver)
            receiversRegistered = false
        }
        abandonFocus()
        BiblePlaybackKeepAlive.release(context, HOLDER)
        notifications.cancel(RecordedBiblePlaybackService.NOTIFICATION_ID)
    }

    private fun update(info: Map<*, *>) {
        if (!active) begin()
        title = info["title"] as? String ?: title
        subtitle = info["subtitle"] as? String
        playing = info["playing"] as? Boolean ?: false
        session.setMetadata(MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE, title)
            .putString(MediaMetadata.METADATA_KEY_ARTIST, subtitle ?: "Biblical Heritage")
            .putString(MediaMetadata.METADATA_KEY_ALBUM, info["album"] as? String)
            .build())
        session.setPlaybackState(PlaybackState.Builder()
            .setActions(PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or
                PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_SKIP_TO_NEXT or
                PlaybackState.ACTION_SKIP_TO_PREVIOUS or PlaybackState.ACTION_STOP)
            .setState(
                if (playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                PlaybackState.PLAYBACK_POSITION_UNKNOWN,
                if (playing) 1f else 0f,
            )
            .build())
        // Hold or release the foreground service, then post the notification
        // so a paused session keeps its (now dismissible) lock screen controls.
        if (playing) BiblePlaybackKeepAlive.hold(context, HOLDER)
        else BiblePlaybackKeepAlive.release(context, HOLDER)
        notifications.notify(RecordedBiblePlaybackService.NOTIFICATION_ID, notification())
    }

    /** The media notification; the foreground service shows it while playing. */
    fun notification(): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            notifications.createNotificationChannel(
                NotificationChannel(
                    RecordedBiblePlaybackService.CHANNEL_ID, "Bible audio", NotificationManager.IMPORTANCE_LOW,
                ),
            )
            Notification.Builder(context, RecordedBiblePlaybackService.CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION") Notification.Builder(context)
        }
        openApp()?.let { builder.setContentIntent(it) }
        val toggle = if (playing) {
            action(android.R.drawable.ic_media_pause, "Pause", "pause", 1)
        } else {
            action(android.R.drawable.ic_media_play, "Play", "play", 2)
        }
        return builder.setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(title)
            .setContentText(subtitle ?: "Biblical Heritage")
            .setCategory(Notification.CATEGORY_TRANSPORT)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOnlyAlertOnce(true)
            .setOngoing(playing)
            .setDeleteIntent(command("pause", 4))
            .addAction(action(android.R.drawable.ic_media_previous, "Previous", "previous", 3))
            .addAction(toggle)
            .addAction(action(android.R.drawable.ic_media_next, "Next", "next", 5))
            .setStyle(Notification.MediaStyle()
                .setMediaSession(session.sessionToken)
                .setShowActionsInCompactView(0, 1, 2))
            .build()
    }

    private fun action(icon: Int, label: String, command: String, code: Int): Notification.Action =
        Notification.Action.Builder(icon, label, command(command, code)).build()

    private fun command(command: String, code: Int): PendingIntent = PendingIntent.getBroadcast(
        context, code,
        Intent(ACTION_COMMAND).setPackage(context.packageName).putExtra(EXTRA_COMMAND, command),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    private fun openApp(): PendingIntent? =
        context.packageManager.getLaunchIntentForPackage(context.packageName)?.let {
            PendingIntent.getActivity(context, 0, it, PendingIntent.FLAG_IMMUTABLE)
        }

    private fun requestFocus(): Boolean {
        val granted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val request = focusRequest ?: AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build())
                .setWillPauseWhenDucked(true)
                .setOnAudioFocusChangeListener(focusListener)
                .build()
                .also { focusRequest = it }
            audio.requestAudioFocus(request)
        } else {
            @Suppress("DEPRECATION")
            audio.requestAudioFocus(focusListener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN)
        }
        // Playback is attempted either way; a refusal only means a call is live.
        return granted == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
    }

    private fun abandonFocus() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focusRequest?.let { audio.abandonAudioFocusRequest(it) }
        } else {
            @Suppress("DEPRECATION") audio.abandonAudioFocus(focusListener)
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        end()
        session.release()
        if (current === this) current = null
    }

    companion object {
        private const val HOLDER = "narration"
        private const val ACTION_COMMAND = "com.deanbowen.bibleappmac.NARRATION_COMMAND"
        private const val EXTRA_COMMAND = "command"

        /** Read by the foreground service for its notification. */
        @Volatile var current: NarrationMediaBridge? = null
            private set

        /** True when a paused session should keep its notification. */
        val keepsNotification: Boolean get() = current?.active == true
    }
}

/**
 * One foreground service shared by the native recorded Bible player and Dart
 * narration (Kokoro, tag and library playback). It runs while any holder is
 * playing and stops when the last one lets go.
 */
internal object BiblePlaybackKeepAlive {
    private val holders = mutableSetOf<String>()

    fun hold(context: Context, holder: String) {
        if (!holders.add(holder) || holders.size > 1) return
        val service = Intent(context, RecordedBiblePlaybackService::class.java)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(service)
            } else {
                context.startService(service)
            }
        } catch (error: IllegalStateException) {
            // Android 12+ refuses a start from the background outside its
            // exemptions. Speech still plays; it just is not protected.
            android.util.Log.w("BiblePlayback", "Foreground service refused: ${error.message}")
        }
    }

    fun release(context: Context, holder: String) {
        if (!holders.remove(holder) || holders.isNotEmpty()) return
        context.stopService(Intent(context, RecordedBiblePlaybackService::class.java))
    }
}
