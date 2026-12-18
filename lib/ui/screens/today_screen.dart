import 'dart:async';
import 'package:flutter/material.dart';
import '../../models/app_config.dart';
import '../../models/course.dart';
import '../../models/exam_data.dart';
import '../../models/timetable_state.dart';
import '../theme/app_theme.dart';
import '../widgets/rubber_segment.dart';
import '../widgets/tactile_tap.dart';

class TodayScreen extends StatefulWidget {
  final TimetableData data;
  final ExamSnapshot examSnapshot;
  final AppRemoteConfig config;
  final VoidCallback onSyncTap;
  final VoidCallback onAddManualTap;
  final void Function(CourseItem course) onCourseTap;
  final void Function(ExamItem exam)? onExamTap;
  final VoidCallback? onOpenExamOverview;
  final ValueChanged<Color?>? onHeroAccentChanged;

  const TodayScreen({
    super.key,
    required this.data,
    this.examSnapshot = const ExamSnapshot.empty(),
    required this.config,
    required this.onSyncTap,
    required this.onAddManualTap,
    required this.onCourseTap,
    this.onExamTap,
    this.onOpenExamOverview,
    this.onHeroAccentChanged,
  });

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  Timer? _clockTimer;
  DateTime _now = DateTime.now();
  int? _manualDayOffset;
  Color? _lastNotifiedAccent;
  bool _hasNotifiedAccent = false;

  static const _weekdays = ['', '周一', '周二', '周三', '周四', '周五', '周六', '周日'];

  void _syncHeroAccent(Color? accent) {
    final cb = widget.onHeroAccentChanged;
    if (cb == null) return;
    if (_hasNotifiedAccent && accent == _lastNotifiedAccent) return;
    _hasNotifiedAccent = true;
    _lastNotifiedAccent = accent;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) cb(accent);
    });
  }

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  DayScheduleView _resolveView() {
    if (_manualDayOffset == null) {
      final primary = widget.data.resolvePrimaryDay(_now, widget.config);
      if (primary.isTomorrowPreview) return primary;

      // If today has no remaining classes, check if today still has unfinished exams
      // or if tomorrow has upcoming exams to preview.
      final today = DateTime(_now.year, _now.month, _now.day);
      final todayCoursesDone = primary.courses.every((c) {
        final endMin = widget.config.periodOf(c.endPeriod)?.endMinutes ?? 1320;
        return (_now.hour * 60 + _now.minute) >= endMin;
      });
      if (todayCoursesDone) {
        final todayExams = widget.examSnapshot.examsForDate(today);
        final hasRemainingExamToday = todayExams.any((e) {
          final st = e.statusAt(_now);
          return st == ExamStatus.upcoming || st == ExamStatus.ongoing;
        });
        if (hasRemainingExamToday) return primary;

        final tomorrow = today.add(const Duration(days: 1));
        final tomorrowExams = widget.examSnapshot.examsForDate(tomorrow);
        if (tomorrowExams.isNotEmpty) {
          return DayScheduleView(
            date: tomorrow,
            weekNumber: widget.data.weekNumberForDate(tomorrow),
            isTomorrowPreview: true,
            courses: widget.data.coursesForDate(tomorrow),
          );
        }
      }
      return primary;
    }
    final base = DateTime(_now.year, _now.month, _now.day)
        .add(Duration(days: _manualDayOffset!));
    return DayScheduleView(
      date: base,
      weekNumber: widget.data.weekNumberForDate(base),
      isTomorrowPreview: _manualDayOffset == 1,
      courses: widget.data.coursesForDate(base),
    );
  }

  String _formatCountdown(int diffMinutes) {
    if (diffMinutes <= 0) return '即将开始';
    final h = diffMinutes ~/ 60;
    final m = diffMinutes % 60;
    if (h == 0) return '$m 分钟后';
    if (m == 0) return '$h 小时后';
    return '$h 小时 $m 分钟后';
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.data.hasAnyCourses) {
      _syncHeroAccent(null);
      return _buildEmptyOnboarding(context);
    }

    final view = _resolveView();
    final dayExams = widget.examSnapshot.examsForDate(view.date);
    final upcomingExams = widget.examSnapshot.upcomingAndOngoingAt(_now);
    final scheme = Theme.of(context).colorScheme;
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final nowMin = _now.hour * 60 + _now.minute;
    final showingTomorrow = view.isTomorrowPreview;
    final dow = _weekdays[view.date.weekday];
    final weekLabel =
        view.weekNumber >= 1 && view.weekNumber <= widget.data.totalWeeks
            ? '第 ${view.weekNumber} 周'
            : (view.weekNumber < 1 ? '未开学' : '已结课');

    return ListView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 96),
      children: [
        // Top header matching V1 layout + Today/Tomorrow SegmentedButton
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    showingTomorrow ? '明日课表预告' : '今日课程',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$weekLabel · $dow · ${view.date.month}月${view.date.day}日',
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            RubberSegment<int>(
              items: const [
                RubberSegmentItem(value: 0, label: '今天'),
                RubberSegmentItem(value: 1, label: '明天'),
              ],
              value: showingTomorrow ? 1 : 0,
              height: 36,
              fontSize: 13,
              radius: 11,
              inset: 3,
              onChanged: (val) => setState(() => _manualDayOffset = val),
            ),
          ],
        ),
        const SizedBox(height: 16),

        AnimatedSwitcher(
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: Offset(showingTomorrow ? 0.04 : -0.04, 0),
                end: Offset.zero,
              ).animate(anim),
              child: child,
            ),
          ),
            child: Column(
            key: ValueKey(
              '${view.date.toIso8601String()}_${view.courses.length}_${dayExams.length}',
            ),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeroCard(context, view, dayExams, nowMin),
              const SizedBox(height: 18),
              if (dayExams.isNotEmpty) ...[
                Row(
                  children: [
                    Text(
                      showingTomorrow
                          ? '明天共 ${dayExams.length} 场考试'
                          : '今天共 ${dayExams.length} 场考试',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFD97706),
                      ),
                    ),
                    const Spacer(),
                    if (widget.onOpenExamOverview != null)
                      GestureDetector(
                        onTap: widget.onOpenExamOverview,
                        child: Text(
                          '全部考表 ›',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: scheme.primary,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                ...dayExams.map(
                  (ex) => _buildExamTimelineCard(
                    context,
                    ex,
                    isTomorrow: showingTomorrow,
                  ),
                ),
                if (view.courses.isNotEmpty) const SizedBox(height: 10),
              ],
              if (view.courses.isNotEmpty) ...[
                Row(
                  children: [
                    Text(
                      showingTomorrow
                          ? '明天共 ${view.courses.length} 门课'
                          : '今天共 ${view.courses.length} 门课',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const Spacer(),
                    if (widget.data.lastSyncedAt != null)
                      Text(
                        '离线已缓存',
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                ...List.generate(
                  view.courses.length,
                  (idx) => _buildTimelineCard(
                    context,
                    view.courses[idx],
                    index: idx,
                    isTomorrow: showingTomorrow,
                    nowMin: nowMin,
                    reduceMotion: reduceMotion,
                  ),
                ),
              ],
            ],
          ),
        ),

        if (upcomingExams.isNotEmpty && dayExams.isEmpty) ...[
          const SizedBox(height: 14),
          _buildUpcomingExamBanner(context, upcomingExams),
        ] else if (widget.onOpenExamOverview != null && dayExams.isEmpty) ...[
          const SizedBox(height: 14),
          _buildExamEntryTile(context),
        ],

        if (widget.data.unslottedCourses.isNotEmpty) ...[
          const SizedBox(height: 14),
          _buildUnslottedSection(context),
        ],
      ],
    );
  }

  Widget _buildHeroCard(
    BuildContext context,
    DayScheduleView view,
    List<ExamItem> dayExams,
    int nowMin,
  ) {
    final scheme = Theme.of(context).colorScheme;

    // Check whether an exam on this day should take the Hero focus
    ExamItem? focusExam;
    var examOngoing = false;
    for (final ex in dayExams) {
      final st = ex.statusAt(_now);
      if (st == ExamStatus.ongoing) {
        focusExam = ex;
        examOngoing = true;
        break;
      }
      if (st == ExamStatus.upcoming && focusExam == null) {
        focusExam = ex;
      }
    }

    CourseItem? focusCourse;
    var courseOngoing = false;
    if (view.courses.isNotEmpty) {
      if (view.isTomorrowPreview) {
        focusCourse = view.courses.first;
      } else {
        for (final c in view.courses) {
          final sMin = widget.config.periodOf(c.startPeriod)?.startMinutes ?? 480;
          final eMin = widget.config.periodOf(c.endPeriod)?.endMinutes ?? 580;
          if (nowMin >= sMin && nowMin < eMin) {
            focusCourse = c;
            courseOngoing = true;
            break;
          }
          if (nowMin < sMin) {
            focusCourse = c;
            break;
          }
        }
      }
    }

    final shouldShowExamHero = focusExam != null &&
        (examOngoing ||
            focusCourse == null ||
            (!courseOngoing &&
                (focusExam.startMinutes ?? 1440) <=
                    (widget.config
                            .periodOf(focusCourse.startPeriod)
                            ?.startMinutes ??
                        1440)));

    if (shouldShowExamHero) {
      return _buildExamHeroCard(
        context,
        focusExam,
        isTomorrow: view.isTomorrowPreview,
        isOngoing: examOngoing,
        nowMin: nowMin,
      );
    }

    if (view.courses.isEmpty && dayExams.isEmpty) {
      _syncHeroAccent(null);
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              scheme.primaryContainer,
              scheme.secondaryContainer.withValues(alpha: 0.75),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: scheme.surface.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                Icons.wb_sunny_outlined,
                color: scheme.primary,
                size: 26,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    view.isTomorrowPreview ? '明天也没有排课' : '今天没有排课',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: scheme.onPrimaryContainer,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '好好安排自习、实训或休息时间吧',
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onPrimaryContainer.withValues(alpha: 0.8),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    var isOngoing = courseOngoing;
    final allFinishedToday = !view.isTomorrowPreview &&
        view.courses.isNotEmpty &&
        focusCourse == null;

    if (allFinishedToday) {
      final allExamsFinished = dayExams.isEmpty ||
          dayExams.every((e) => e.statusAt(_now) == ExamStatus.finished);
      if (!allExamsFinished && dayExams.isNotEmpty) {
        return _buildExamHeroCard(
          context,
          dayExams.first,
          isTomorrow: view.isTomorrowPreview,
          isOngoing: false,
          nowMin: nowMin,
        );
      }
      _syncHeroAccent(null);
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          children: [
            Icon(
              Icons.check_circle_outline_rounded,
              color: scheme.primary,
              size: 30,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    dayExams.isNotEmpty ? '今日课程与考试已全部结束' : '今日课程已全部结束',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  const Text(
                    '右上角可切到「明天」提前查看明日安排',
                    style: TextStyle(fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (focusCourse == null) {
      _syncHeroAccent(null);
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          children: [
            Icon(
              Icons.check_circle_outline_rounded,
              color: scheme.primary,
              size: 30,
            ),
            const SizedBox(width: 14),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '今日考试已结束',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  SizedBox(height: 3),
                  Text(
                    '祝你顺利通过，可点下方查看全部考表',
                    style: TextStyle(fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final c = focusCourse;
    final startBell = widget.config.periodOf(c.startPeriod);
    final endBell = widget.config.periodOf(c.endPeriod);
    final sMin = startBell?.startMinutes ?? 480;
    final eMin = endBell?.endMinutes ?? 580;

    final badgeText = view.isTomorrowPreview
        ? '明日第一节 · ${startBell?.start ?? ''}'
        : isOngoing
            ? '正在上课 · 还剩 ${eMin - nowMin} 分钟下课'
            : '下一节课 · ${_formatCountdown(sMin - nowMin)}';

    final periodLabel = c.startPeriod == c.endPeriod
        ? '第${c.startPeriod}节'
        : '${c.startPeriod}-${c.endPeriod}节';

    final progress = isOngoing && eMin > sMin
        ? ((nowMin - sMin) / (eMin - sMin)).clamp(0.0, 1.0)
        : null;

    final palette = CoursePalette.of(c.colorIndex);
    _syncHeroAccent(palette.accent);
    final hsl = HSLColor.fromColor(palette.accent);
    final deepStart = hsl
        .withLightness((hsl.lightness * 0.42).clamp(0.14, 0.28))
        .withSaturation((hsl.saturation * 0.85).clamp(0.35, 0.85))
        .toColor();
    final midTone = hsl
        .withLightness((hsl.lightness * 0.74).clamp(0.28, 0.46))
        .toColor();
    final brightEnd = hsl
        .withHue((hsl.hue + 14) % 360)
        .withLightness((hsl.lightness * 0.96).clamp(0.42, 0.56))
        .toColor();

    return TactileTap(
      onTap: () => widget.onCourseTap(c),
      pressedScale: 0.982,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 360),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [deepStart, midTone, brightEnd],
            stops: const [0.0, 0.52, 1.0],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.14),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: palette.accent.withValues(alpha: 0.28),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                badgeText,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              c.name,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w800,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(
                  Icons.location_on_rounded,
                  size: 16,
                  color: Colors.white70,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    c.location.isEmpty ? '教室待定' : c.location,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                const Icon(
                  Icons.schedule_rounded,
                  size: 15,
                  color: Colors.white70,
                ),
                const SizedBox(width: 5),
                Text(
                  '${widget.config.timeRangeLabel(c.startPeriod, c.endPeriod)} · $periodLabel',
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
                if (c.teacher.isNotEmpty) ...[
                  const SizedBox(width: 10),
                  Text(
                    c.teacher,
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ],
              ],
            ),
            if (progress != null) ...[
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: progress),
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.easeOutCubic,
                  builder: (_, val, __) => LinearProgressIndicator(
                    value: val,
                    minHeight: 5,
                    backgroundColor: Colors.white24,
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// V1 card layout (left time + colored pill + distinct vertical accent bar per course name)
  Widget _buildTimelineCard(
    BuildContext context,
    CourseItem course, {
    required int index,
    required bool isTomorrow,
    required int nowMin,
    required bool reduceMotion,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final palette = CoursePalette.of(course.colorIndex);
    final startBell = widget.config.periodOf(course.startPeriod);
    final endBell = widget.config.periodOf(course.endPeriod);
    final sMin = startBell?.startMinutes ?? 480;
    final eMin = endBell?.endMinutes ?? 580;

    final isPast = !isTomorrow && nowMin >= eMin;
    final isOngoing = !isTomorrow && nowMin >= sMin && nowMin < eMin;

    final periodLabel = course.startPeriod == course.endPeriod
        ? '第${course.startPeriod}节'
        : '${course.startPeriod}-${course.endPeriod}节';

    final card = Opacity(
      opacity: isPast ? 0.52 : 1.0,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TactileTap(
          pressedScale: 0.978,
          onTap: () => widget.onCourseTap(course),
          child: Container(
            decoration: BoxDecoration(
              color: Theme.of(context).cardTheme.color,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isOngoing
                    ? palette.accent
                    : (isDark
                        ? palette.accent.withValues(alpha: 0.22)
                        : palette.accent.withValues(alpha: 0.16)),
                width: isOngoing ? 1.6 : 1,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 54,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          startBell?.start ?? '--:--',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          endBell?.end ?? '--:--',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: isDark ? palette.bgDark : palette.bgLight,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            periodLabel,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: isDark ? palette.fgDark : palette.fgLight,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: 4,
                    height: 58,
                    margin: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: palette.accent,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                course.name,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (course.source == CourseSource.manual)
                              _badge(
                                '手动',
                                scheme.tertiaryContainer,
                                scheme.onTertiaryContainer,
                              )
                            else if (course.isRetake)
                              _badge(
                                '重修',
                                isDark ? palette.bgDark : palette.bgLight,
                                isDark ? palette.fgDark : palette.fgLight,
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Icon(
                              Icons.location_on_outlined,
                              size: 14,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                course.location.isEmpty
                                    ? '地点待定'
                                    : course.location,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: scheme.onSurfaceVariant,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        if (course.teacher.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            course.teacher,
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant
                                  .withValues(alpha: 0.85),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return RepaintBoundary(child: card);
  }

  Widget _buildExamHeroCard(
    BuildContext context,
    ExamItem exam, {
    required bool isTomorrow,
    required bool isOngoing,
    required int nowMin,
  }) {
    const amberAccent = Color(0xFFF59E0B);
    _syncHeroAccent(amberAccent);

    final sMin = exam.startMinutes;
    final eMin = exam.endMinutes;
    final badgeText = isTomorrow
        ? '明日考试 · ${exam.startTime}'
        : isOngoing
            ? '正在考试${eMin != null ? ' · 还剩 ${eMin - nowMin} 分钟结束' : ''}'
            : '下一场考试 · ${sMin != null ? _formatCountdown(sMin - nowMin) : exam.countdownLabelAt(_now)}';

    final progress = isOngoing && sMin != null && eMin != null && eMin > sMin
        ? ((nowMin - sMin) / (eMin - sMin)).clamp(0.0, 1.0)
        : null;

    return TactileTap(
      onTap: () => widget.onExamTap?.call(exam),
      pressedScale: 0.982,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 360),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [
              Color(0xFF6B3C09),
              Color(0xFFB45309),
              Color(0xFFD97706),
            ],
            stops: [0.0, 0.52, 1.0],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.16),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: amberAccent.withValues(alpha: 0.28),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badgeText,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const Spacer(),
                if (exam.seatNo.isNotEmpty)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '座位 ${exam.seatNo}',
                      style: const TextStyle(
                        color: Color(0xFF92400E),
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              exam.courseName,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w800,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(
                  Icons.location_on_rounded,
                  size: 16,
                  color: Colors.white70,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    exam.location.isEmpty ? '考场待定' : exam.location,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                const Icon(
                  Icons.schedule_rounded,
                  size: 15,
                  color: Colors.white70,
                ),
                const SizedBox(width: 5),
                Text(
                  '${exam.timeRangeText} · ${exam.roundBadgeText}',
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
              ],
            ),
            if (progress != null) ...[
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: progress),
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.easeOutCubic,
                  builder: (_, val, __) => LinearProgressIndicator(
                    value: val,
                    minHeight: 5,
                    backgroundColor: Colors.white24,
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildExamTimelineCard(
    BuildContext context,
    ExamItem exam, {
    required bool isTomorrow,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    const amber = Color(0xFFF59E0B);
    final status = exam.statusAt(_now);
    final isPast = !isTomorrow && status == ExamStatus.finished;
    final isOngoing = !isTomorrow && status == ExamStatus.ongoing;

    return Opacity(
      opacity: isPast ? 0.56 : 1.0,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TactileTap(
          pressedScale: 0.978,
          onTap: () => widget.onExamTap?.call(exam),
          child: Container(
            decoration: BoxDecoration(
              color: Theme.of(context).cardTheme.color,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isOngoing
                    ? amber
                    : amber.withValues(alpha: isDark ? 0.35 : 0.32),
                width: isOngoing ? 1.6 : 1.1,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 54,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          exam.startTime.isNotEmpty ? exam.startTime : '--:--',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          exam.endTime.isNotEmpty ? exam.endTime : '--:--',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF3D2A12)
                                : const Color(0xFFFFF1DC),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '考试',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: isDark
                                  ? const Color(0xFFFFDFB0)
                                  : const Color(0xFF8A4B08),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: 4,
                    height: 58,
                    margin: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: amber,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                exam.courseName,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (exam.seatNo.isNotEmpty)
                              _badge(
                                '座位 ${exam.seatNo}',
                                scheme.primaryContainer,
                                scheme.onPrimaryContainer,
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Icon(
                              Icons.location_on_outlined,
                              size: 14,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                exam.location.isEmpty ? '考场待定' : exam.location,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: scheme.onSurfaceVariant,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          exam.roundBadgeText,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant
                                .withValues(alpha: 0.85),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildUpcomingExamBanner(
    BuildContext context,
    List<ExamItem> upcomingExams,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const amber = Color(0xFFF59E0B);
    final nearest = upcomingExams.first;

    return TactileTap(
      pressedScale: 0.985,
      onTap: () => widget.onOpenExamOverview?.call(),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Theme.of(context).cardTheme.color,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: amber.withValues(alpha: isDark ? 0.35 : 0.36),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: amber.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.assignment_outlined,
                color: amber,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '近期考试 · ${nearest.countdownLabelAt(_now)}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: isDark
                              ? const Color(0xFFFBBF24)
                              : const Color(0xFFB45309),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '共 ${upcomingExams.length} 场',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${nearest.courseName}${nearest.seatNo.isNotEmpty ? ' · 座位 ${nearest.seatNo}' : ''}',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (nearest.shortLocation.isNotEmpty)
                    Text(
                      '${nearest.date} ${nearest.timeRangeText} · ${nearest.shortLocation}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: scheme.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded),
          ],
        ),
      ),
    );
  }

  Widget _buildExamEntryTile(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasSynced = widget.examSnapshot.hasSyncedOnce;
    final total = widget.examSnapshot.exams.length;

    return Card(
      child: ListTile(
        leading: Icon(
          Icons.assignment_outlined,
          color: scheme.primary,
        ),
        title: const Text(
          '考试安排',
          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          hasSynced
              ? (total > 0
                  ? '暂无近期未考科目，可查看往期 $total 场考试记录'
                  : '本学期暂未公布考表，点此可刷新或查历史记录')
              : '点此一键查询各学期考试时间、考场与座位号',
          style: const TextStyle(fontSize: 12.5),
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: widget.onOpenExamOverview,
      ),
    );
  }

  Widget _badge(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 10, color: fg, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _buildUnslottedSection(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: ExpansionTile(
        shape: const Border(),
        title: Text(
          '无固定时间 / 网课（${widget.data.unslottedCourses.length}）',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: widget.data.unslottedCourses.map((u) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        u.name,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (u.timeLocation.isNotEmpty)
                        Text(
                          u.timeLocation,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                if (u.credits.isNotEmpty)
                  Text(
                    '${u.credits}学分',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildEmptyOnboarding(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Icon(
                Icons.calendar_today_rounded,
                size: 36,
                color: scheme.primary,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              '一秒打开今日课表',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            const SizedBox(height: 10),
            Text(
              '首次登录学校统一身份认证即可自动同步整学期课表与校历。\n所有数据只保存在本机，不上传账号密码，之后离线秒开。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                height: 1.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 26),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: widget.onSyncTap,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 15),
                ),
                icon: const Icon(Icons.login_rounded),
                label: const Text('一键登录并同步教务课表'),
              ),
            ),
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: widget.onAddManualTap,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('先手动添加课程'),
            ),
          ],
        ),
      ),
    );
  }
}
