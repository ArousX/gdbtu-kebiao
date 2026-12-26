package com.arousx.gdbtu_kebiao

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
    val isRetake: Boolean,
    val accent: Int = 0
)

data class ResolvedWidgetState(
    val header: String,
    val badge: String,
    val nextTitle: String,
    val nextRoom: String,
    val nextTime: String,
    val items: List<ResolvedWidgetCourse>,
    val nextTriggerMillis: Long,
    val statusDetail: String = ""
)

// Kept independent of Android for deterministic testing of bell and date boundaries.
object WidgetSchedule {
    // Keep the room number at the end even when the source adds a lab description.
    private val roomNumber = Regex("""([^\s]*?[楼栋幢馆座区])\s*([A-Za-z]?\d[\dA-Za-z-]*(?:室)?)(?:\s+.*|[（(].*|$)""")

    fun roomLabel(room: String): String {
        val match = roomNumber.matchEntire(room.trim()) ?: return room
        return match.groupValues[1] + match.groupValues[2]
    }

    fun rowsForHeight(heightDp: Int, scale: Float, size: Int): Int {
        // Reserve padding, the header and a minimum readable line height.
        val available = (heightDp - 24) / scale - 18
        return minOf(size, (available / 25).toInt().coerceIn(1, 5))
    }

    private val WEEKDAY_NAMES = arrayOf("", "周一", "周二", "周三", "周四", "周五", "周六", "周日")

    fun resolve(rawPayload: String, nowMillis: Long): ResolvedWidgetState {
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
                nextTitle = "点击导入课表",
                nextRoom = "登录后同步",
                nextTime = "",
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
            remainingToday
        }

        val dowLabel = WEEKDAY_NAMES.getOrElse(primaryDow) { "" }
        val month = primaryCal.get(Calendar.MONTH) + 1
        val day = primaryCal.get(Calendar.DAY_OF_MONTH)

        val date = "$dowLabel $month/$day"
        val week = if (primaryWeek in 1..totalWeeks) "第${primaryWeek}周 · " else ""
        val header = "$week$date"

        if (primaryCourses.isEmpty()) {
            val finished = todayCourses.isNotEmpty()
            return ResolvedWidgetState(
                header = header,
                badge = if (finished) "今日已下课" else "今日无课",
                nextTitle = if (finished) "明天没有课" else "今明两天无课",
                nextRoom = "点击查看课表",
                nextTime = "",
                items = emptyList(),
                nextTriggerMillis = nextMidnightMillis
            )
        }

        val list = primaryCourses
        val course = list.first()
        var badge = if (isTomorrowPreview) "明日首节" else "下一节课"
        var detail = ""
        var trigger = nextMidnightMillis
        if (!isTomorrowPreview) {
            // Resolve against each bell, including custom breaks inside a multi-period course.
            val periods = periodStartMap.keys.filter { it in course.startPeriod..course.endPeriod }
            val active = periods.firstOrNull {
                nowMinutes >= periodStartMap.getValue(it) && nowMinutes < (periodEndMap[it] ?: 0)
            }
            val next = periods.filter { periodStartMap.getValue(it) > nowMinutes }
                .minByOrNull { periodStartMap.getValue(it) }
            if (active != null) {
                badge = "正在上课"
                detail = "${periodEndStrMap.getValue(active)} 下课"
            } else if (next != null && next > course.startPeriod) {
                badge = "课间休息"
                detail = "${periodStartStrMap.getValue(next)} 继续"
            }
            // A later overlapping class can finish before the focused course.
            val boundary = (periods.mapNotNull { periodStartMap[it] } +
                periods.mapNotNull { periodEndMap[it] } +
                list.mapNotNull { periodEndMap[it.endPeriod] })
                .filter { it > nowMinutes }.minOrNull()
            if (boundary != null) {
                trigger = (todayCal.clone() as Calendar).apply {
                    add(Calendar.MINUTE, boundary)
                }.timeInMillis
            }
        }

        return ResolvedWidgetState(
            header = header,
            badge = badge,
            nextTitle = course.name,
            nextRoom = course.room,
            nextTime = course.time.replace("-", "–"),
            items = list,
            nextTriggerMillis = trigger,
            statusDetail = detail
        )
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
                    isRetake = obj.optBoolean("isRetake", false),
                    accent = obj.optLong("accent", 0L).toInt()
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
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis
    }
}
