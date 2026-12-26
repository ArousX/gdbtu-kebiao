package com.arousx.gdbtu_kebiao

import java.util.Calendar

// JVM smoke test. Compile with WidgetSchedule.kt and org.json, then run WidgetScheduleTestKt.
fun main() {
    val payload = """
        {
          "semesterStartMonday":"2026-08-31","totalWeeks":17,"hasAnyCourses":true,
          "periods":[
            {"period":1,"start":"08:00","end":"08:45"},
            {"period":2,"start":"08:55","end":"09:40"},
            {"period":3,"start":"10:00","end":"10:45"}
          ],
          "courses":[
            {"name":"开发","accent":4282090230,"room":"明辨楼302","dayOfWeek":1,"weeks":[17],"startPeriod":1,"endPeriod":2},
            {"name":"算法","room":"","dayOfWeek":1,"weeks":[17],"startPeriod":3,"endPeriod":3},
            {"name":"数据库","dayOfWeek":2,"weeks":[17],"startPeriod":2,"endPeriod":2}
          ]
        }
    """.trimIndent()
    fun at(day: Int, hour: Int, minute: Int) = Calendar.getInstance().apply {
        clear()
        set(2026, Calendar.DECEMBER, day, hour, minute)
    }.timeInMillis
    fun state(hour: Int, minute: Int, day: Int = 21, json: String = payload) =
        WidgetSchedule.resolve(json, at(day, hour, minute))

    with(state(7, 59)) {
        check(badge == "下一节课" && nextRoom == "明辨楼302" && items.size == 2)
        check(items.first().accent == 0xFF3B82F6.toInt())
        check(items.last().accent == 0)
        check(nextTime == "08:00–09:40" && nextTriggerMillis == at(21, 8, 0))
    }
    with(state(8, 0)) {
        check(badge == "正在上课" && statusDetail == "08:45 下课")
        check(nextTriggerMillis == at(21, 8, 45))
    }
    with(state(8, 45)) {
        check(badge == "课间休息" && statusDetail == "08:55 继续")
        check(nextTriggerMillis == at(21, 8, 55))
    }
    check(state(8, 55).statusDetail == "09:40 下课")
    check(state(9, 40).nextTitle == "算法" && state(9, 40).nextRoom == "教室待定")
    check(state(10, 0).statusDetail == "10:45 下课")
    with(state(10, 45)) {
        check(badge == "明日首节" && nextTitle == "数据库")
        check(nextTriggerMillis == at(22, 0, 0))
    }
    check(state(0, 0, 22).badge == "下一节课")
    check(state(9, 40, 22).badge == "今日已下课")
    check(state(7, 0, 23).badge == "今日无课")
    check(state(8, 0, 27).items.isEmpty() && !state(8, 0, 27).header.contains("第18周"))
    check(state(8, 0, json = "{}").badge == "未同步")
    val custom = payload.replace("08:45", "08:48").replace("08:55", "09:05")
    check(state(8, 47, json = custom).badge == "正在上课")
    check(state(8, 50, json = custom).statusDetail == "09:05 继续")
    check(WidgetSchedule.roomLabel("明辨楼302 实训室") == "明辨楼302")
    check(WidgetSchedule.roomLabel("明辨楼 3-101（机房）") == "明辨楼3-101")
    check(WidgetSchedule.roomLabel("田径场") == "田径场")
    check(WidgetSchedule.rowsForHeight(120, 1f, 5) == 3)
    check(WidgetSchedule.rowsForHeight(120, 1.3f, 5) == 2)
    check(WidgetSchedule.rowsForHeight(220, 1f, 8) == 5)
    check(WidgetSchedule.rowsForHeight(200, 1f, 0) == 0)
    println("Widget schedule and layout checks passed")
}
