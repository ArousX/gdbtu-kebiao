package com.arousx.gdbtu_kebiao

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetPlugin
import org.json.JSONArray

class TodayListWidgetProvider : AppWidgetProvider() {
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

            val header = resolved?.header
                ?: (prefs.getString("widget_header", "GClass 课刻") ?: "GClass 课刻")

            val items = mutableListOf<Triple<String, String, String>>()
            if (resolved != null) {
                for (c in resolved.items.take(3)) {
                    items.add(Triple(c.name, c.room, "${c.time} · ${c.periodLabel}"))
                }
                WidgetScheduleResolver.scheduleNextWidgetRefresh(
                    context,
                    resolved.nextTriggerMillis
                )
            } else {
                val listJson = prefs.getString("widget_list_json", "[]") ?: "[]"
                try {
                    val arr = JSONArray(listJson)
                    for (i in 0 until minOf(arr.length(), 3)) {
                        val obj = arr.getJSONObject(i)
                        val name = obj.optString("name", "")
                        val room = obj.optString("room", "")
                        val time = obj.optString("time", "")
                        val period = obj.optString("periodLabel", "")
                        items.add(Triple(name, room, "$time · $period"))
                    }
                } catch (_: Exception) {
                    // Keep empty list safely
                }
            }

            val launchIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pendingIntent = PendingIntent.getActivity(
                context,
                102,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val rowIds = listOf(R.id.row_1, R.id.row_2, R.id.row_3)
            val titleIds = listOf(R.id.row_1_title, R.id.row_2_title, R.id.row_3_title)
            val metaIds = listOf(R.id.row_1_meta, R.id.row_2_meta, R.id.row_3_meta)

            for (widgetId in appWidgetIds) {
                val views = RemoteViews(context.packageName, R.layout.widget_today_list).apply {
                    setTextViewText(R.id.tv_list_header, header)
                    setOnClickPendingIntent(R.id.widget_list_root, pendingIntent)

                    if (items.isEmpty()) {
                        setViewVisibility(R.id.tv_list_empty, View.VISIBLE)
                        for (r in rowIds) setViewVisibility(r, View.GONE)
                    } else {
                        setViewVisibility(R.id.tv_list_empty, View.GONE)
                        for (i in 0 until 3) {
                            if (i < items.size) {
                                setViewVisibility(rowIds[i], View.VISIBLE)
                                setTextViewText(titleIds[i], items[i].first)
                                setTextViewText(metaIds[i], "${items[i].third}  ${items[i].second}")
                            } else {
                                setViewVisibility(rowIds[i], View.GONE)
                            }
                        }
                    }
                }
                appWidgetManager.updateAppWidget(widgetId, views)
            }
        }
    }
}
