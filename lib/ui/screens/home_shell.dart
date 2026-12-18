import 'package:flutter/material.dart';
import '../../app.dart';
import '../../models/app_config.dart';
import '../../models/course.dart';
import '../../models/exam_data.dart';
import '../widgets/aurora_background.dart';
import '../widgets/course_detail_sheet.dart';
import '../widgets/course_editor_sheet.dart';
import '../widgets/course_fly_overlay.dart';
import '../widgets/exam_sheets.dart';
import 'onboarding_screen.dart';
import 'settings_screen.dart';
import 'today_screen.dart';
import 'week_screen.dart';
import 'webview_sync_screen.dart';

class HomeShell extends StatefulWidget {
  final AppController controller;

  const HomeShell({super.key, required this.controller});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tabIndex = 0; // 0 = 今日 (Default Home), 1 = 周课表
  final GlobalKey<WeekScreenState> _weekKey = GlobalKey<WeekScreenState>();
  String? _flyingCourseId;
  Color? _heroAccentColor;

  static const _defaultAuroraStops = [
    Color(0xFF10B981),
    Color(0xFF3B82F6),
    Color(0xFF8B5CF6),
  ];

  Future<void> _openSyncWithOnboarding({bool forceModal = false}) async {
    final data = widget.controller.data;
    if (!data.hasAnyCourses || forceModal) {
      final result = await showSyncOnboardingModal(
        context,
        initialCampusId: data.campusId,
        initialReminderEnabled: data.reminderEnabled,
        initialReminderMinutes: data.reminderMinutesBefore,
      );
      if (result == null || !mounted) return;
      await widget.controller.completeOnboarding(
        campusId: result.campusId,
        reminderEnabled: result.reminderEnabled,
        reminderMinutesBefore: result.reminderMinutesBefore,
      );
      if (!mounted || !result.startSyncImmediately) return;
    }
    await _openSync(
      isRefresh: widget.controller.data.hasAnyCourses,
      syncMode: SyncMode.timetableOnly,
    );
  }

  Future<void> _openSync({
    required bool isRefresh,
    SyncMode syncMode = SyncMode.timetableOnly,
  }) async {
    final parserScript = await widget.controller.getParserScript();
    if (!mounted) return;

    final payload = await Navigator.of(context).push<SyncPayload>(
      MaterialPageRoute(
        builder: (_) => WebViewSyncScreen(
          config: widget.controller.config,
          parserScript: parserScript,
          isRefreshMode: isRefresh,
          syncMode: syncMode,
        ),
      ),
    );

    if (payload == null || !mounted) return;
    final mergeResult = await widget.controller.applySyncPayload(payload);
    if (!mounted) return;

    final parts = <String>[];
    if (mergeResult != null) {
      parts.add('同步完成：${mergeResult.syncedCount} 条排课');
      if (mergeResult.preservedManualCount > 0) {
        parts.add('已保留 ${mergeResult.preservedManualCount} 门手动课');
      }
      if (mergeResult.preservedEditedCount > 0) {
        parts.add('保留 ${mergeResult.preservedEditedCount} 处微调');
      }
      if (payload.hasExamPayload) {
        parts.add('${payload.exams?.length ?? 0} 场考试');
      }
    } else if (payload.hasExamPayload) {
      parts.add('考试安排已更新：共 ${payload.exams?.length ?? 0} 场');
    }

    if (parts.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(parts.join('，'))),
      );
    }

    if (mergeResult != null && mergeResult.conflicts.isNotEmpty) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('检测到时间冲突提醒'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('已保留你手动添加的课程，以下课程与教务同步课存在时段重叠：'),
              const SizedBox(height: 10),
              ...mergeResult.conflicts.take(4).map(
                    (c) => Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        '• 「${c.manualCourse.name}」与「${c.syncedCourse.name}」（第 ${c.overlappingWeeks.join(",")} 周）',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _openAddCourse() async {
    final screenSize = MediaQuery.of(context).size;
    final created = await showModalBottomSheet<CourseItem>(
      context: context,
      isScrollControlled: true,
      builder: (_) => CourseEditorSheet(
        defaultDayOfWeek: DateTime.now().weekday,
        totalWeeks: widget.controller.data.totalWeeks,
      ),
    );
    if (created == null || !mounted) return;

    // 1. Hide target cell while bubble is in flight & switch to Week Grid
    setState(() {
      _flyingCourseId = created.id;
      _tabIndex = 1;
    });
    await widget.controller.upsertCourse(created);

    // 2. Wait briefly for WeekScreen to mount, jump to course's week & scroll slot into view
    await Future<void>.delayed(const Duration(milliseconds: 90));
    if (!mounted) return;
    await _weekKey.currentState?.focusWeekForCourse(created);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    if (!mounted) return;

    final targetRect = _weekKey.currentState?.rectForCourseSlot(created);
    if (targetRect != null) {
      final startRect = Rect.fromLTWH(
        16,
        screenSize.height * 0.44,
        screenSize.width - 32,
        screenSize.height * 0.44,
      );
      await playCourseFlyToGridAnimation(
        context: context,
        course: created,
        startRect: startRect,
        targetRect: targetRect,
      );
    }

    if (!mounted) return;
    setState(() => _flyingCourseId = null);
    _weekKey.currentState?.triggerLandPulse(created.id);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已添加课程「${created.name}」')),
    );
  }

  void _openCourseDetail(CourseItem course) {
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => CourseDetailSheet(
        course: course,
        config: widget.controller.config,
        onEdit: () async {
          final edited = await showModalBottomSheet<CourseItem>(
            context: context,
            isScrollControlled: true,
            builder: (_) => CourseEditorSheet(
              existing: course,
              totalWeeks: widget.controller.data.totalWeeks,
            ),
          );
          if (edited != null) {
            await widget.controller.upsertCourse(edited);
          }
        },
        onExemptWholeCourse: () async {
          await widget.controller.exemptCourseByName(course.name);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('已将「${course.name}」设为免听，全周隐藏且刷新后保持生效'),
              ),
            );
          }
        },
        onHideOrDelete: () async {
          await widget.controller.hideOrDeleteCourse(course);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  course.source == CourseSource.manual
                      ? '已删除「${course.name}」'
                      : '已隐藏「${course.name}」（可在设置中恢复）',
                ),
              ),
            );
          }
        },
      ),
    );
  }

  void _jumpToExamWeek(int week) {
    setState(() => _tabIndex = 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _weekKey.currentState?.jumpToWeek(week);
      }
    });
  }

  void _openExamDetail(ExamItem exam) {
    final d = exam.dateOnly;
    final weekInTerm =
        d != null ? widget.controller.data.weekNumberForDate(d) : null;
    final canJump = weekInTerm != null &&
        weekInTerm >= 1 &&
        weekInTerm <= widget.controller.data.totalWeeks;
    showExamDetailSheet(
      context,
      exam,
      onJumpToWeek: canJump ? () => _jumpToExamWeek(weekInTerm) : null,
    );
  }

  void _openExamOverview() {
    showExamOverviewSheet(
      context,
      snapshot: widget.controller.examSnapshot,
      timetable: widget.controller.data,
      onSyncExamsTap: () => _openSync(
        isRefresh: widget.controller.data.hasAnyCourses,
        syncMode: SyncMode.examOnly,
      ),
      onJumpToWeek: _jumpToExamWeek,
    );
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ListenableBuilder(
          listenable: widget.controller,
          builder: (_, __) => SettingsScreen(
            data: widget.controller.data,
            examSnapshot: widget.controller.examSnapshot,
            config: widget.controller.config,
            onReminderToggled: (v) =>
                widget.controller.updateReminderSettings(enabled: v),
            onCalendarReminderToggled: (v) =>
                widget.controller.toggleCalendarReminder(v),
            onReminderMinutesChanged: (m) =>
                widget.controller.updateReminderSettings(minutesBefore: m),
            onSendTestReminder: () => widget.controller.sendTestNotification(),
            onSendCalendarTestReminder: () =>
                widget.controller.sendCalendarTestNotification(),
            onShowNonCurrentWeekChanged: (v) =>
                widget.controller.setShowNonCurrentWeek(v),
            onStartMondayChanged: (d) =>
                widget.controller.setSemesterStartMonday(d),
            onCampusChanged: (campusId) async {
              await widget.controller.setCampus(campusId);
              if (mounted) {
                final name = AppRemoteConfig.campusDisplayName(campusId);
                final firstStart =
                    widget.controller.config.periodOf(1)?.start ?? '08:00';
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('已切换为$name作息（$firstStart 上课），并同步更新提醒与小组件'),
                  ),
                );
              }
            },
            onCustomBellScheduleChanged: (custom) async {
              await widget.controller.setCustomBellSchedule(custom);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      custom == null
                          ? '已恢复${AppRemoteConfig.campusDisplayName(widget.controller.data.campusId)}默认作息并同步提醒'
                          : '已保存自定义作息时间表，并同步更新提醒与小组件',
                    ),
                  ),
                );
              }
            },
            onUnexemptCourse: (name) async {
              await widget.controller.unexemptCourseByName(name);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('已恢复「$name」显示')),
                );
              }
            },
            onRestoreHiddenCourses: () async {
              await widget.controller.restoreHiddenCourses();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('已恢复所有隐藏的教务课程')),
                );
              }
            },
            onCheckRemoteConfig: () async {
              final updated = await widget.controller.refreshRemoteConfig();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      updated
                          ? '已更新到最新规则版本 ${widget.controller.config.configVersion}'
                          : '当前已是最新规则或网络不可用',
                    ),
                  ),
                );
              }
            },
            onResync: () =>
                _openSync(isRefresh: true, syncMode: SyncMode.timetableOnly),
            onSyncExams: () =>
                _openSync(isRefresh: true, syncMode: SyncMode.examOnly),
            onOpenExamOverview: _openExamOverview,
            onInjectDebugMockExams: () async {
              await widget.controller.injectDebugMockExams();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('已载入 3 场模拟考试（今天 / 明天 / 3天后），可返回今日与周课表查看'),
                  ),
                );
              }
            },
            onReplayOnboarding: () => _openSyncWithOnboarding(forceModal: true),
            onClearData: () => widget.controller.clearAllData(),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        if (!widget.controller.isReady) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final data = widget.controller.data;
        final config = widget.controller.config;
        final isDark = Theme.of(context).brightness == Brightness.dark;

        return Stack(
          children: [
            Positioned.fill(
              child: ColoredBox(
                color: Theme.of(context).scaffoldBackgroundColor,
              ),
            ),
            Positioned.fill(
              child: AuroraBackground(
                colorStops: _heroAccentColor != null
                    ? AuroraBackground.paletteFromAccent(_heroAccentColor!)
                    : _defaultAuroraStops,
                amplitude: 1.0,
                blend: 0.5,
                heightFraction: 0.45,
                speed: 1.0,
                glow: 0.6,
                opacity: isDark ? 0.90 : 0.72,
                lightMode: !isDark,
              ),
            ),
            Scaffold(
              backgroundColor: Colors.transparent,
              appBar: AppBar(
                title: Text(
                  config.shortName,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                  ),
                ),
                actions: [
                  IconButton(
                    tooltip: '刷新课表',
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: () => _openSyncWithOnboarding(),
                  ),
                  IconButton(
                    tooltip: '手动加课',
                    icon: const Icon(Icons.add_rounded),
                    onPressed: _openAddCourse,
                  ),
                  IconButton(
                    tooltip: '设置',
                    icon: const Icon(Icons.tune_rounded),
                    onPressed: _openSettings,
                  ),
                ],
              ),
              body: IndexedStack(
                index: _tabIndex,
                children: [
                  RepaintBoundary(
                    child: TodayScreen(
                      key: const ValueKey('tab_today'),
                      data: data,
                      examSnapshot: widget.controller.examSnapshot,
                      config: config,
                      onSyncTap: () => _openSyncWithOnboarding(),
                      onAddManualTap: _openAddCourse,
                      onCourseTap: _openCourseDetail,
                      onExamTap: _openExamDetail,
                      onOpenExamOverview: _openExamOverview,
                      onHeroAccentChanged: (accent) {
                        if (_heroAccentColor != accent) {
                          setState(() => _heroAccentColor = accent);
                        }
                      },
                    ),
                  ),
                  RepaintBoundary(
                    child: WeekScreen(
                      key: _weekKey,
                      data: data,
                      examSnapshot: widget.controller.examSnapshot,
                      config: config,
                      announcement: widget.controller.activeAnnouncement,
                      onDismissAnnouncement:
                          widget.controller.dismissAnnouncement,
                      onCourseTap: _openCourseDetail,
                      onExamTap: _openExamDetail,
                      onOpenExamOverview: _openExamOverview,
                      onSyncTap: () => _openSyncWithOnboarding(),
                      hiddenFlyingCourseId: _flyingCourseId,
                    ),
                  ),
                ],
              ),
              bottomNavigationBar: NavigationBar(
                selectedIndex: _tabIndex,
                onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.today_outlined),
                    selectedIcon: Icon(Icons.today_rounded),
                    label: '今日',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.calendar_view_week_outlined),
                    selectedIcon: Icon(Icons.calendar_view_week_rounded),
                    label: '周课表',
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
