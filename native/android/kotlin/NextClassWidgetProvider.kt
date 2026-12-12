package com.arousx.gdbtu_kebiao

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetPlugin

class NextClassWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        updateWidgets(context, appWidgetManager, appWidgetIds)
    }

    companion object {
        fun updateWidgets(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetIds: IntArray
        ) {
            val resolved = WidgetScheduleResolver.resolve(context)
            val prefs = HomeWidgetPlugin.getData(context)

            val badge = resolved?.badge
                ?: (prefs.getString("widget_next_badge", "GClass 课刻") ?: "GClass 课刻")
            val title = resolved?.nextTitle
                ?: (prefs.getString("widget_next_title", "点我导入课表") ?: "点我导入课表")
            val room = resolved?.nextRoom
                ?: (prefs.getString("widget_next_room", "首次登录自动同步") ?: "首次登录自动同步")
            val time = resolved?.nextTime
                ?: (prefs.getString("widget_next_time", "之后离线秒开") ?: "之后离线秒开")

            if (resolved != null) {
                WidgetScheduleResolver.scheduleNextWidgetRefresh(
                    context,
                    resolved.nextTriggerMillis
                )
            }

            val launchIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pendingIntent = PendingIntent.getActivity(
                context,
                101,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            for (widgetId in appWidgetIds) {
                val views = RemoteViews(context.packageName, R.layout.widget_next_class).apply {
                    setTextViewText(R.id.tv_next_badge, badge)
                    setTextViewText(R.id.tv_next_title, title)
                    setTextViewText(R.id.tv_next_room, room)
                    setTextViewText(R.id.tv_next_time, time)
                    setOnClickPendingIntent(R.id.widget_next_root, pendingIntent)
                }
                appWidgetManager.updateAppWidget(widgetId, views)
            }
        }
    }
}
