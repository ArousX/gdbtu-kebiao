package com.arousx.gdbtu_kebiao

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import es.antonborri.home_widget.HomeWidgetPlugin

object WidgetScheduleResolver {
    const val ACTION_WIDGET_REFRESH = "com.arousx.gdbtu_kebiao.ACTION_WIDGET_REFRESH"
    private const val PAYLOAD_KEY = "widget_schedule_payload_json"
    private const val REFRESH_REQUEST_CODE = 77001

    fun resolve(context: Context, nowMillis: Long = System.currentTimeMillis()): ResolvedWidgetState? {
        val prefs = HomeWidgetPlugin.getData(context)
        val rawPayload = prefs.getString(PAYLOAD_KEY, null) ?: return null
        if (rawPayload.isBlank()) return null

        return try {
            WidgetSchedule.resolve(rawPayload, nowMillis)
        } catch (_: Exception) {
            null
        }
    }

    fun scheduleNextWidgetRefresh(context: Context, triggerAtMillis: Long) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val intent = Intent(context, WidgetRefreshReceiver::class.java).apply {
            action = ACTION_WIDGET_REFRESH
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        val pi = PendingIntent.getBroadcast(context, REFRESH_REQUEST_CODE, intent, flags)
        val safeTrigger = maxOf(triggerAtMillis, System.currentTimeMillis() + 5_000L)

        try {
            val canExact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S || am.canScheduleExactAlarms()
            if (canExact && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, safeTrigger, pi)
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, safeTrigger, pi)
            } else {
                am.set(AlarmManager.RTC_WAKEUP, safeTrigger, pi)
            }
        } catch (_: SecurityException) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, safeTrigger, pi)
                } else {
                    am.set(AlarmManager.RTC_WAKEUP, safeTrigger, pi)
                }
            } catch (_: Exception) {}
        } catch (_: Exception) {}
    }

    fun triggerAllWidgetsRefresh(context: Context) {
        try {
            val manager = AppWidgetManager.getInstance(context)
            val nextIds = manager.getAppWidgetIds(
                ComponentName(context, NextClassWidgetProvider::class.java)
            )
            if (nextIds.isNotEmpty()) {
                NextClassWidgetProvider().onUpdate(context, manager, nextIds)
            }
            val listIds = manager.getAppWidgetIds(
                ComponentName(context, TodayListWidgetProvider::class.java)
            )
            if (listIds.isNotEmpty()) {
                TodayListWidgetProvider().onUpdate(context, manager, listIds)
            }
        } catch (_: Exception) {}
    }
}

class WidgetRefreshReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (action == WidgetScheduleResolver.ACTION_WIDGET_REFRESH ||
            action == Intent.ACTION_DATE_CHANGED ||
            action == Intent.ACTION_TIME_CHANGED ||
            action == Intent.ACTION_TIMEZONE_CHANGED
        ) {
            WidgetScheduleResolver.triggerAllWidgetsRefresh(context)
        }
    }
}
