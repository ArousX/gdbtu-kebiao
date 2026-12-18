import 'package:flutter/material.dart';
import '../../models/exam_data.dart';
import '../../models/timetable_state.dart';
import '../theme/app_theme.dart';
import 'tactile_tap.dart';

Future<void> showExamDetailSheet(
  BuildContext context,
  ExamItem exam, {
  VoidCallback? onJumpToWeek,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      final now = DateTime.now();
      final status = exam.statusAt(now);
      final countdown = exam.countdownLabelAt(now);
      const amberAccent = Color(0xFFF59E0B);
      final badgeBg = isDark ? const Color(0xFF3D2A12) : const Color(0xFFFFF1DC);
      final badgeFg = isDark ? const Color(0xFFFFDFB0) : const Color(0xFF8A4B08);

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      exam.roundBadgeText,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: badgeFg,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: status == ExamStatus.finished
                          ? scheme.surfaceContainerHighest
                          : amberAccent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      countdown,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: status == ExamStatus.finished
                            ? scheme.onSurfaceVariant
                            : (isDark
                                ? const Color(0xFFFBBF24)
                                : const Color(0xFFB45309)),
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (exam.credits.isNotEmpty)
                    Text(
                      '${exam.credits} 学分',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                exam.courseName,
                style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              if (exam.courseCode.isNotEmpty || exam.semesterName.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  [
                    if (exam.courseCode.isNotEmpty) '课程代码 ${exam.courseCode}',
                    if (exam.semesterName.isNotEmpty) exam.semesterName,
                  ].join(' · '),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              _detailRow(
                ctx,
                Icons.schedule_rounded,
                '考试时间',
                exam.rawTime.isNotEmpty ? exam.rawTime : exam.timeRangeText,
              ),
              const SizedBox(height: 12),
              _detailRow(
                ctx,
                Icons.location_on_rounded,
                '考场地点',
                exam.location.isNotEmpty ? exam.location : '地点待定',
              ),
              const SizedBox(height: 12),
              _detailRow(
                ctx,
                Icons.event_seat_rounded,
                '座位号',
                exam.seatNo.isNotEmpty ? '${exam.seatNo} 号' : '暂未分配',
                highlight: exam.seatNo.isNotEmpty,
              ),
              if (exam.roundName.isNotEmpty) ...[
                const SizedBox(height: 12),
                _detailRow(
                  ctx,
                  Icons.flag_outlined,
                  '考试轮次',
                  exam.roundName,
                ),
              ],
              if (onJumpToWeek != null) ...[
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      onJumpToWeek();
                    },
                    icon: const Icon(Icons.calendar_view_week_rounded, size: 18),
                    label: const Text('在周课表中查看所在周'),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

Widget _detailRow(
  BuildContext context,
  IconData icon,
  String label,
  String value, {
  bool highlight = false,
}) {
  final scheme = Theme.of(context).colorScheme;
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, size: 18, color: scheme.primary),
      const SizedBox(width: 10),
      SizedBox(
        width: 68,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ),
      Expanded(
        child: Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: highlight ? FontWeight.w800 : FontWeight.w600,
            color: highlight ? scheme.primary : scheme.onSurface,
          ),
        ),
      ),
    ],
  );
}

Future<void> showExamOverviewSheet(
  BuildContext context, {
  required ExamSnapshot snapshot,
  required TimetableData timetable,
  required VoidCallback onSyncExamsTap,
  void Function(int week)? onJumpToWeek,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _ExamOverviewSheetContent(
      snapshot: snapshot,
      timetable: timetable,
      onSyncExamsTap: onSyncExamsTap,
      onJumpToWeek: onJumpToWeek,
    ),
  );
}

class _ExamOverviewSheetContent extends StatefulWidget {
  final ExamSnapshot snapshot;
  final TimetableData timetable;
  final VoidCallback onSyncExamsTap;
  final void Function(int week)? onJumpToWeek;

  const _ExamOverviewSheetContent({
    required this.snapshot,
    required this.timetable,
    required this.onSyncExamsTap,
    this.onJumpToWeek,
  });

  @override
  State<_ExamOverviewSheetContent> createState() =>
      _ExamOverviewSheetContentState();
}

class _ExamOverviewSheetContentState extends State<_ExamOverviewSheetContent> {
  String _selectedSemesterCode = '';

  List<ExamSemesterOption> get _semesterOptions {
    if (widget.snapshot.semesters.isNotEmpty) {
      return widget.snapshot.semesters;
    }
    final map = <String, String>{};
    for (final e in widget.snapshot.exams) {
      if (e.semesterCode.isNotEmpty) {
        map[e.semesterCode] =
            e.semesterName.isNotEmpty ? e.semesterName : e.semesterCode;
      }
    }
    final list = map.entries
        .map((e) => ExamSemesterOption(code: e.key, name: e.value))
        .toList()
      ..sort((a, b) => b.code.compareTo(a.code));
    return list;
  }

  String _formatSyncTime(DateTime? dt) {
    if (dt == null) return '尚未同步';
    final mm = dt.month.toString().padLeft(2, '0');
    final dd = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mi = dt.minute.toString().padLeft(2, '0');
    return '上次同步 $mm-$dd $hh:$mi';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final now = DateTime.now();
    final semesters = _semesterOptions;
    final filtered = widget.snapshot.examsForSemester(
      _selectedSemesterCode.isEmpty ? null : _selectedSemesterCode,
    );

    final upcoming = filtered.where((e) {
      final st = e.statusAt(now);
      return st == ExamStatus.upcoming ||
          st == ExamStatus.ongoing ||
          st == ExamStatus.unscheduled;
    }).toList();
    final finished = filtered
        .where((e) => e.statusAt(now) == ExamStatus.finished)
        .toList()
        .reversed
        .toList();

    final latestSem = semesters.isNotEmpty ? semesters.first : null;
    final latestHasExams = latestSem != null &&
        widget.snapshot.examsForSemester(latestSem.code).isNotEmpty;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      builder: (ctx, scrollController) {
        return SafeArea(
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.28),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '考试安排',
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _formatSyncTime(widget.snapshot.syncedAt),
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () {
                        Navigator.of(context).pop();
                        widget.onSyncExamsTap();
                      },
                      icon: const Icon(Icons.refresh_rounded, size: 17),
                      label: const Text('刷新考表'),
                    ),
                  ],
                ),
              ),
              if (semesters.length > 1)
                SizedBox(
                  height: 42,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text('全部 (${widget.snapshot.exams.length})'),
                          selected: _selectedSemesterCode.isEmpty,
                          onSelected: (_) =>
                              setState(() => _selectedSemesterCode = ''),
                        ),
                      ),
                      ...semesters.map((s) {
                        final cnt =
                            widget.snapshot.examsForSemester(s.code).length;
                        final label = s.name.isNotEmpty ? s.name : s.code;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text('$label ($cnt)'),
                            selected: _selectedSemesterCode == s.code,
                            onSelected: (_) =>
                                setState(() => _selectedSemesterCode = s.code),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              const SizedBox(height: 6),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
                  children: [
                    if (!widget.snapshot.hasSyncedOnce)
                      _buildNotSyncedCard(context)
                    else ...[
                      if (_selectedSemesterCode.isEmpty &&
                          latestSem != null &&
                          !latestHasExams)
                        Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.info_outline_rounded,
                                size: 18,
                                color: scheme.primary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '${latestSem.name.isNotEmpty ? latestSem.name : latestSem.code}考试安排暂未公布，学校放开后点右上角刷新即可。',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: scheme.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (filtered.isEmpty)
                        _buildEmptyFilteredCard(context, latestSem)
                      else ...[
                        if (upcoming.isNotEmpty) ...[
                          _sectionLabel(
                              context, '即将开考 / 进行中（${upcoming.length}）'),
                          const SizedBox(height: 8),
                          ...upcoming.map(
                            (ex) => _buildExamRowCard(
                              context,
                              ex,
                              now: now,
                              isDark: isDark,
                              muted: false,
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (finished.isNotEmpty) ...[
                          _sectionLabel(context, '已结束（${finished.length}）'),
                          const SizedBox(height: 8),
                          ...finished.map(
                            (ex) => _buildExamRowCard(
                              context,
                              ex,
                              now: now,
                              isDark: isDark,
                              muted: true,
                            ),
                          ),
                        ],
                      ],
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _sectionLabel(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _buildNotSyncedCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Icon(Icons.assignment_outlined, size: 38, color: scheme.primary),
          const SizedBox(height: 10),
          const Text(
            '尚未同步教务考试安排',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            '将从本机直连教务系统抓取本学期全部轮次考表，离线随时查看考场和座位号。',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: scheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () {
              Navigator.of(context).pop();
              widget.onSyncExamsTap();
            },
            icon: const Icon(Icons.sync_rounded),
            label: const Text('立即同步考试安排'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyFilteredCard(
      BuildContext context, ExamSemesterOption? latestSem) {
    final scheme = Theme.of(context).colorScheme;
    final hasOtherExams = widget.snapshot.exams.isNotEmpty;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Icon(Icons.event_busy_outlined,
              size: 34, color: scheme.onSurfaceVariant),
          const SizedBox(height: 10),
          const Text(
            '该学期暂无考试安排',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            '若本学期考表尚未公布，学校放开后点右上角「刷新考表」即可。',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
          ),
          if (hasOtherExams && _selectedSemesterCode.isNotEmpty) ...[
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => setState(() => _selectedSemesterCode = ''),
              child: const Text('查看全部历史考表'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildExamRowCard(
    BuildContext context,
    ExamItem exam, {
    required DateTime now,
    required bool isDark,
    required bool muted,
  }) {
    final scheme = Theme.of(context).colorScheme;
    const amber = Color(0xFFF59E0B);
    final d = exam.dateOnly;
    final weekInTerm = d != null ? widget.timetable.weekNumberForDate(d) : null;
    final canJumpToGrid = weekInTerm != null &&
        weekInTerm >= 1 &&
        weekInTerm <= widget.timetable.totalWeeks &&
        widget.onJumpToWeek != null;

    return Opacity(
      opacity: muted ? 0.66 : 1.0,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TactileTap(
          pressedScale: 0.98,
          onTap: () => showExamDetailSheet(
            context,
            exam,
            onJumpToWeek: canJumpToGrid
                ? () {
                    Navigator.of(context).pop();
                    widget.onJumpToWeek!(weekInTerm);
                  }
                : null,
          ),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Theme.of(context).cardTheme.color,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: muted
                    ? AppColors.hairline(context)
                    : amber.withValues(alpha: isDark ? 0.35 : 0.42),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: muted
                            ? scheme.surfaceContainerHighest
                            : amber.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        exam.roundBadgeText,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: muted
                              ? scheme.onSurfaceVariant
                              : (isDark
                                  ? const Color(0xFFFBBF24)
                                  : const Color(0xFFB45309)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      exam.countdownLabelAt(now),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: muted ? scheme.onSurfaceVariant : amber,
                      ),
                    ),
                    const Spacer(),
                    if (exam.seatNo.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '座位 ${exam.seatNo}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  exam.courseName,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(Icons.schedule_rounded,
                        size: 14, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        exam.rawTime.isNotEmpty
                            ? exam.rawTime
                            : exam.timeRangeText,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: scheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(Icons.location_on_outlined,
                        size: 14, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        exam.location.isNotEmpty ? exam.location : '地点待定',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: scheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
