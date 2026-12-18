import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/app_config.dart';
import '../../models/course.dart';
import '../../models/exam_data.dart';
import '../../models/timetable_state.dart';
import '../theme/app_theme.dart';
import '../widgets/announcement_banner.dart';
import '../widgets/tactile_tap.dart';

class WeekScreen extends StatefulWidget {
  final TimetableData data;
  final ExamSnapshot examSnapshot;
  final AppRemoteConfig config;
  final void Function(CourseItem course) onCourseTap;
  final void Function(ExamItem exam)? onExamTap;
  final VoidCallback? onOpenExamOverview;
  final VoidCallback onSyncTap;
  final String? hiddenFlyingCourseId;
  final AnnouncementConfig? announcement;
  final ValueChanged<String>? onDismissAnnouncement;

  const WeekScreen({
    super.key,
    required this.data,
    this.examSnapshot = const ExamSnapshot.empty(),
    required this.config,
    required this.onCourseTap,
    this.onExamTap,
    this.onOpenExamOverview,
    required this.onSyncTap,
    this.hiddenFlyingCourseId,
    this.announcement,
    this.onDismissAnnouncement,
  });

  @override
  State<WeekScreen> createState() => WeekScreenState();
}

class WeekScreenState extends State<WeekScreen> {
  late PageController _pageController;
  final ScrollController _gridScrollController = ScrollController();
  final GlobalKey _gridCanvasKey = GlobalKey();
  late int _selectedWeek;
  int _renderedDayCount = 5;
  String? _pulsingCourseId;

  static const double _rowHeight = 60.0;
  static const double _timeColWidth = 38.0;
  static const _weekdays = ['', '一', '二', '三', '四', '五', '六', '日'];

  int get _currentRealWeek => widget.data.clampedWeekForDate(DateTime.now());

  @override
  void initState() {
    super.initState();
    _selectedWeek = _currentRealWeek;
    _pageController = PageController(initialPage: _selectedWeek - 1);
  }

  @override
  void dispose() {
    _pageController.dispose();
    _gridScrollController.dispose();
    super.dispose();
  }

  /// Jumps the week grid to a week containing [course] and scrolls vertically
  /// so the course's target slot is comfortably visible in viewport.
  Future<void> focusWeekForCourse(CourseItem course) async {
    final targetWeek = course.weeks.contains(_selectedWeek)
        ? _selectedWeek
        : (course.weeks.contains(_currentRealWeek)
            ? _currentRealWeek
            : (course.weeks.isNotEmpty ? course.weeks.first : _currentRealWeek));
    final clamped = targetWeek.clamp(1, widget.data.totalWeeks);
    if (_selectedWeek != clamped) {
      setState(() => _selectedWeek = clamped);
      if (_pageController.hasClients) {
        _pageController.jumpToPage(clamped - 1);
      }
    }
    if (_gridScrollController.hasClients) {
      final desiredTop = ((course.startPeriod - 2).clamp(0, 9)) * _rowHeight;
      final maxExtent = _gridScrollController.position.maxScrollExtent;
      await _gridScrollController.animateTo(
        desiredTop.clamp(0.0, maxExtent),
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// Computes exact global screen Rect for [course]'s target cell in the grid.
  Rect? rectForCourseSlot(CourseItem course) {
    final box =
        _gridCanvasKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    final origin = box.localToGlobal(Offset.zero);
    final dayCount =
        course.dayOfWeek >= 6 ? 7 : (_renderedDayCount < 5 ? 5 : _renderedDayCount);
    final colWidth = box.size.width / dayCount;
    final left = origin.dx + (course.dayOfWeek - 1) * colWidth + 2.5;
    final top = origin.dy + (course.startPeriod - 1) * _rowHeight + 3;
    final span = (course.endPeriod - course.startPeriod + 1).clamp(1, 11);
    final height = span * _rowHeight - 6;
    final width = colWidth - 5;
    return Rect.fromLTWH(left, top, width, height);
  }

  void triggerLandPulse(String courseId) {
    if (!mounted) return;
    setState(() => _pulsingCourseId = courseId);
    Future<void>.delayed(const Duration(milliseconds: 520), () {
      if (mounted && _pulsingCourseId == courseId) {
        setState(() => _pulsingCourseId = null);
      }
    });
  }

  void jumpToWeek(int week) => _jumpToWeek(week);

  void _jumpToWeek(int week) {
    final target = week.clamp(1, widget.data.totalWeeks);
    HapticFeedback.selectionClick();
    setState(() => _selectedWeek = target);
    _pageController.animateToPage(
      target - 1,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  void _showWeekPicker() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '切换教学周',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: List.generate(widget.data.totalWeeks, (i) {
                    final wk = i + 1;
                    final isSelected = wk == _selectedWeek;
                    final isCurrent = wk == _currentRealWeek;
                    return ChoiceChip(
                      label: Text(isCurrent ? '第$wk周(本周)' : '第$wk周'),
                      selected: isSelected,
                      onSelected: (_) {
                        Navigator.of(ctx).pop();
                        _jumpToWeek(wk);
                      },
                    );
                  }),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showOverlapChooser(List<CourseItem> group) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '该时段有重叠课程',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  '点选查看详情，若某门为重修免听可一键隐藏整门课',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                ...group.map(
                  (c) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      c.name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      [
                        if (c.courseType.isNotEmpty) c.courseType,
                        c.location.isEmpty ? '地点待定' : c.location,
                        if (c.teacher.isNotEmpty) c.teacher,
                      ].join(' · '),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      widget.onCourseTap(c);
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Compute vertical offset of the coral current-time hairline if now is within bell hours.
  double? _currentTimeOffset(DateTime now, int maxPeriod) {
    final nowMin = now.hour * 60 + now.minute;
    final firstStart = widget.config.periodOf(1)?.startMinutes ?? 480;
    final lastEnd = widget.config.periodOf(maxPeriod)?.endMinutes ?? 1270;
    if (nowMin < firstStart || nowMin > lastEnd) return null;

    for (var p = 1; p <= maxPeriod; p++) {
      final b = widget.config.periodOf(p);
      if (b == null) continue;
      if (nowMin <= b.endMinutes) {
        if (nowMin <= b.startMinutes) {
          return (p - 1) * _rowHeight;
        }
        final frac =
            (nowMin - b.startMinutes) / (b.endMinutes - b.startMinutes);
        return (p - 1 + frac.clamp(0.0, 1.0)) * _rowHeight;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.data.hasAnyCourses) {
      if (widget.announcement == null) {
        return Center(
          child: FilledButton(
            onPressed: widget.onSyncTap,
            child: const Text('同步教务课表后查看周视图'),
          ),
        );
      }
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            child: AnnouncementBanner(
              announcement: widget.announcement!,
              onDismissAnnouncement: widget.onDismissAnnouncement,
            ),
          ),
          Expanded(
            child: Center(
              child: FilledButton(
                onPressed: widget.onSyncTap,
                child: const Text('同步教务课表后查看周视图'),
              ),
            ),
          ),
        ],
      );
    }

    final isCurrent = _selectedWeek == _currentRealWeek;

    return Column(
      children: [
        if (widget.announcement != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            child: AnnouncementBanner(
              announcement: widget.announcement!,
              onDismissAnnouncement: widget.onDismissAnnouncement,
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 2, 10, 6),
          child: Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                              width: 34, height: 36),
                          icon: const Icon(Icons.chevron_left_rounded),
                          onPressed: _selectedWeek > 1
                              ? () => _jumpToWeek(_selectedWeek - 1)
                              : null,
                        ),
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: _showWeekPicker,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '第 $_selectedWeek 周',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (isCurrent) ...[
                                  const SizedBox(width: 5),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.accentSoft(context),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      '本周',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.accent(context),
                                      ),
                                    ),
                                  ),
                                ],
                                const Icon(Icons.arrow_drop_down_rounded,
                                    size: 19),
                              ],
                            ),
                          ),
                        ),
                        IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                              width: 34, height: 36),
                          icon: const Icon(Icons.chevron_right_rounded),
                          onPressed: _selectedWeek < widget.data.totalWeeks
                              ? () => _jumpToWeek(_selectedWeek + 1)
                              : null,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (widget.onOpenExamOverview != null)
                Builder(
                  builder: (context) {
                    final thisWeekExams = widget.examSnapshot
                        .examsInTeachingWeek(widget.data, _selectedWeek);
                    final hasWeekExams = thisWeekExams.isNotEmpty;
                    final label =
                        hasWeekExams ? '考试 · ${thisWeekExams.length}' : '考试';
                    return TextButton.icon(
                      onPressed: widget.onOpenExamOverview,
                      style: TextButton.styleFrom(
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        foregroundColor: hasWeekExams
                            ? const Color(0xFFD97706)
                            : Theme.of(context).colorScheme.primary,
                      ),
                      icon: const Icon(Icons.assignment_outlined, size: 15),
                      label: Text(
                        label,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    );
                  },
                ),
              if (!isCurrent)
                TextButton(
                  onPressed: () => _jumpToWeek(_currentRealWeek),
                  style: TextButton.styleFrom(
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  ),
                  child: const Text(
                    '回本周',
                    style: TextStyle(fontSize: 12.5),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: PageView.builder(
            controller: _pageController,
            physics: const BouncingScrollPhysics(),
            itemCount: widget.data.totalWeeks,
            onPageChanged: (idx) => setState(() => _selectedWeek = idx + 1),
            itemBuilder: (context, idx) =>
                RepaintBoundary(child: _buildWeekGrid(context, idx + 1)),
          ),
        ),
      ],
    );
  }

  Widget _buildWeekGrid(BuildContext context, int week) {
    final scheme = Theme.of(context).colorScheme;
    final now = DateTime.now();

    final visibleCourses = widget.data.courses.where((c) {
      if (widget.data.isCourseHiddenOrExempt(c)) return false;
      if (c.weeks.contains(week)) return true;
      return widget.data.showNonCurrentWeekInGrid;
    }).toList();
    final weekExams = widget.examSnapshot.examsInTeachingWeek(widget.data, week);

    final hasWeekend = visibleCourses.any((c) => c.dayOfWeek >= 6) ||
        weekExams.any((e) => (e.dateOnly?.weekday ?? 1) >= 6);
    final dayCount = hasWeekend ? 7 : 5;
    if (week == _selectedWeek) {
      _renderedDayCount = dayCount;
    }
    var maxPeriod = visibleCourses.fold<int>(
      10,
      (prev, c) => c.endPeriod > prev ? c.endPeriod : prev,
    );
    for (final ex in weekExams) {
      final endP = ex.resolvePeriodSpan(widget.config).$2;
      if (endP > maxPeriod) maxPeriod = endP;
    }

    // Group active courses by exact slot (dayOfWeek, startPeriod) so overlapping
    // courses render cleanly with a "+N" indicator instead of silently burying one.
    final activeInWeek = visibleCourses
        .where((c) =>
            c.weeks.contains(week) && c.id != widget.hiddenFlyingCourseId)
        .toList();
    final nonCurrentInWeek =
        visibleCourses.where((c) => !c.weeks.contains(week)).toList();

    final slotGroups = <String, List<CourseItem>>{};
    for (final c in activeInWeek) {
      final key = '${c.dayOfWeek}_${c.startPeriod}';
      slotGroups.putIfAbsent(key, () => []).add(c);
    }
    for (final group in slotGroups.values) {
      group.sort((a, b) {
        // Prioritize primary (初修) courses over retake courses
        if (a.isRetake != b.isRetake) return a.isRetake ? 1 : -1;
        return a.name.compareTo(b.name);
      });
    }

    final mondayDate = widget.data.dateForWeekAndDay(week, 1);
    final todayColIndex = (week == widget.data.weekNumberForDate(now) &&
            now.weekday <= dayCount)
        ? now.weekday - 1
        : null;
    final nowY = todayColIndex != null ? _currentTimeOffset(now, maxPeriod) : null;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 8, 8),
          child: Row(
            children: [
              SizedBox(
                width: _timeColWidth,
                child: Center(
                  child: Text(
                    '${mondayDate.month}月',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
              ...List.generate(dayCount, (i) {
                final dow = i + 1;
                final date = widget.data.dateForWeekAndDay(week, dow);
                final isToday = date.year == now.year &&
                    date.month == now.month &&
                    date.day == now.day;
                return Expanded(
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    decoration: isToday
                        ? BoxDecoration(
                            color: scheme.primary,
                            borderRadius: BorderRadius.circular(10),
                          )
                        : null,
                    child: Column(
                      children: [
                        Text(
                          '周${_weekdays[dow]}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight:
                                isToday ? FontWeight.w600 : FontWeight.w500,
                            color:
                                isToday ? scheme.onPrimary : scheme.onSurface,
                          ),
                        ),
                        Text(
                          '${date.day}',
                          style: TextStyle(
                            fontSize: 11,
                            color: isToday
                                ? scheme.onPrimary.withValues(alpha: 0.8)
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            controller: week == _selectedWeek ? _gridScrollController : null,
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            padding: const EdgeInsets.fromLTRB(4, 0, 8, 24),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final gridWidth = constraints.maxWidth - _timeColWidth;
                final colWidth = gridWidth / dayCount;
                final totalHeight = maxPeriod * _rowHeight;

                return SizedBox(
                  height: totalHeight,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: _timeColWidth,
                        child: Column(
                          children: List.generate(maxPeriod, (i) {
                            final p = i + 1;
                            final bell = widget.config.periodOf(p);
                            return SizedBox(
                              height: _rowHeight,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    '$p',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  if (bell != null)
                                    Text(
                                      bell.start,
                                      style: TextStyle(
                                        fontSize: 9,
                                        color: scheme.onSurfaceVariant
                                            .withValues(alpha: 0.7),
                                      ),
                                    ),
                                ],
                              ),
                            );
                          }),
                        ),
                      ),
                      SizedBox(
                        key: week == _selectedWeek ? _gridCanvasKey : null,
                        width: gridWidth,
                        height: totalHeight,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            // Subtle horizontal period hairlines
                            ...List.generate(maxPeriod, (i) {
                              final isBreak = i == 4 || i == 8;
                              return Positioned(
                                top: i * _rowHeight,
                                left: 0,
                                right: 0,
                                child: Divider(
                                  height: 1,
                                  thickness: isBreak ? 1.0 : 0.6,
                                  color: AppColors.hairline(context),
                                ),
                              );
                            }),

                            // Current-time coral hairline ONLY on today's column (underneath cards so text stays crisp)
                            if (todayColIndex != null && nowY != null)
                              Positioned(
                                top: nowY,
                                left: todayColIndex * colWidth,
                                width: colWidth,
                                child: Row(
                                  children: [
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        color: AppColors.accent(context),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    Expanded(
                                      child: Container(
                                        height: 1.5,
                                        color: AppColors.accent(context),
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                            // Non-current week ghost bubbles
                            ...nonCurrentInWeek.map(
                              (c) => _buildBubbleCard(
                                context,
                                primary: c,
                                group: [c],
                                colWidth: colWidth,
                                isCurrentWeek: false,
                              ),
                            ),

                            // Active matte Morandi soft bubbles
                            ...slotGroups.values.map(
                              (group) => _buildBubbleCard(
                                context,
                                primary: group.first,
                                group: group,
                                colWidth: colWidth,
                                isCurrentWeek: true,
                              ),
                            ),

                            // Exam blocks mapped onto exact date & clock times
                            ...weekExams.map(
                              (ex) => _buildExamBubbleCard(
                                context,
                                exam: ex,
                                colWidth: colWidth,
                                maxPeriod: maxPeriod,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBubbleCard(
    BuildContext context, {
    required CourseItem primary,
    required List<CourseItem> group,
    required double colWidth,
    required bool isCurrentWeek,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = CoursePalette.of(primary.colorIndex);
    final top = (primary.startPeriod - 1) * _rowHeight + 3;
    final span = (primary.endPeriod - primary.startPeriod + 1).clamp(1, 11);
    final height = span * _rowHeight - 6;
    final left = (primary.dayOfWeek - 1) * colWidth + 2.5;
    final width = colWidth - 5;

    final bgColor = isCurrentWeek
        ? (isDark ? palette.bgDark : palette.bgLight)
        : AppColors.surfaceAlt(context);
    final fgColor = isCurrentWeek
        ? (isDark ? palette.fgDark : palette.fgLight)
        : Theme.of(context)
            .colorScheme
            .onSurfaceVariant
            .withValues(alpha: 0.55);

    final extraCount = group.length - 1;
    final shortRoom = primary.shortLocation;
    final isPulsing = _pulsingCourseId == primary.id;

    final bubbleWidget = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(15),
        border: isPulsing
            ? Border.all(color: palette.accent, width: 1.6)
            : null,
      ),
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                primary.name,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: fgColor,
                  height: 1.26,
                ),
                maxLines: span >= 3 ? 4 : 3,
                overflow: TextOverflow.ellipsis,
              ),
              if (shortRoom.isNotEmpty)
                Text(
                  shortRoom,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w500,
                    color: fgColor.withValues(alpha: 0.78),
                    height: 1.2,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
          if (extraCount > 0)
            Positioned(
              right: 0,
              top: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: fgColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '+$extraCount',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    color: fgColor,
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    return Positioned(
      top: top,
      left: left,
      width: width,
      height: height,
      child: TactileTap(
        pressedScale: 0.95,
        onTap: () {
          if (extraCount > 0) {
            _showOverlapChooser(group);
          } else {
            widget.onCourseTap(primary);
          }
        },
        child: isPulsing
            ? TweenAnimationBuilder<double>(
                tween: Tween(begin: 1.09, end: 1.0),
                duration: const Duration(milliseconds: 420),
                curve: Curves.elasticOut,
                builder: (_, s, child) =>
                    Transform.scale(scale: s, child: child),
                child: bubbleWidget,
              )
            : bubbleWidget,
      ),
    );
  }

  Widget _buildExamBubbleCard(
    BuildContext context, {
    required ExamItem exam,
    required double colWidth,
    required int maxPeriod,
  }) {
    final dow = exam.dateOnly?.weekday ?? 1;
    final geom = exam.resolveGridVerticalGeometry(
      widget.config,
      _rowHeight,
      maxPeriod: maxPeriod,
    );
    final top = geom.$1;
    final height = geom.$2;
    final left = (dow - 1) * colWidth + 2.5;
    final width = colWidth - 5;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor =
        isDark ? const Color(0xFF3D2A12) : const Color(0xFFFFF1DC);
    final fgColor =
        isDark ? const Color(0xFFFFDFB0) : const Color(0xFF78350F);
    const accentColor = Color(0xFFF59E0B);

    return Positioned(
      top: top,
      left: left,
      width: width,
      height: height,
      child: TactileTap(
        pressedScale: 0.95,
        onTap: () => widget.onExamTap?.call(exam),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: accentColor.withValues(alpha: isDark ? 0.65 : 0.72),
              width: 1.3,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: accentColor,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: const Text(
                        '考试',
                        style: TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    if (exam.seatNo.isNotEmpty) ...[
                      const SizedBox(width: 4),
                      Text(
                        '座${exam.seatNo}',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: fgColor,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Text(
                exam.courseName,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: fgColor,
                  height: 1.2,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                exam.shortLocation,
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w600,
                  color: fgColor.withValues(alpha: 0.82),
                  height: 1.15,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
