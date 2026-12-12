import 'package:flutter/material.dart';
import 'models/app_config.dart';
import 'models/course.dart';
import 'models/timetable_state.dart';
import 'services/config_service.dart';
import 'services/credential_service.dart';
import 'services/merge_service.dart';
import 'services/native_bridge.dart';
import 'services/notification_service.dart';
import 'services/storage_service.dart';
import 'services/widget_service.dart';
import 'ui/screens/home_shell.dart';
import 'ui/screens/webview_sync_screen.dart';
import 'ui/theme/app_theme.dart';

class AppController extends ChangeNotifier {
  final ConfigService _configService = ConfigService();
  final CredentialService _credentialService = const CredentialService();
  final StorageService _storageService = StorageService();
  final WidgetService _widgetService = WidgetService();
  final NotificationService _notificationService = NotificationService();

  bool _isReady = false;
  late AppRemoteConfig _config;
  late TimetableData _data;
  Set<String> _dismissedAnnouncementIds = const {};

  bool get isReady => _isReady;
  AppRemoteConfig get config => _isReady
      ? _config.withEffectiveBellSchedule(
          campusId: _data.campusId,
          customBellSchedule: _data.customBellSchedule,
        )
      : _config;
  TimetableData get data => _data;

  AnnouncementConfig? get activeAnnouncement {
    if (!_isReady) return null;
    final ann = _config.announcement;
    if (ann == null || !ann.isActiveAt(DateTime.now())) return null;
    if (ann.dismissible && _dismissedAnnouncementIds.contains(ann.id)) {
      return null;
    }
    return ann;
  }

  Future<void> dismissAnnouncement(String id) async {
    await _storageService.dismissAnnouncementId(id);
    _dismissedAnnouncementIds = {..._dismissedAnnouncementIds, id};
    notifyListeners();
  }

  Future<void> initialize() async {
    _config = await _configService.loadInitialConfig();
    final loaded = await _storageService.loadTimetable(_config);
    _dismissedAnnouncementIds =
        await _storageService.loadDismissedAnnouncementIds();
    // Ensure existing cached courses also have collision-free distinct colors by name
    _data = loaded.copyWith(
      courses: MergeService.assignDistinctColorsByName(loaded.courses),
    );
    _isReady = true;
    notifyListeners();

    // Non-blocking startup tasks: init widgets/notifications + silent remote config check
    await _widgetService.init();
    await _notificationService.init();
    await _widgetService.syncWidgets(_data, config);
    if (_data.hasAnyCourses &&
        (_data.reminderEnabled || _data.calendarReminderEnabled)) {
      await _notificationService.rescheduleAll(_data, config);
    }

    // Refresh remote config in background (never blocks cold start)
    final updatedConfig = await _configService.refreshRemoteConfig();
    if (updatedConfig != null) {
      _config = updatedConfig;
      notifyListeners();
      await _widgetService.syncWidgets(_data, config);
    }
  }

  Future<String> getParserScript() => _configService.loadParserScript();

  Future<bool> refreshRemoteConfig() async {
    final updated = await _configService.refreshRemoteConfig();
    if (updated == null) return false;
    _config = updated;
    notifyListeners();
    await _syncSideEffects();
    return true;
  }

  Future<SmartMergeResult> applySyncPayload(SyncPayload payload) async {
    final mergeResult = MergeService.smartMerge(
      existing: _data.courses,
      incomingSynced: payload.courses,
      exemptCourseNames: _data.exemptCourseNames,
    );

    // Collect any newly auto-exempted courses from the school system
    final nextExempt = {..._data.exemptCourseNames};
    for (final c in payload.courses) {
      if (c.isHidden) {
        nextExempt.add(c.name);
      }
    }

    _data = _data.copyWith(
      semesterName: payload.semesterName ?? _data.semesterName,
      semesterStartMonday:
          payload.semesterStartMonday ?? _data.semesterStartMonday,
      totalWeeks: payload.totalWeeks ?? _data.totalWeeks,
      lastSyncedAt: DateTime.now(),
      courses: mergeResult.mergedCourses,
      unslottedCourses: payload.unslottedCourses,
      exemptCourseNames: nextExempt.toList()..sort(),
      hasCompletedOnboarding: true,
    );

    await _storageService.saveTimetable(_data);
    notifyListeners();

    if (_data.reminderEnabled) {
      await _notificationService.requestPermission();
    }
    await _syncSideEffects();
    return mergeResult;
  }

  Future<void> upsertCourse(CourseItem course) async {
    final list = [..._data.courses];
    final idx = list.indexWhere((c) => c.id == course.id);
    if (idx >= 0) {
      list[idx] = course;
    } else {
      list.add(course);
    }
    // Keep same course name synchronized to the same color across the week
    final syncedColors = list.map((c) {
      if (c.name.trim() == course.name.trim() && c.id != course.id) {
        return c.copyWith(colorIndex: course.colorIndex);
      }
      return c;
    }).toList();
    _data = _data.copyWith(courses: syncedColors);
    await _storageService.saveTimetable(_data);
    notifyListeners();
    await _syncSideEffects();
  }

  Future<void> hideOrDeleteCourse(CourseItem course) async {
    final list = [..._data.courses];
    if (course.source == CourseSource.manual) {
      list.removeWhere((c) => c.id == course.id);
    } else {
      final idx = list.indexWhere((c) => c.id == course.id);
      if (idx >= 0) {
        list[idx] = list[idx].copyWith(isHidden: true);
      }
    }
    _data = _data.copyWith(courses: list);
    await _storageService.saveTimetable(_data);
    notifyListeners();
    await _syncSideEffects();
  }

  Future<void> exemptCourseByName(String courseName) async {
    final next = {..._data.exemptCourseNames, courseName}.toList()..sort();
    _data = _data.copyWith(exemptCourseNames: next);
    await _storageService.saveTimetable(_data);
    notifyListeners();
    await _syncSideEffects();
  }

  Future<void> unexemptCourseByName(String courseName) async {
    final next = _data.exemptCourseNames
        .where((n) => n != courseName)
        .toList();
    final updatedCourses = _data.courses
        .map((c) => c.name == courseName ? c.copyWith(isHidden: false) : c)
        .toList();
    _data = _data.copyWith(
      exemptCourseNames: next,
      courses: updatedCourses,
    );
    await _storageService.saveTimetable(_data);
    notifyListeners();
    await _syncSideEffects();
  }

  Future<void> restoreHiddenCourses() async {
    final list = _data.courses
        .map((c) => c.isHidden ? c.copyWith(isHidden: false) : c)
        .toList();
    _data = _data.copyWith(courses: list);
    await _storageService.saveTimetable(_data);
    notifyListeners();
    await _syncSideEffects();
  }

  Future<void> completeOnboarding({
    required String campusId,
    required bool reminderEnabled,
    required int reminderMinutesBefore,
  }) async {
    if (reminderEnabled) {
      await _notificationService.requestPermission();
    }
    final campusChanged = _data.campusId != campusId;
    _data = _data.copyWith(
      hasCompletedOnboarding: true,
      campusId: campusId,
      clearCustomBellSchedule: campusChanged,
      reminderEnabled: reminderEnabled,
      reminderMinutesBefore: reminderMinutesBefore,
    );
    await _storageService.saveTimetable(_data);
    notifyListeners();
    if (_data.hasAnyCourses) {
      await _syncSideEffects();
    }
  }

  Future<TestReminderResult> sendTestNotification() =>
      _notificationService.scheduleTestNotification();

  Future<CalendarTestResult> sendCalendarTestNotification() =>
      _notificationService.scheduleCalendarTest();

  Future<CalendarSyncResult> toggleCalendarReminder(bool enabled) async {
    if (enabled) {
      final result = await _notificationService.syncSystemCalendar(
        _data,
        config,
        requestPerm: true,
      );
      if (result.isOk) {
        _data = _data.copyWith(calendarReminderEnabled: true);
        await _storageService.saveTimetable(_data);
        notifyListeners();
      }
      return result;
    } else {
      await _notificationService.clearSystemCalendar();
      _data = _data.copyWith(calendarReminderEnabled: false);
      await _storageService.saveTimetable(_data);
      notifyListeners();
      return const CalendarSyncResult(status: 'OK', syncedCount: 0);
    }
  }

  Future<CalendarSyncResult> syncCalendarNow() =>
      _notificationService.syncSystemCalendar(
        _data,
        config,
        requestPerm: true,
      );

  Future<void> updateReminderSettings({
    bool? enabled,
    int? minutesBefore,
  }) async {
    if (enabled == true) {
      await _notificationService.requestPermission();
    }
    _data = _data.copyWith(
      reminderEnabled: enabled ?? _data.reminderEnabled,
      reminderMinutesBefore: minutesBefore ?? _data.reminderMinutesBefore,
    );
    await _storageService.saveTimetable(_data);
    notifyListeners();
    await _notificationService.rescheduleAll(_data, config);
  }

  Future<void> setCampus(String campusId) async {
    if (_data.campusId == campusId && !_data.hasCustomBellSchedule) return;
    _data = _data.copyWith(
      campusId: campusId,
      clearCustomBellSchedule: true,
    );
    await _storageService.saveTimetable(_data);
    notifyListeners();
    await _syncSideEffects();
  }

  Future<void> setCustomBellSchedule(List<BellPeriod>? customSchedule) async {
    _data = _data.copyWith(
      customBellSchedule: customSchedule,
      clearCustomBellSchedule: customSchedule == null || customSchedule.isEmpty,
    );
    await _storageService.saveTimetable(_data);
    notifyListeners();
    await _syncSideEffects();
  }

  Future<void> setShowNonCurrentWeek(bool value) async {
    _data = _data.copyWith(showNonCurrentWeekInGrid: value);
    await _storageService.saveTimetable(_data);
    notifyListeners();
  }

  Future<void> setSemesterStartMonday(String startMonday) async {
    _data = _data.copyWith(semesterStartMonday: startMonday);
    await _storageService.saveTimetable(_data);
    notifyListeners();
    await _syncSideEffects();
  }

  Future<void> clearAllData() async {
    await _storageService.clearTimetable();
    await _credentialService.clearCredentials();
    _data = TimetableData.empty(_config);
    notifyListeners();
    await _syncSideEffects();
  }

  Future<void> onAppResumed() async {
    if (!_isReady) return;
    await _widgetService.syncWidgets(_data, config);
  }

  Future<void> _syncSideEffects() async {
    final activeConfig = config;
    await _widgetService.syncWidgets(_data, activeConfig);
    await _notificationService.rescheduleAll(_data, activeConfig);
  }
}

class GdbtuKebiaoApp extends StatefulWidget {
  const GdbtuKebiaoApp({super.key});

  @override
  State<GdbtuKebiaoApp> createState() => _GdbtuKebiaoAppState();
}

class _GdbtuKebiaoAppState extends State<GdbtuKebiaoApp>
    with WidgetsBindingObserver {
  final AppController _controller = AppController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.initialize();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _controller.onAppResumed();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GClass 课刻',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.system,
      home: HomeShell(controller: _controller),
    );
  }
}
