package com.accentrix.accentrix_pms

import android.media.AudioAttributes
import android.media.Ringtone
import android.media.RingtoneManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    // Kept here, because a ringtone that is garbage collected stops playing.
    private var alert: Ringtone? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // The person's own notification sound. It follows silent mode.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pms/alert").setMethodCallHandler { call, result ->
            if (call.method != "play") return@setMethodCallHandler result.notImplemented()
            alert?.stop()
            alert = RingtoneManager.getRingtone(applicationContext, RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION))?.apply {
                audioAttributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION).build()
                play()
            }
            result.success(null)
        }
    }
}
