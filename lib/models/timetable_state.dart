import 'app_config.dart';
import 'course.dart';

class DayScheduleView {
  final DateTime date;
  final int weekNumber;
  final bool isTomorrowPreview;
  final List<CourseItem> courses;

  const DayScheduleView({
    required this.date,
    required this.weekNumber,
    required this.isTomorrowPreview,
    required this.courses,
  });
}

class TimetableData {
  final String semesterName;
  final String semesterStartMonday; // YYYY-MM-DD
  final int totalWeeks;
  final DateTime? lastSyncedAt;
  final List<CourseItem> courses;
  final List<UnslottedCourse> unslottedCourses;

  /// Course names marked as 免听 (exempt from attendance). All slots of these
  /// courses stay hidden across future refreshes and receive no reminders.
  final List<String> exemptCourseNames;

  // User preferences
  final String campusId; // 'xinghu' | 'dawang'
  final List<BellPeriod>? customBellSchedule;
  final bool reminderEnabled;
  final bool calendarReminderEnabled;
  final int reminderMinutesBefore;
  final bool showNonCurrentWeekInGrid;
  final bool hasCompletedOnboarding;

  const TimetableData({
    required this.semesterName,
    required this.semesterStartMonday,
    required this.totalWeeks,
    this.lastSyncedAt,
    required this.courses,
    this.unslottedCourses = const [],
    this.exemptCourseNames = const [],
    this.campusId = AppRemoteConfig.campusXinghu,
    this.customBellSchedule,
    this.reminderEnabled = true,
    this.calendarReminderEnabled = false,
    this.reminderMinutesBefore = 15,
    this.showNonCurrentWeekInGrid = false,
    this.hasCompletedOnboarding = false,
  });

  bool get hasCustomBellSchedule =>
      customBellSchedule != null && customBellSchedule!.isNotEmpty;

  bool get hasAnyCourses => courses.isNotEmpty || unslottedCourses.isNotEmpty;

  bool isCourseHiddenOrExempt(CourseItem c) =>
      c.isHidden || exemptCourseNames.contains(c.name);

  DateTime get startMondayDate {
    final parts = semesterStartMonday.split('-');
    if (parts.length == 3) {
      final y = int.tryParse(parts[0]) ?? 2026;
      final m = int.tryParse(parts[1]) ?? 8;
      final d = int.tryParse(parts[2]) ?? 31;
      return DateTime(y, m, d);
    }
    return DateTime(2026, 8, 31);
  }

  /// Returns 1-based teaching week for [date]. Can be <= 0 before semester
  /// starts or > totalWeeks after semester ends.
  int weekNumberForDate(DateTime date) {
    final localDate = DateTime(date.year, date.month, date.day);
    final diffDays = localDate.difference(startMondayDate).inDays;
    // Floor division, so the days before week 1 belong to week 0 (and earlier
    // negatives to -1, -2 ...). The previous negative branch rounded the other
    // way and reported -1 for the Sunday right before the semester started.
    return (diffDays / 7).floor() + 1;
  }

  int clampedWeekForDate(DateTime date) {
    final w = weekNumberForDate(date);
    if (w < 1) return 1;
    if (w > totalWeeks) return totalWeeks;
    return w;
  }

  DateTime dateForWeekAndDay(int week, int dayOfWeek) {
    return startMondayDate.add(Duration(days: (week - 1) * 7 + (dayOfWeek - 1)));
  }

  List<CourseItem> coursesForDate(DateTime date) {
    final week = weekNumberForDate(date);
    if (week < 1 || week > totalWeeks) return const [];
    final dow = date.weekday; // 1=Mon..7=Sun
    final list = courses
        .where((c) =>
            !isCourseHiddenOrExempt(c) &&
            c.dayOfWeek == dow &&
            c.weeks.contains(week))
        .toList()
      ..sort((a, b) {
        final p = a.startPeriod.compareTo(b.startPeriod);
        if (p != 0) return p;
        // Put non-retake courses ahead of retake courses on overlap
        if (a.isRetake != b.isRetake) return a.isRetake ? 1 : -1;
        return a.name.compareTo(b.name);
      });
    return list;
  }

  /// Resolves what the default Today screen should highlight:
  /// - If today still has ongoing or upcoming classes -> show Today.
  /// - If today has no classes OR all today's classes have ended -> auto preview Tomorrow!
  DayScheduleView resolvePrimaryDay(DateTime now, AppRemoteConfig config) {
    final today = DateTime(now.year, now.month, now.day);
    final todayCourses = coursesForDate(today);
    final nowMinutes = now.hour * 60 + now.minute;

    final hasRemainingToday = todayCourses.any((c) {
      final endMin = config.periodOf(c.endPeriod)?.endMinutes ?? 1320;
      return nowMinutes < endMin;
    });

    if (hasRemainingToday) {
      return DayScheduleView(
        date: today,
        weekNumber: weekNumberForDate(today),
        isTomorrowPreview: false,
        courses: todayCourses,
      );
    }

    final tomorrow = today.add(const Duration(days: 1));
    final tomorrowCourses = coursesForDate(tomorrow);
    if (tomorrowCourses.isNotEmpty) {
      return DayScheduleView(
        date: tomorrow,
        weekNumber: weekNumberForDate(tomorrow),
        isTomorrowPreview: true,
        courses: tomorrowCourses,
      );
    }

    return DayScheduleView(
      date: today,
      weekNumber: weekNumberForDate(today),
      isTomorrowPreview: false,
      courses: todayCourses,
    );
  }

  TimetableData copyWith({
    String? semesterName,
    String? semesterStartMonday,
    int? totalWeeks,
    DateTime? lastSyncedAt,
    List<CourseItem>? courses,
    List<UnslottedCourse>? unslottedCourses,
    List<String>? exemptCourseNames,
    String? campusId,
    List<BellPeriod>? customBellSchedule,
    bool clearCustomBellSchedule = false,
    bool? reminderEnabled,
    bool? calendarReminderEnabled,
    int? reminderMinutesBefore,
    bool? showNonCurrentWeekInGrid,
    bool? hasCompletedOnboarding,
  }) {
    return TimetableData(
      semesterName: semesterName ?? this.semesterName,
      semesterStartMonday: semesterStartMonday ?? this.semesterStartMonday,
      totalWeeks: totalWeeks ?? this.totalWeeks,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      courses: courses ?? this.courses,
      unslottedCourses: unslottedCourses ?? this.unslottedCourses,
      exemptCourseNames: exemptCourseNames ?? this.exemptCourseNames,
      campusId: campusId ?? this.campusId,
      customBellSchedule: clearCustomBellSchedule
          ? null
          : (customBellSchedule ?? this.customBellSchedule),
      reminderEnabled: reminderEnabled ?? this.reminderEnabled,
      calendarReminderEnabled:
          calendarReminderEnabled ?? this.calendarReminderEnabled,
      reminderMinutesBefore:
          reminderMinutesBefore ?? this.reminderMinutesBefore,
      showNonCurrentWeekInGrid:
          showNonCurrentWeekInGrid ?? this.showNonCurrentWeekInGrid,
      hasCompletedOnboarding:
          hasCompletedOnboarding ?? this.hasCompletedOnboarding,
    );
  }

  factory TimetableData.empty(AppRemoteConfig config) {
    return TimetableData(
      semesterName: config.semesterFallback.name,
      semesterStartMonday: config.semesterFallback.startMonday,
      totalWeeks: config.semesterFallback.totalWeeks,
      courses: const [],
      unslottedCourses: const [],
      exemptCourseNames: const [],
    );
  }

  factory TimetableData.fromJson(
    Map<String, dynamic> json,
    AppRemoteConfig fallbackConfig,
  ) {
    final parsedCourses = ((json['courses'] as List<dynamic>?) ?? const [])
        .map((e) => CourseItem.fromJson(e as Map<String, dynamic>))
        .toList();
    final parsedUnslotted =
        ((json['unslottedCourses'] as List<dynamic>?) ?? const [])
            .map((e) => UnslottedCourse.fromJson(e as Map<String, dynamic>))
            .toList();
    return TimetableData(
      semesterName: json['semesterName'] as String? ??
          fallbackConfig.semesterFallback.name,
      semesterStartMonday: json['semesterStartMonday'] as String? ??
          fallbackConfig.semesterFallback.startMonday,
      totalWeeks: (json['totalWeeks'] as num?)?.toInt() ??
          fallbackConfig.semesterFallback.totalWeeks,
      lastSyncedAt: json['lastSyncedAt'] != null
          ? DateTime.tryParse(json['lastSyncedAt'] as String)
          : null,
      courses: parsedCourses,
      unslottedCourses: parsedUnslotted,
      exemptCourseNames: ((json['exemptCourseNames'] as List<dynamic>?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      campusId: json['campusId'] as String? ?? AppRemoteConfig.campusXinghu,
      customBellSchedule: (json['customBellSchedule'] as List<dynamic>?)
          ?.whereType<Map<String, dynamic>>()
          .map(BellPeriod.fromJson)
          .toList(),
      reminderEnabled: json['reminderEnabled'] as bool? ?? true,
      calendarReminderEnabled:
          json['calendarReminderEnabled'] as bool? ?? false,
      reminderMinutesBefore:
          (json['reminderMinutesBefore'] as num?)?.toInt() ?? 15,
      showNonCurrentWeekInGrid:
          json['showNonCurrentWeekInGrid'] as bool? ?? false,
      hasCompletedOnboarding: json['hasCompletedOnboarding'] as bool? ??
          (parsedCourses.isNotEmpty || parsedUnslotted.isNotEmpty),
    );
  }

  Map<String, dynamic> toJson() => {
        'semesterName': semesterName,
        'semesterStartMonday': semesterStartMonday,
        'totalWeeks': totalWeeks,
        'lastSyncedAt': lastSyncedAt?.toIso8601String(),
        'courses': courses.map((e) => e.toJson()).toList(),
        'unslottedCourses': unslottedCourses.map((e) => e.toJson()).toList(),
        'exemptCourseNames': exemptCourseNames,
        'campusId': campusId,
        if (customBellSchedule != null && customBellSchedule!.isNotEmpty)
          'customBellSchedule':
              customBellSchedule!.map((e) => e.toJson()).toList(),
        'reminderEnabled': reminderEnabled,
        'calendarReminderEnabled': calendarReminderEnabled,
        'reminderMinutesBefore': reminderMinutesBefore,
        'showNonCurrentWeekInGrid': showNonCurrentWeekInGrid,
        'hasCompletedOnboarding': hasCompletedOnboarding,
      };
}
