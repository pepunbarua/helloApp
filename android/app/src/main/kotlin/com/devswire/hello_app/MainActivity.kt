package com.devswire.hello_app

import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.media.ToneGenerator
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.media.AudioAttributes
import android.os.Handler
import android.os.Looper
import android.provider.ContactsContract.CommonDataKinds.Phone
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    // The SIP socket belongs to the main Dart isolate. Keep that isolate with
    // the foreground service when Android removes the activity from Recents.
    companion object {
        private var retained: FlutterEngine? = null
        private var tones: ToneGenerator? = null
        private val main = Handler(Looper.getMainLooper())
        private val release = Runnable { tones?.release(); tones = null }

        @Suppress("DEPRECATION")
        private fun vibrateKey(context: Context): Boolean {
            val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                context.getSystemService(VibratorManager::class.java).defaultVibrator
            } else {
                context.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
            }
            if (!vibrator.hasVibrator()) return false
            val attributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vibrator.vibrate(VibrationEffect.createOneShot(32, 210), attributes)
            } else {
                vibrator.vibrate(32L, attributes)
            }
            return true
        }

        private fun readPhones(context: Context, result: MethodChannel.Result) {
            thread(name = "phone-directory") {
                try {
                    val rows = mutableListOf<List<String>>()
                    val columns = arrayOf(Phone.CONTACT_ID, Phone.DISPLAY_NAME, Phone.NUMBER, Phone.TYPE, Phone.LABEL)
                    context.contentResolver.query(Phone.CONTENT_URI, columns, null, null,
                        Phone.DISPLAY_NAME + " COLLATE LOCALIZED ASC")?.use { cursor ->
                        while (cursor.moveToNext()) {
                            val number = cursor.getString(2) ?: continue
                            val label = Phone.getTypeLabel(context.resources, cursor.getInt(3), cursor.getString(4))
                            rows.add(listOf(cursor.getString(0), cursor.getString(1) ?: number, number, label.toString()))
                        }
                    }
                    result.success(rows)
                } catch (e: Exception) {
                    result.error("contacts", "Unable to read phone numbers", null)
                }
            }
        }
    }

    private var dialChannel: MethodChannel? = null
    private var dialReady = false
    private var initialLink: String? = null

    private fun dialLink(source: Intent?): String? {
        if (source?.action != Intent.ACTION_VIEW && source?.action != Intent.ACTION_DIAL) return null
        return source?.dataString?.takeIf { it.length <= 512 && it.startsWith("tel:", true) }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val link = dialLink(intent) ?: return
        if (!dialReady) initialLink = link else dialChannel?.invokeMethod("dial", link)
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine? = retained
    override fun shouldDestroyEngineWithHost(): Boolean = retained == null

    @Deprecated("Required by FlutterActivity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == IncomingAlerts.PICK_RINGTONE) {
            if (resultCode == RESULT_OK) IncomingAlerts.saveChoice(applicationContext, data)
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        IncomingAlerts.attach(this)
        val links = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hello/dial")
        dialChannel = links
        initialLink = dialLink(intent)
        links.setMethodCallHandler { call, result ->
            if (call.method == "ready") {
                dialReady = true
                result.success(initialLink)
                initialLink = null
            } else result.notImplemented()
        }
        if (flutterEngine === retained) {
            dialReady = true
            initialLink?.let { links.invokeMethod("dial", it) }
            initialLink = null
        }
        if (dialLink(intent) != null) intent.data = null
        val app = applicationContext
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hello/phone")
        channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "watchNetwork" -> {
                        NetworkWatch.watch(app, channel, call.arguments == true)
                        result.success(null)
                    }
                    "retain" -> {
                        retained = if (call.arguments == true) flutterEngine else null
                        result.success(null)
                    }
                    "contacts" -> readPhones(app, result)
                    "haptic" -> result.success(runCatching { vibrateKey(app) }.getOrDefault(false))
                    "tone" -> {
                        val key = "0123456789*#".indexOf(call.arguments as String)
                        if (key >= 0) {
                            try {
                                if (tones == null) tones = ToneGenerator(AudioManager.STREAM_DTMF, 55)
                                tones?.startTone(ToneGenerator.TONE_DTMF_0 + key, 85)
                                main.removeCallbacks(release)
                                main.postDelayed(release, 2500)
                            } catch (_: RuntimeException) { release.run() }
                        }
                        result.success(null)
                    }
                    else -> IncomingAlerts.handle(app, call.method, result)
                }
            }
    }
}
