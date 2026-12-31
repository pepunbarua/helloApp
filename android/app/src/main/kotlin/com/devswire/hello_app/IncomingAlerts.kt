package com.devswire.hello_app

import android.app.Activity
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.Ringtone
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

/** The application context keeps the ringer usable while the activity is detached. */
internal object IncomingAlerts {
    const val PICK_RINGTONE = 4921
    private const val SOUND = "sound"
    private const val TITLE = "title"
    private const val DEFAULT = "Phone default"
    private val handler = Handler(Looper.getMainLooper())
    private var player: Ringtone? = null
    private val timeout = Runnable { stop() }
    private var host = WeakReference<Activity>(null)

    fun attach(activity: Activity) { host = WeakReference(activity) }

    private fun preferences(context: Context) =
        context.getSharedPreferences("hello_call_alerts", Context.MODE_PRIVATE)

    private fun selected(context: Context): Uri? {
        val value = preferences(context).getString(SOUND, null)
        return when (value) {
            null -> Settings.System.DEFAULT_RINGTONE_URI
            "" -> null
            else -> Uri.parse(value)
        }
    }

    @Suppress("DEPRECATION")
    fun saveChoice(context: Context, data: Intent?) {
        if (data == null || !data.hasExtra(RingtoneManager.EXTRA_RINGTONE_PICKED_URI)) return
        val uri = data.getParcelableExtra<Uri>(RingtoneManager.EXTRA_RINGTONE_PICKED_URI)
        val prefs = preferences(context).edit()
        when {
            uri == null -> prefs.putString(SOUND, "").putString(TITLE, "Silent")
            RingtoneManager.isDefault(uri) -> prefs.remove(SOUND).remove(TITLE)
            uri.scheme == "content" -> {
                val title = runCatching {
                    RingtoneManager.getRingtone(context, uri)?.getTitle(context)
                }.getOrNull()
                prefs.putString(SOUND, uri.toString()).putString(TITLE, title ?: "Custom ringtone")
            }
        }
        prefs.apply()
    }

    private var pendingWake: Runnable? = null
    private var screenLock: PowerManager.WakeLock? = null

    // Give the full-screen notification first chance to wake the display.
    // Some devices leave it asleep when the activity is already in the task.
    @Suppress("DEPRECATION")
    private fun wakeIfStillAsleep(context: Context) {
        val power = context.getSystemService(PowerManager::class.java)
        if (power.isInteractive) return
        val wake = Runnable {
            if (!power.isInteractive) {
                runCatching {
                    val lock = power.newWakeLock(
                        PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP,
                        "HelloDevswire:IncomingCall"
                    )
                    lock.setReferenceCounted(false)
                    lock.acquire(30_000L)
                    screenLock = lock
                }.onFailure { android.util.Log.w("IncomingAlerts", "Display wake unavailable", it) }
            }
        }
        pendingWake = wake
        handler.postDelayed(wake, 900L)
    }

    private fun stop() {
        pendingWake?.let { handler.removeCallbacks(it) }
        pendingWake = null
        screenLock?.let { if (it.isHeld) it.release() }
        screenLock = null
        handler.removeCallbacks(timeout)
        handler.removeCallbacks(repeat)
        runCatching { player?.stop() }
        player = null
    }

    private val repeat = object : Runnable {
        override fun run() {
            val tone = player ?: return
            runCatching { if (!tone.isPlaying) tone.play() }
            handler.postDelayed(this, 500)
        }
    }

    private fun start(context: Context) {
        stop()
        wakeIfStillAsleep(context)
        val uri = selected(context) ?: return
        val audio = context.getSystemService(AudioManager::class.java)
        if (audio.ringerMode != AudioManager.RINGER_MODE_NORMAL ||
            audio.getStreamVolume(AudioManager.STREAM_RING) == 0) return
        val tone = runCatching { RingtoneManager.getRingtone(context, uri) }.getOrNull()
            ?: RingtoneManager.getRingtone(context, Settings.System.DEFAULT_RINGTONE_URI)
            ?: return
        player = tone
        tone.audioAttributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        if (Build.VERSION.SDK_INT >= 28) tone.isLooping = true
        tone.play()
        if (Build.VERSION.SDK_INT < 28) handler.postDelayed(repeat, 500)
        handler.postDelayed(timeout, 120000)
    }

    @Suppress("DEPRECATION")
    fun handle(context: Context, method: String, result: MethodChannel.Result) {
        try {
            when (method) {
                "ringStart" -> start(context)
                "ringStop" -> stop()
                "ringSettings" -> {
                    val allowed = Build.VERSION.SDK_INT < 34 ||
                        context.getSystemService(NotificationManager::class.java).canUseFullScreenIntent()
                    result.success(mapOf("title" to preferences(context).getString(TITLE, DEFAULT),
                        "allowed" to allowed, "configurable" to (Build.VERSION.SDK_INT >= 34)))
                    return
                }
                "ringDefault" -> preferences(context).edit().clear().apply()
                "ringPick" -> {
                    val activity = checkNotNull(host.get())
                    val intent = Intent(RingtoneManager.ACTION_RINGTONE_PICKER).apply {
                        putExtra(RingtoneManager.EXTRA_RINGTONE_TYPE, RingtoneManager.TYPE_RINGTONE)
                        putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_DEFAULT, true)
                        putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_SILENT, true)
                        putExtra(RingtoneManager.EXTRA_RINGTONE_DEFAULT_URI, Settings.System.DEFAULT_RINGTONE_URI)
                        putExtra(RingtoneManager.EXTRA_RINGTONE_EXISTING_URI, selected(context))
                        putExtra(RingtoneManager.EXTRA_RINGTONE_TITLE, "Hello Devswire ringtone")
                    }
                    activity.startActivityForResult(intent, PICK_RINGTONE)
                }
                "ringFullScreen" -> if (Build.VERSION.SDK_INT >= 34) {
                    checkNotNull(host.get()).startActivity(Intent(
                        Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT,
                        Uri.parse("package:" + context.packageName)))
                }
                else -> { result.notImplemented(); return }
            }
            result.success(null)
        } catch (error: Exception) {
            if (method == "ringStart") stop()
            result.error("incoming_alert", error.javaClass.simpleName, null)
        }
    }
}
