import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';
import '../models/app_config.dart';
import '../models/timetable_state.dart';
import '../ui/theme/app_theme.dart';

class WidgetService {
  static const String appGroupId = 'group.fun.arousx.gdbtukebiao';
  static const String androidNextWidget = 'NextClassWidgetProvider';
  static const String androidTodayListWidget = 'TodayListWidgetProvider';
  static const String iosWidgetKind = 'GdbtuKebiaoWidgets';

  static const List<String> _weekdayNames = [
    '',
    '周一',
    '周二',
    '周三',
    '周四',
    '周五',
    '周六',
    '周日',
  ];

  Future<void> init() async {
    if (kIsWeb) return;
    try {
      await HomeWidget.setAppGroupId(appGroupId);
    } catch (_) {
      // Safe no-op on unsupported platforms
    }
  }

  /// Pushes pre-computed Today / Tomorrow schedule snapshot to native Android & iOS widgets.
  Future<void> syncWidgets(TimetableData data, AppRemoteConfig config) async {
    if (kIsWeb) return;
    try {
      final now = DateTime.now();
      final nowMin = now.hour * 60 + now.minute;
      final primary = data.resolvePrimaryDay(now, config);
      final dowLabel = _weekdayNames[primary.date.weekday];
      final header = primary.isTomorrowPreview
          ? '明日预告 · 第${primary.weekNumber}周 $dowLabel'
          : '第${primary.weekNumber}周 · $dowLabel ${primary.date.month}/${primary.date.day}';

      final payloadJson = _buildSchedulePayloadJson(data, config);

      if (!data.hasAnyCourses) {
        await _saveAll({
          'widget_mode': 'empty',
          'widget_header': 'GClass 课刻',
          'widget_next_badge': '未同步',
          'widget_next_title': '点我导入课表',
          'widget_next_room': '首次登录自动同步',
          'widget_next_time': '之后离线秒开',
          'widget_list_json': '[]',
          'widget_schedule_payload_json': payloadJson,
          'widget_updated_at': now.toIso8601String(),
        });
        return;
      }

      if (primary.courses.isEmpty) {
        await _saveAll({
          'widget_mode': 'free',
          'widget_header': header,
          'widget_next_badge': '今日无课',
          'widget_next_title': '好好休息一下',
          'widget_next_room': '今明两天暂无排课',
          'widget_next_time': '点击查看整周课表',
          'widget_list_json': '[]',
          'widget_schedule_payload_json': payloadJson,
          'widget_updated_at': now.toIso8601String(),
        });
        return;
      }

      // Filter remaining classes if showing today, or all classes if tomorrow preview
      final remaining = primary.isTomorrowPreview
          ? primary.courses
          : primary.courses.where((c) {
              final endMin = config.periodOf(c.endPeriod)?.endMinutes ?? 1320;
              return nowMin < endMin;
            }).toList();

      final listToDisplay = remaining.isNotEmpty ? remaining : primary.courses;
      final nextCourse = listToDisplay.first;
      final nextStart = config.periodOf(nextCourse.startPeriod);
      final nextEnd = config.periodOf(nextCourse.endPeriod);
      final isOngoing = !primary.isTomorrowPreview &&
          nextStart != null &&
          nextEnd != null &&
          nowMin >= nextStart.startMinutes &&
          nowMin < nextEnd.endMinutes;

      final badge = primary.isTomorrowPreview
          ? '明日首节'
          : isOngoing
              ? '正在上课'
              : '下一节课';

      final listItems = listToDisplay.take(4).map((c) {
        final s = config.periodOf(c.startPeriod)?.start ?? '';
        final e = config.periodOf(c.endPeriod)?.end ?? '';
        final pLabel = c.startPeriod == c.endPeriod
            ? '第${c.startPeriod}节'
            : '${c.startPeriod}-${c.endPeriod}节';
        return {
          'name': c.name,
          'room': c.location.isEmpty ? '教室待定' : c.location,
          'time': '$s-$e',
          'periodLabel': pLabel,
          'teacher': c.teacher,
          'accent': _widgetAccent(c.colorIndex),
        };
      }).toList();

      final nextPeriodLabel = nextCourse.startPeriod == nextCourse.endPeriod
          ? '第${nextCourse.startPeriod}节'
          : '${nextCourse.startPeriod}-${nextCourse.endPeriod}节';

      await _saveAll({
        'widget_mode': primary.isTomorrowPreview ? 'tomorrow' : 'today',
        'widget_header': header,
        'widget_next_badge': badge,
        'widget_next_title': nextCourse.name,
        'widget_next_room':
            nextCourse.location.isEmpty ? '教室待定' : nextCourse.location,
        'widget_next_time':
            '${config.timeRangeLabel(nextCourse.startPeriod, nextCourse.endPeriod)} · $nextPeriodLabel',
        'widget_list_json': jsonEncode(listItems),
        'widget_schedule_payload_json': payloadJson,
        'widget_updated_at': now.toIso8601String(),
      });
    } catch (_) {
      // Never block main UI if widget sync fails
    }
  }

  // Flutter 3.27 ships Color.value but does not yet expose toARGB32().
  // ignore: deprecated_member_use
  int _widgetAccent(int index) => CoursePalette.of(index).accent.value;

  String _buildSchedulePayloadJson(TimetableData data, AppRemoteConfig config) {
    final periods = config.bellSchedule
        .map((p) => {
              'period': p.period,
              'start': p.start,
              'end': p.end,
              'startMin': p.startMinutes,
              'endMin': p.endMinutes,
            })
        .toList();

    final courses = data.courses
        .where((c) => !data.isCourseHiddenOrExempt(c))
        .map((c) => {
              'name': c.name,
              'room': c.location,
              'teacher': c.teacher,
              'dayOfWeek': c.dayOfWeek,
              'startPeriod': c.startPeriod,
              'endPeriod': c.endPeriod,
              'weeks': c.weeks,
              'isRetake': c.isRetake,
              'accent': _widgetAccent(c.colorIndex),
            })
        .toList();

    return jsonEncode({
      'hasAnyCourses': data.hasAnyCourses,
      'semesterStartMonday': data.semesterStartMonday,
      'totalWeeks': data.totalWeeks,
      'periods': periods,
      'courses': courses,
    });
  }

  Future<void> _saveAll(Map<String, String> values) async {
    for (final entry in values.entries) {
      await HomeWidget.saveWidgetData<String>(entry.key, entry.value);
    }
    await HomeWidget.updateWidget(
      androidName: androidNextWidget,
      iOSName: iosWidgetKind,
    );
    await HomeWidget.updateWidget(
      androidName: androidTodayListWidget,
      iOSName: iosWidgetKind,
    );
  }
}
