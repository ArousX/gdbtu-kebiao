package com.arousx.gdbtu_kebiao

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.os.Bundle
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetPlugin
import org.json.JSONArray

abstract class ScheduleWidgetProvider : AppWidgetProvider() {
    protected abstract val wide: Boolean

    override fun onAppWidgetOptionsChanged(
        context: Context, manager: AppWidgetManager, id: Int, options: Bundle
    ) = onUpdate(context, manager, intArrayOf(id))

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        if (ids.isEmpty()) return
        val state = WidgetScheduleResolver.resolve(context)?.also {
            WidgetScheduleResolver.scheduleNextWidgetRefresh(context, it.nextTriggerMillis)
        } ?: snapshot(context)
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val launch = PendingIntent.getActivity(
            context, 101, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        for (id in ids) {
            val options = manager.getAppWidgetOptions(id)
            val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
                .takeIf { it > 0 } ?: 120
            val scale = context.resources.configuration.fontScale.coerceAtLeast(1f)
            val views = if (wide) {
                listViews(context, state, height, scale)
            } else {
                val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
                    .takeIf { it > 0 } ?: 120
                nextViews(context, state, width, height, scale)
            }
            views.setOnClickPendingIntent(
                if (wide) R.id.widget_list_root else R.id.widget_next_root, launch
            )
            manager.updateAppWidget(id, views)
        }
    }

    private fun nextViews(
        context: Context, state: ResolvedWidgetState, width: Int, height: Int, scale: Float
    ) =
        RemoteViews(context.packageName, R.layout.widget_next_class).apply {
            val time = state.statusDetail.ifEmpty { state.nextTime }
            setTextViewText(R.id.tv_next_badge, state.badge)
            setTextViewText(R.id.tv_next_title, state.nextTitle)
            setTextViewText(R.id.tv_next_room, WidgetSchedule.roomLabel(state.nextRoom))
            setTextViewText(R.id.tv_next_time, time)
            visible(R.id.time_row, time.isNotEmpty())
            visible(R.id.room_pin, state.items.isNotEmpty())
            // Preserve the title and room on short launchers with enlarged system text.
            val maxScale = minOf((height - 60) / 60f, (width - 24) / 90f).coerceAtLeast(1f)
            val period = state.items.firstOrNull()?.periodLabel.orEmpty().replace('-', '–')
            // Never show a truncated range. Allow for side padding, badge insets and the gap.
            val labelPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                textSize = 11f * minOf(scale, maxScale)
            }
            val labelsWidth = labelPaint.measureText(state.badge) + labelPaint.measureText(period)
            setTextViewText(R.id.tv_next_period, period)
            visible(R.id.tv_next_period, period.isNotBlank() && width - 40 >= labelsWidth)
            if (height < 136 || width < 130 || scale > maxScale) {
                fun fit(id: Int, size: Float) =
                    setTextViewTextSize(id, TypedValue.COMPLEX_UNIT_DIP, size * minOf(scale, maxScale))
                fit(R.id.tv_next_badge, 11f)
                fit(R.id.tv_next_period, 11f)
                fit(R.id.tv_next_title, 15f)
                fit(R.id.tv_next_room, 14f)
                fit(R.id.tv_next_time, 12f)
            }
            setContentDescription(R.id.widget_next_root, listOf(
                state.badge, period, state.nextTitle, state.nextRoom, state.nextTime, state.statusDetail
            ).filter { it.isNotBlank() }.joinToString("，"))
        }

    private fun listViews(context: Context, state: ResolvedWidgetState, height: Int, scale: Float) =
        RemoteViews(context.packageName, R.layout.widget_today_list).apply {
            val items = state.items
            val available = (height - 24) / scale - 18
            val count = WidgetSchedule.rowsForHeight(height, scale, items.size)
            val expanded = count > 0 && available / count >= 40
            val more = if (items.size > count) "  +${items.size - count}" else ""
            val info = state.statusDetail.ifEmpty { state.header }
            setImageViewResource(R.id.list_symbol, if (state.statusDetail.isNotEmpty()) {
                R.drawable.widget_clock_accent
            } else {
                R.drawable.widget_calendar
            })
            setTextViewText(R.id.tv_list_header, when {
                state.badge == "明日首节" -> "明日课表"
                state.statusDetail.isNotEmpty() -> state.badge
                items.isEmpty() -> state.badge
                else -> "今日课表"
            } + more)
            setTextViewText(R.id.tv_list_info, info.removePrefix("明日预告 · "))
            visible(R.id.tv_list_empty, items.isEmpty())
            setTextViewText(R.id.tv_list_empty, state.nextTitle)
            visible(R.id.widget_rows, items.isNotEmpty())
            removeAllViews(R.id.widget_rows)
            for ((index, course) in items.take(count).withIndex()) {
                val row = RemoteViews(context.packageName, R.layout.widget_course_row).apply {
                    val time = course.time.split("-", "–", limit = 2)
                    setTextViewText(R.id.course_start, time.first().trim())
                    setTextViewText(R.id.course_end, time.getOrNull(1)?.trim().orEmpty())
                    setTextViewText(R.id.course_name, course.name)
                    setTextViewText(R.id.course_room, WidgetSchedule.roomLabel(course.room))
                    setTextViewText(R.id.course_meta, listOf(course.periodLabel, course.teacher)
                        .filter { it.isNotBlank() }.joinToString(" · "))
                    visible(R.id.course_end, expanded)
                    visible(R.id.course_meta, expanded)
                    visible(R.id.course_highlight, index == 0)
                    // Older snapshots omit the accent. Keep their default blue marker.
                    if (course.accent != 0) {
                        setImageViewBitmap(R.id.course_mark, marker(course.accent))
                    }
                    if (index == 0) {
                        setTextColor(R.id.course_start, context.getColor(R.color.widget_accent))
                    } else {
                        setTextColor(R.id.course_room, context.getColor(R.color.widget_secondary))
                    }
                    setContentDescription(R.id.course_row, listOf(
                        course.time, course.name, course.room, course.periodLabel, course.teacher
                    ).filter { it.isNotBlank() }.joinToString("，"))
                }
                addView(R.id.widget_rows, row)
            }
        }

    // A tiny rounded swatch avoids reliance on launcher support for remote color filters.
    private fun marker(color: Int): Bitmap =
        Bitmap.createBitmap(12, 48, Bitmap.Config.ARGB_8888).also { bitmap ->
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color }
            Canvas(bitmap).drawRoundRect(0f, 0f, 12f, 48f, 6f, 6f, paint)
        }

    private fun RemoteViews.visible(id: Int, show: Boolean) =
        setViewVisibility(id, if (show) View.VISIBLE else View.GONE)

    // Apps upgraded from snapshot-only versions may not have the full schedule until next launch.
    private fun snapshot(context: Context): ResolvedWidgetState {
        val prefs = HomeWidgetPlugin.getData(context)
        fun text(key: String, default: String = "") = prefs.getString(key, default) ?: default
        val rows = runCatching { JSONArray(text("widget_list_json", "[]")) }.getOrNull()
        val courses = (0 until (rows?.length() ?: 0)).mapNotNull { i ->
            val row = rows?.optJSONObject(i) ?: return@mapNotNull null
            ResolvedWidgetCourse(
                row.optString("name"), row.optString("room"), row.optString("time"),
                row.optString("periodLabel"), row.optString("teacher"), 0, 0, false,
                row.optLong("accent", 0L).toInt()
            )
        }
        return ResolvedWidgetState(
            header = text("widget_header", "GClass 课刻"),
            badge = text("widget_next_badge", "未同步"),
            nextTitle = text("widget_next_title", "点击导入课表"),
            nextRoom = text("widget_next_room", "首次登录自动同步"),
            nextTime = text("widget_next_time").substringBefore(" · "),
            items = courses,
            nextTriggerMillis = 0
        )
    }
}
