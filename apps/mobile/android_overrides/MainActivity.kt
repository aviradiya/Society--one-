package com.societyone.society_one

import android.app.NotificationChannel
import android.app.NotificationManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Copied over the generated MainActivity by the build (the android/ folder is generated, not stored).
 * - Creates the "Visitor at the gate" notification channel: high importance, the phone's notification
 *   sound and vibration, so the flat owner hears it even when the app is closed.
 * - "society_one/alert" → "ring": plays that sound while the app is open (Android shows no
 *   notification for an app in front, so it would otherwise be silent).
 */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        createVisitorChannel()
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "society_one/alert").setMethodCallHandler { call, result ->
            if (call.method == "ring") {
                try {
                    val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                    RingtoneManager.getRingtone(applicationContext, uri)?.play()
                    result.success(true)
                } catch (e: Exception) {
                    result.success(false)
                }
            } else {
                result.notImplemented()
            }
        }
    }

    private fun createVisitorChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        val channel = NotificationChannel("visitor_alerts", "Visitor at the gate", NotificationManager.IMPORTANCE_HIGH)
        channel.description = "Someone is waiting at the gate for your OK"
        channel.enableVibration(true)
        channel.setSound(
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION),
            AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION).build(),
        )
        manager.createNotificationChannel(channel)
    }
}
