package com.arousx.gdbtu_kebiao

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.RingtoneManager
import android.os.Build
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import org.json.JSONArray
import org.json.JSONObject

/**
 * Native Kotlin AlarmManager & BroadcastReceiver engine for class reminders.
 *
 * Fixes two critical OEM issues observed with third-party Flutter plugins on
 * ColorOS / HyperOS / OriginOS:
 * 1. Passes a real Activity PendingIntent (MainActivity) as AlarmClockInfo.showIntent
 *    instead of a BroadcastReceiver PendingIntent.
 * 2. Holds a brief PARTIAL_WAKE_LOCK during notification delivery and provides a
 *    polite direct Vibrator fallback if the OEM ROM forcibly disabled channel vibration.
 * 3. Uses zero Gson reflection (R8/ProGuard-proof).
 */
object NativeAlarmHelper {
    const val CHANNEL_ID = "gclass_class_reminder_v3"
    private const val CHANNEL_NAME = "课前上课提醒"
    private const val CHANNEL_DESC = "开课前横幅弹窗、响铃并震动提醒教室与节次"
    private const val PREFS_NAME = "gclass_native_alarms"
    private const val KEY_ALARMS_JSON = "scheduled_alarms_json"

    private val VIBRATION_PATTERN = longArrayOf(0, 220, 120, 220)

    fun ensureChannel(context: Context): NotificationChannel? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return null
        val existing = nm.getNotificationChannel(CHANNEL_ID)
        if (existing != null) return existing

        val soundUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
        val audioAttrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION_EVENT)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()

        val channel = NotificationChannel(
            CHANNEL_ID,
            CHANNEL_NAME,
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = CHANNEL_DESC
            enableVibration(true)
            vibrationPattern = VIBRATION_PATTERN
            setSound(soundUri, audioAttrs)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            setShowBadge(true)
        }
        nm.createNotificationChannel(channel)
        return nm.getNotificationChannel(CHANNEL_ID)
    }

    fun canScheduleExactAlarms(context: Context): Boolean {
        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return false
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            am.canScheduleExactAlarms()
        } else {
            true
        }
    }

    fun scheduleAlarm(
        context: Context,
        id: Int,
        title: String,
        body: String,
        triggerAtMillis: Long,
        persist: Boolean = true
    ): String {
        ensureChannel(context)
        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            ?: return "FAILED"

        val broadcastPi = buildBroadcastPendingIntent(context, id, title, body)
        val showPi = buildShowActivityPendingIntent(context, id)
        val exactAllowed = canScheduleExactAlarms(context)

        val modeUsed = try {
            if (exactAllowed) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                    val info = AlarmManager.AlarmClockInfo(triggerAtMillis, showPi)
                    am.setAlarmClock(info, broadcastPi)
                    "ALARM_CLOCK"
                } else {
                    am.setExact(AlarmManager.RTC_WAKEUP, triggerAtMillis, broadcastPi)
                    "EXACT"
                }
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMillis, broadcastPi)
                "INEXACT"
            } else {
                am.set(AlarmManager.RTC_WAKEUP, triggerAtMillis, broadcastPi)
                "INEXACT"
            }
        } catch (_: SecurityException) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMillis, broadcastPi)
                } else {
                    am.set(AlarmManager.RTC_WAKEUP, triggerAtMillis, broadcastPi)
                }
                "INEXACT"
            } catch (_: Exception) {
                "FAILED"
            }
        } catch (_: Exception) {
            "FAILED"
        }

        if (persist && modeUsed != "FAILED") {
            saveAlarmToPrefs(context, id, title, body, triggerAtMillis)
        }
        return modeUsed
    }

    fun replaceAllAlarms(
        context: Context,
        alarms: List<Map<String, Any?>>
    ): Int {
        cancelAllAlarms(context)
        val now = System.currentTimeMillis()
        val arr = JSONArray()
        var count = 0

        for (item in alarms) {
            val id = (item["id"] as? Number)?.toInt() ?: continue
            val title = (item["title"] as? String) ?: continue
            val body = (item["body"] as? String) ?: ""
            val triggerAt = (item["triggerAtMillis"] as? Number)?.toLong() ?: continue
            if (triggerAt <= now) continue

            val mode = scheduleAlarm(context, id, title, body, triggerAt, persist = false)
            if (mode != "FAILED") {
                count++
                arr.put(
                    JSONObject().apply {
                        put("id", id)
                        put("title", title)
                        put("body", body)
                        put("triggerAtMillis", triggerAt)
                    }
                )
            }
        }

        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_ALARMS_JSON, arr.toString())
            .apply()
        return count
    }

    fun cancelAllAlarms(context: Context) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_ALARMS_JSON, null)
        if (!raw.isNullOrBlank() && am != null) {
            try {
                val arr = JSONArray(raw)
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    val id = obj.optInt("id", -1)
                    if (id >= 0) {
                        val pi = buildBroadcastPendingIntent(context, id, "", "")
                        am.cancel(pi)
                        pi.cancel()
                    }
                }
            } catch (_: Exception) {}
        }
        prefs.edit().remove(KEY_ALARMS_JSON).apply()
    }

    fun restorePersistedAlarms(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_ALARMS_JSON, null) ?: return
        val now = System.currentTimeMillis()
        val kept = JSONArray()
        try {
            val arr = JSONArray(raw)
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val id = obj.optInt("id", -1)
                val title = obj.optString("title", "")
                val body = obj.optString("body", "")
                val triggerAt = obj.optLong("triggerAtMillis", 0L)
                if (id >= 0 && title.isNotEmpty() && triggerAt > now) {
                    scheduleAlarm(context, id, title, body, triggerAt, persist = false)
                    kept.put(obj)
                }
            }
            prefs.edit().putString(KEY_ALARMS_JSON, kept.toString()).apply()
        } catch (_: Exception) {}
    }

    fun postNotificationNow(context: Context, id: Int, title: String, body: String) {
        val channel = ensureChannel(context)
        val openPi = buildShowActivityPendingIntent(context, id)

        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_notification)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setDefaults(NotificationCompat.DEFAULT_ALL)
            .setVibrate(VIBRATION_PATTERN)
            .setAutoCancel(true)
            .setContentIntent(openPi)
            .setTicker(title)

        try {
            NotificationManagerCompat.from(context).notify(id, builder.build())
        } catch (_: SecurityException) {
            // POST_NOTIFICATIONS not granted
        }

        // Polite vibration fallback if OEM ROM (e.g. ColorOS) forcibly disabled
        // vibration on the notification channel for sideloaded apps.
        try {
            val audioMgr = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            val ringerMode = audioMgr?.ringerMode ?: AudioManager.RINGER_MODE_NORMAL
            val channelAlreadyVibrates = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                channel?.shouldVibrate() == true
            } else {
                true
            }
            if (!channelAlreadyVibrates && ringerMode != AudioManager.RINGER_MODE_SILENT) {
                triggerGentleVibration(context)
            }
        } catch (_: Exception) {}
    }

    private fun triggerGentleVibration(context: Context) {
        try {
            val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val vm = context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                vm?.defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
            } ?: return

            if (!vibrator.hasVibrator()) return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vibrator.vibrate(
                    VibrationEffect.createWaveform(longArrayOf(0, 180, 100, 180), -1)
                )
            } else {
                @Suppress("DEPRECATION")
                vibrator.vibrate(longArrayOf(0, 180, 100, 180), -1)
            }
        } catch (_: Exception) {}
    }

    private fun buildBroadcastPendingIntent(
        context: Context,
        id: Int,
        title: String,
        body: String
    ): PendingIntent {
        val intent = Intent(context, ClassReminderReceiver::class.java).apply {
            action = "com.arousx.gdbtu_kebiao.ACTION_CLASS_REMINDER"
            putExtra("id", id)
            putExtra("title", title)
            putExtra("body", body)
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        return PendingIntent.getBroadcast(context, id, intent, flags)
    }

    private fun buildShowActivityPendingIntent(context: Context, id: Int): PendingIntent {
        val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?: Intent(context, MainActivity::class.java)
        launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        return PendingIntent.getActivity(context, id + 50000, launchIntent, flags)
    }

    private fun saveAlarmToPrefs(
        context: Context,
        id: Int,
        title: String,
        body: String,
        triggerAtMillis: Long
    ) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val arr = try {
            JSONArray(prefs.getString(KEY_ALARMS_JSON, "[]") ?: "[]")
        } catch (_: Exception) {
            JSONArray()
        }
        val next = JSONArray()
        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            if (obj.optInt("id", -1) != id) {
                next.put(obj)
            }
        }
        next.put(
            JSONObject().apply {
                put("id", id)
                put("title", title)
                put("body", body)
                put("triggerAtMillis", triggerAtMillis)
            }
        )
        prefs.edit().putString(KEY_ALARMS_JSON, next.toString()).apply()
    }
}

class ClassReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val wakeLock = try {
            pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "gclass:reminder_wake")?.apply {
                setReferenceCounted(false)
                acquire(4000L)
            }
        } catch (_: Exception) {
            null
        }

        try {
            val id = intent.getIntExtra("id", 9999)
            val title = intent.getStringExtra("title") ?: "GClass 课刻提醒"
            val body = intent.getStringExtra("body") ?: "即将上课，请准备好前往教室"
            NativeAlarmHelper.postNotificationNow(context, id, title, body)
            WidgetScheduleResolver.triggerAllWidgetsRefresh(context)
        } finally {
            try {
                if (wakeLock?.isHeld == true) {
                    wakeLock.release()
                }
            } catch (_: Exception) {}
        }
    }
}

class ReminderBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (action == Intent.ACTION_BOOT_COMPLETED ||
            action == Intent.ACTION_MY_PACKAGE_REPLACED ||
            action == "android.intent.action.QUICKBOOT_POWERON"
        ) {
            NativeAlarmHelper.restorePersistedAlarms(context)
            WidgetScheduleResolver.triggerAllWidgetsRefresh(context)
        }
    }
}
