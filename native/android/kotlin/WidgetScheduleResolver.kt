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
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar
import java.util.TimeZone

data class ResolvedWidgetCourse(
    val name: String,
    val room: String,
    val time: String,
    val periodLabel: String,
    val teacher: String,
    val startPeriod: Int,
    val endPeriod: Int,
    val isRetake: Boolean
)

data class ResolvedWidgetState(
    val header: String,
    val badge: String,
    val nextTitle: String,
    val nextRoom: String,
    val nextTime: String,
    val items: List<ResolvedWidgetCourse>,
    val nextTriggerMillis: Long
)

object WidgetScheduleResolver {
    const val ACTION_WIDGET_REFRESH = "com.arousx.gdbtu_kebiao.ACTION_WIDGET_REFRESH"
    private const val PAYLOAD_KEY = "widget_schedule_payload_json"
    private const val REFRESH_REQUEST_CODE = 77001
    private val WEEKDAY_NAMES = arrayOf("", "周一", "周二", "周三", "周四", "周五", "周六", "周日")

    fun resolve(context: Context, nowMillis: Long = System.currentTimeMillis()): ResolvedWidgetState? {
        val prefs = HomeWidgetPlugin.getData(context)
        val rawPayload = prefs.getString(PAYLOAD_KEY, null) ?: return null
        if (rawPayload.isBlank()) return null

        return try {
            val root = JSONObject(rawPayload)
            val hasAnyCourses = root.optBoolean("hasAnyCourses", false)
            val startMondayStr = root.optString("semesterStartMonday", "2026-08-31")
            val totalWeeks = root.optInt("totalWeeks", 20).coerceAtLeast(1)

            val periodStartMap = HashMap<Int, Int>()
            val periodEndMap = HashMap<Int, Int>()
            val periodStartStrMap = HashMap<Int, String>()
            val periodEndStrMap = HashMap<Int, String>()
            val periodsArr = root.optJSONArray("periods") ?: JSONArray()
            for (i in 0 until periodsArr.length()) {
                val p = periodsArr.optJSONObject(i) ?: continue
                val num = p.optInt("period", -1)
                if (num <= 0) continue
                val startStr = p.optString("start", "08:00")
                val endStr = p.optString("end", "08:45")
                periodStartStrMap[num] = startStr
                periodEndStrMap[num] = endStr
                periodStartMap[num] = p.optInt("startMin", parseMinutes(startStr, 480))
                periodEndMap[num] = p.optInt("endMin", parseMinutes(endStr, 525))
            }

            val nowCal = Calendar.getInstance().apply { timeInMillis = nowMillis }
            val nextMidnightMillis = nextMidnightRefreshMillis(nowCal)

            if (!hasAnyCourses) {
                return ResolvedWidgetState(
                    header = "GClass 课刻",
                    badge = "未同步",
                    nextTitle = "点我导入课表",
                    nextRoom = "首次登录自动同步",
                    nextTime = "之后离线秒开",
                    items = emptyList(),
                    nextTriggerMillis = nextMidnightMillis
                )
            }

            val startCal = parseDateCal(startMondayStr)
            val todayCal = Calendar.getInstance().apply {
                timeInMillis = nowMillis
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            val tomorrowCal = (todayCal.clone() as Calendar).apply {
                add(Calendar.DAY_OF_YEAR, 1)
            }

            val coursesArr = root.optJSONArray("courses") ?: JSONArray()
            val todayWeek = weekNumberForDate(todayCal, startCal)
            val todayDow = isoWeekday(todayCal)
            val todayCourses = collectCoursesForDay(
                coursesArr,
                todayWeek,
                totalWeeks,
                todayDow,
                periodStartStrMap,
                periodEndStrMap
            )

            val nowMinutes = nowCal.get(Calendar.HOUR_OF_DAY) * 60 + nowCal.get(Calendar.MINUTE)
            val remainingToday = todayCourses.filter { c ->
                val endMin = periodEndMap[c.endPeriod] ?: 1320
                nowMinutes < endMin
            }

            val isTomorrowPreview = remainingToday.isEmpty()
            val primaryCal = if (isTomorrowPreview) tomorrowCal else todayCal
            val primaryWeek = weekNumberForDate(primaryCal, startCal)
            val primaryDow = isoWeekday(primaryCal)
            val primaryCourses = if (isTomorrowPreview) {
                collectCoursesForDay(
                    coursesArr,
                    primaryWeek,
                    totalWeeks,
                    primaryDow,
                    periodStartStrMap,
                    periodEndStrMap
                )
            } else {
                todayCourses
            }

            val dowLabel = WEEKDAY_NAMES.getOrElse(primaryDow) { "" }
            val month = primaryCal.get(Calendar.MONTH) + 1
            val day = primaryCal.get(Calendar.DAY_OF_MONTH)
            val header = if (isTomorrowPreview) {
                "明日预告 · 第${primaryWeek}周 $dowLabel"
            } else {
                "第${primaryWeek}周 · $dowLabel $month/$day"
            }

            if (primaryCourses.isEmpty()) {
                return ResolvedWidgetState(
                    header = header,
                    badge = "今日无课",
                    nextTitle = "好好休息一下",
                    nextRoom = "今明两天暂无排课",
                    nextTime = "点击查看整周课表",
                    items = emptyList(),
                    nextTriggerMillis = nextMidnightMillis
                )
            }

            val listToDisplay = if (isTomorrowPreview) primaryCourses else remainingToday
            val nextCourse = listToDisplay.first()
            val nextStartMin = periodStartMap[nextCourse.startPeriod]
            val nextEndMin = periodEndMap[nextCourse.endPeriod]
            val isOngoing = !isTomorrowPreview &&
                nextStartMin != null &&
                nextEndMin != null &&
                nowMinutes >= nextStartMin &&
                nowMinutes < nextEndMin

            val badge = when {
                isTomorrowPreview -> "明日首节"
                isOngoing -> "正在上课"
                else -> "下一节课"
            }

            var nextBoundaryMin: Int? = null
            if (!isTomorrowPreview) {
                for (c in remainingToday) {
                    val sMin = periodStartMap[c.startPeriod]
                    val eMin = periodEndMap[c.endPeriod]
                    if (sMin != null && sMin > nowMinutes) {
                        if (nextBoundaryMin == null || sMin < nextBoundaryMin) {
                            nextBoundaryMin = sMin
                        }
                    }
                    if (eMin != null && eMin > nowMinutes) {
                        if (nextBoundaryMin == null || eMin < nextBoundaryMin) {
                            nextBoundaryMin = eMin
                        }
                    }
                }
            }

            val nextTriggerMillis = if (nextBoundaryMin != null) {
                (todayCal.clone() as Calendar).apply {
                    add(Calendar.MINUTE, nextBoundaryMin)
                    set(Calendar.SECOND, 3)
                }.timeInMillis
            } else {
                nextMidnightMillis
            }

            ResolvedWidgetState(
                header = header,
                badge = badge,
                nextTitle = nextCourse.name,
                nextRoom = nextCourse.room,
                nextTime = "${nextCourse.time.replace("-", " - ")} · ${nextCourse.periodLabel}",
                items = listToDisplay.take(4),
                nextTriggerMillis = nextTriggerMillis
            )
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
                NextClassWidgetProvider.updateWidgets(context, manager, nextIds)
            }
            val listIds = manager.getAppWidgetIds(
                ComponentName(context, TodayListWidgetProvider::class.java)
            )
            if (listIds.isNotEmpty()) {
                TodayListWidgetProvider.updateWidgets(context, manager, listIds)
            }
        } catch (_: Exception) {}
    }

    private fun collectCoursesForDay(
        coursesArr: JSONArray,
        week: Int,
        totalWeeks: Int,
        dow: Int,
        periodStartStrMap: Map<Int, String>,
        periodEndStrMap: Map<Int, String>
    ): List<ResolvedWidgetCourse> {
        if (week < 1 || week > totalWeeks) return emptyList()
        val list = ArrayList<ResolvedWidgetCourse>()
        for (i in 0 until coursesArr.length()) {
            val obj = coursesArr.optJSONObject(i) ?: continue
            if (obj.optInt("dayOfWeek", -1) != dow) continue
            val weeksArr = obj.optJSONArray("weeks") ?: continue
            var hasWeek = false
            for (w in 0 until weeksArr.length()) {
                if (weeksArr.optInt(w, -1) == week) {
                    hasWeek = true
                    break
                }
            }
            if (!hasWeek) continue

            val startPeriod = obj.optInt("startPeriod", 1)
            val endPeriod = obj.optInt("endPeriod", startPeriod)
            val s = periodStartStrMap[startPeriod] ?: "08:00"
            val e = periodEndStrMap[endPeriod] ?: "09:40"
            val pLabel = if (startPeriod == endPeriod) {
                "第${startPeriod}节"
            } else {
                "${startPeriod}-${endPeriod}节"
            }
            val rawRoom = obj.optString("room", "").trim()
            list.add(
                ResolvedWidgetCourse(
                    name = obj.optString("name", ""),
                    room = if (rawRoom.isEmpty()) "教室待定" else rawRoom,
                    time = "$s-$e",
                    periodLabel = pLabel,
                    teacher = obj.optString("teacher", ""),
                    startPeriod = startPeriod,
                    endPeriod = endPeriod,
                    isRetake = obj.optBoolean("isRetake", false)
                )
            )
        }
        list.sortWith(
            compareBy<ResolvedWidgetCourse> { it.startPeriod }
                .thenBy { it.isRetake }
                .thenBy { it.name }
        )
        return list
    }

    private fun parseDateCal(yyyyMmDd: String): Calendar {
        val parts = yyyyMmDd.split("-")
        val y = parts.getOrNull(0)?.toIntOrNull() ?: 2026
        val m = parts.getOrNull(1)?.toIntOrNull() ?: 8
        val d = parts.getOrNull(2)?.toIntOrNull() ?: 31
        return Calendar.getInstance().apply {
            set(Calendar.YEAR, y)
            set(Calendar.MONTH, (m - 1).coerceIn(0, 11))
            set(Calendar.DAY_OF_MONTH, d.coerceIn(1, 31))
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
    }

    private fun weekNumberForDate(targetCal: Calendar, startCal: Calendar): Int {
        val tzOffsetDiff = TimeZone.getDefault().getOffset(targetCal.timeInMillis) -
            TimeZone.getDefault().getOffset(startCal.timeInMillis)
        val diffMillis = (targetCal.timeInMillis - startCal.timeInMillis) + tzOffsetDiff
        val diffDays = Math.round(diffMillis / 86_400_000.0)
        val weekDelta = if (diffDays >= 0L) diffDays / 7L else -((-diffDays + 6L) / 7L)
        return weekDelta.toInt() + 1
    }

    private fun isoWeekday(cal: Calendar): Int {
        return when (cal.get(Calendar.DAY_OF_WEEK)) {
            Calendar.MONDAY -> 1
            Calendar.TUESDAY -> 2
            Calendar.WEDNESDAY -> 3
            Calendar.THURSDAY -> 4
            Calendar.FRIDAY -> 5
            Calendar.SATURDAY -> 6
            Calendar.SUNDAY -> 7
            else -> 1
        }
    }

    private fun parseMinutes(hhmm: String, fallback: Int): Int {
        val parts = hhmm.split(":")
        if (parts.size != 2) return fallback
        val h = parts[0].toIntOrNull() ?: return fallback
        val m = parts[1].toIntOrNull() ?: return fallback
        return h * 60 + m
    }

    private fun nextMidnightRefreshMillis(nowCal: Calendar): Long {
        return (nowCal.clone() as Calendar).apply {
            add(Calendar.DAY_OF_YEAR, 1)
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 1)
            set(Calendar.SECOND, 5)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis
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
