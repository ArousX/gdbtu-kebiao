import 'package:flutter_test/flutter_test.dart';
import 'package:gdbtu_kebiao/models/app_config.dart';
import 'package:gdbtu_kebiao/models/course.dart';
import 'package:gdbtu_kebiao/models/exam_data.dart';
import 'package:gdbtu_kebiao/models/timetable_state.dart';
import 'package:gdbtu_kebiao/services/merge_service.dart';

AppRemoteConfig _sampleConfig() {
  return const AppRemoteConfig(
    schemaVersion: 1,
    configVersion: 'test',
    schoolId: 'gdbtu',
    schoolName: '广东工商职业技术大学',
    shortName: '广工商课表',
    urls: SchoolUrls(
      entryUrl: 'https://vpn.gdbtu.edu.cn/',
      casLoginMarker: '/cas/login',
      pcOriginPrefix: '',
      pcCasLoginUrl: '',
      pcHomeMarker: '/frame/homes.action',
      pcTimetableUrl: '',
      pcTimetableMarker: 'xkjg.wdkb.jsp',
      allowedScriptHosts: ['vpn.gdbtu.edu.cn'],
      parserScriptUrl: 'https://arousx.fun/kebiao/parser.js',
    ),
    semesterFallback: SemesterFallback(
      name: '2026-2027学年第一学期',
      startMonday: '2026-08-31',
      totalWeeks: 20,
    ),
    bellSchedule: [
      BellPeriod(period: 1, label: '第1节', section: '上午', start: '08:00', end: '08:45'),
      BellPeriod(period: 2, label: '第2节', section: '上午', start: '08:55', end: '09:40'),
      BellPeriod(period: 3, label: '第3节', section: '上午', start: '10:00', end: '10:45'),
      BellPeriod(period: 4, label: '第4节', section: '上午', start: '10:55', end: '11:40'),
      BellPeriod(period: 5, label: '第5节', section: '下午', start: '14:30', end: '15:15'),
      BellPeriod(period: 6, label: '第6节', section: '下午', start: '15:25', end: '16:10'),
    ],
  );
}

void main() {
  group('TimetableData week & today/tomorrow logic', () {
    test('calculates teaching week accurately from startMonday', () {
      const data = TimetableData(
        semesterName: '2026-2027学年第一学期',
        semesterStartMonday: '2026-08-31',
        totalWeeks: 20,
        courses: [],
      );

      expect(data.weekNumberForDate(DateTime(2026, 8, 31)), 1);
      expect(data.weekNumberForDate(DateTime(2026, 9, 6)), 1);
      expect(data.weekNumberForDate(DateTime(2026, 11, 30)), 14);
      expect(data.weekNumberForDate(DateTime(2026, 12, 6)), 14);
    });

    test('counts days before the semester start as week 0, not week -1', () {
      const data = TimetableData(
        semesterName: '2026-2027学年第一学期',
        semesterStartMonday: '2026-08-31',
        totalWeeks: 20,
        courses: [],
      );

      // Sunday right before the first Monday, and the Monday a week earlier.
      expect(data.weekNumberForDate(DateTime(2026, 8, 30)), 0);
      expect(data.weekNumberForDate(DateTime(2026, 8, 24)), 0);
      // Two weeks before the semester.
      expect(data.weekNumberForDate(DateTime(2026, 8, 23)), -1);
      // Callers that need a displayable week still clamp to 1.
      expect(data.clampedWeekForDate(DateTime(2026, 8, 30)), 1);
    });

    test('auto-previews tomorrow once today classes finish', () {
      final config = _sampleConfig();
      const mondayClass = CourseItem(
        id: 'c1',
        name: '前端开发技术',
        teacher: '张老师',
        dayOfWeek: 1,
        startPeriod: 1,
        endPeriod: 2,
        weeks: [14],
        weeksText: '14周',
        location: '明辨楼302',
      );
      const tuesdayClass = CourseItem(
        id: 'c2',
        name: '马克思主义基本原理',
        teacher: '李老师',
        dayOfWeek: 2,
        startPeriod: 1,
        endPeriod: 2,
        weeks: [14],
        weeksText: '14周',
        location: '致知楼205',
      );

      const data = TimetableData(
        semesterName: '2026-2027学年第一学期',
        semesterStartMonday: '2026-08-31',
        totalWeeks: 20,
        courses: [mondayClass, tuesdayClass],
      );

      // Monday 08:30 -> still ongoing, should show Monday
      final morning = data.resolvePrimaryDay(DateTime(2026, 11, 30, 8, 30), config);
      expect(morning.isTomorrowPreview, isFalse);
      expect(morning.courses.first.name, '前端开发技术');

      // Monday 11:00 -> Monday's 1-2 class ended at 09:40, auto preview Tuesday!
      final afterClass = data.resolvePrimaryDay(DateTime(2026, 11, 30, 11, 0), config);
      expect(afterClass.isTomorrowPreview, isTrue);
      expect(afterClass.courses.first.name, '马克思主义基本原理');
    });
  });

  group('MergeService smart merge', () {
    test('preserves manual courses and user-edited synced courses while detecting conflict', () {
      final syncedOriginal = CourseItem.fromParserJson({
        'name': '大学英语（三）',
        'teacher': '赵老师',
        'dayOfWeek': 5,
        'startPeriod': 1,
        'endPeriod': 2,
        'weeks': [2, 6, 8, 10, 12, 14, 16],
        'location': '信义楼304',
      });

      final editedSynced = syncedOriginal.copyWith(
        location: '临时换到明辨楼101',
        isEditedByUser: true,
      );

      const manualAudit = CourseItem(
        id: 'manual_1',
        name: 'Python 蹭课',
        teacher: '王老师',
        dayOfWeek: 5,
        startPeriod: 1,
        endPeriod: 2,
        weeks: [14, 15],
        weeksText: '14-15周',
        location: '实训楼202',
        source: CourseSource.manual,
      );

      final result = MergeService.smartMerge(
        existing: [editedSynced, manualAudit],
        incomingSynced: [syncedOriginal],
      );

      expect(result.syncedCount, 1);
      expect(result.preservedManualCount, 1);
      expect(result.preservedEditedCount, 1);
      expect(result.mergedCourses.length, 2);

      // User's edited classroom on the synced course MUST survive refresh
      final keptSynced = result.mergedCourses.firstWhere((c) => c.id == syncedOriginal.id);
      expect(keptSynced.location, '临时换到明辨楼101');

      // Overlap on week 14 between manualAudit and syncedOriginal detected!
      expect(result.conflicts.length, 1);
      expect(result.conflicts.first.overlappingWeeks, [14]);

      // Exempting a retake course hides it and suppresses overlap conflicts
      final exemptResult = MergeService.smartMerge(
        existing: [editedSynced, manualAudit],
        incomingSynced: [syncedOriginal],
        exemptCourseNames: const ['大学英语（三）'],
      );
      expect(exemptResult.conflicts, isEmpty);

      final dataWithExempt = TimetableData(
        semesterName: '2026-2027学年第一学期',
        semesterStartMonday: '2026-08-31',
        totalWeeks: 20,
        courses: [syncedOriginal],
        exemptCourseNames: const ['大学英语（三）'],
      );
      expect(dataWithExempt.coursesForDate(DateTime(2026, 12, 4)), isEmpty);
    });

    test('keeps hidden manual courses after a refresh', () {
      const hiddenManual = CourseItem(
        id: 'manual_hidden',
        name: '隐藏的蹭课',
        teacher: '旁听',
        dayOfWeek: 2,
        startPeriod: 3,
        endPeriod: 4,
        weeks: [14],
        weeksText: '14周',
        location: '实训楼101',
        source: CourseSource.manual,
        isHidden: true,
      );

      final syncedOverlapping = CourseItem.fromParserJson({
        'name': '数据结构与算法分析',
        'teacher': '陈老师',
        'dayOfWeek': 2,
        'startPeriod': 3,
        'endPeriod': 4,
        'weeks': [14],
        'location': '明辨楼404',
      });

      final result = MergeService.smartMerge(
        existing: [hiddenManual],
        incomingSynced: [syncedOverlapping],
      );

      // Hiding is a display choice: the course must still be in the merged
      // list (and therefore in storage) after a sync.
      expect(result.preservedManualCount, 1);
      final kept = result.mergedCourses.where((c) => c.id == 'manual_hidden');
      expect(kept.length, 1);
      expect(kept.single.isHidden, isTrue);
      // A hidden course must not raise a conflict warning either.
      expect(result.conflicts, isEmpty);
    });

    test('assigns distinct colors to different course names and identical color to same course name', () {
      const js1 = CourseItem(
        id: 'js1',
        name: '前端开发技术（JsJq）',
        teacher: '郭源',
        dayOfWeek: 1,
        startPeriod: 1,
        endPeriod: 2,
        weeks: [15],
        weeksText: '15周',
        location: '明辨楼302',
        colorIndex: 5,
      );
      const js2 = CourseItem(
        id: 'js2',
        name: '前端开发技术（JsJq）',
        teacher: '郭源',
        dayOfWeek: 1,
        startPeriod: 3,
        endPeriod: 4,
        weeks: [15],
        weeksText: '15周',
        location: '明辨楼302',
        colorIndex: 5,
      );
      const mathCourse = CourseItem(
        id: 'math1',
        name: '高等数学A（一）',
        teacher: '梁拯',
        dayOfWeek: 1,
        startPeriod: 3,
        endPeriod: 4,
        weeks: [15],
        weeksText: '15周',
        location: '致知楼410',
        colorIndex: 5, // Simulated hash collision
      );

      final colored =
          MergeService.assignDistinctColorsByName([js1, js2, mathCourse]);
      expect(colored[0].colorIndex, colored[1].colorIndex);
      expect(colored[0].colorIndex, isNot(colored[2].colorIndex));
    });
  });

  group('Campus bell schedule switching & custom override', () {
    test('switches cleanly between Xinghu and Dawang official bell schedules and supports custom override', () {
      final base = _sampleConfig();

      final xinghu = base.withEffectiveBellSchedule(
        campusId: AppRemoteConfig.campusXinghu,
      );
      expect(xinghu.periodOf(1)?.start, '08:00');
      expect(xinghu.periodOf(5)?.start, '14:30');

      final dawang = base.withEffectiveBellSchedule(
        campusId: AppRemoteConfig.campusDawang,
      );
      expect(dawang.periodOf(1)?.start, '08:15');
      expect(dawang.periodOf(2)?.start, '09:05');
      expect(dawang.periodOf(5)?.start, '14:15');
      expect(dawang.periodOf(7)?.start, '16:00');
      expect(dawang.periodOf(10)?.end, '21:05');

      final custom = dawang.withEffectiveBellSchedule(
        campusId: AppRemoteConfig.campusDawang,
        customBellSchedule: const [
          BellPeriod(
            period: 1,
            label: '第1节',
            section: '上午',
            start: '08:20',
            end: '09:05',
          ),
        ],
      );
      expect(custom.periodOf(1)?.start, '08:20');
      expect(custom.periodOf(1)?.end, '09:05');
    });
  });

  group('ExamItem & ExamSnapshot', () {
    test('maps exam clock times onto teaching week & bell grid periods accurately', () {
      final config = _sampleConfig();
      final exam = ExamItem.fromJson({
        'semesterCode': '20260',
        'semesterName': '2026-2027学年第一学期',
        'roundCode': '2',
        'roundName': '2026-2027学年第一学期期末考试',
        'courseCode': '0322001',
        'courseName': '计算机组成原理',
        'credits': '3.0',
        'rawTime': '2027-01-05(19周 星期二)10:00-11:40',
        'date': '2027-01-05',
        'weekText': '19周',
        'weekdayText': '星期二',
        'startTime': '10:00',
        'endTime': '11:40',
        'location': '大旺校区 教学楼 教学楼4-402',
        'campus': '大旺校区',
        'room': '教学楼4-402',
        'seatNo': '21',
      });

      const timetable = TimetableData(
        semesterName: '2026-2027学年第一学期',
        semesterStartMonday: '2026-08-31',
        totalWeeks: 20,
        courses: [],
      );

      final snapshot = ExamSnapshot(
        syncedAt: DateTime(2026, 12, 15, 22, 0),
        exams: [exam],
        semesters: const [
          ExamSemesterOption(code: '20260', name: '2026-2027学年第一学期'),
        ],
      );

      // 2027-01-05 is Tuesday of Week 19 relative to 2026-08-31
      expect(snapshot.examsInTeachingWeek(timetable, 19).length, 1);
      expect(snapshot.examsInTeachingWeek(timetable, 18), isEmpty);
      expect(snapshot.examsForDate(DateTime(2027, 1, 5)).length, 1);

      // 10:00-11:40 matches periods 3..4 in Xinghu schedule
      expect(exam.resolvePeriodSpan(config), (3, 4));
      final geom = exam.resolveGridVerticalGeometry(config, 60.0);
      expect(geom.$1, closeTo(122.0, 0.5));
      expect(geom.$2, closeTo(116.0, 0.5));

      // Status & countdown labels
      expect(exam.statusAt(DateTime(2027, 1, 5, 9, 30)), ExamStatus.upcoming);
      expect(exam.countdownLabelAt(DateTime(2027, 1, 5, 9, 30)), '30 分钟后');
      expect(exam.statusAt(DateTime(2027, 1, 5, 10, 30)), ExamStatus.ongoing);
      expect(exam.countdownLabelAt(DateTime(2027, 1, 5, 10, 30)), '进行中');
      expect(exam.statusAt(DateTime(2027, 1, 5, 12, 0)), ExamStatus.finished);
      expect(exam.countdownLabelAt(DateTime(2027, 1, 5, 12, 0)), '已结束');

      // JSON round-trip
      final restored = ExamSnapshot.fromJson(snapshot.toJson());
      expect(restored.exams.length, 1);
      expect(restored.exams.first.seatNo, '21');
      expect(restored.semesters.first.code, '20260');
    });

    test('derives effectivePcExamUrl from pcOriginPrefix when omitted in legacy config', () {
      final urls = SchoolUrls.fromJson({
        'pcOriginPrefix': 'https://vpn.gdbtu.edu.cn/https/demo',
      });
      expect(
        urls.effectivePcExamUrl,
        'https://vpn.gdbtu.edu.cn/https/demo/student/ksap.ksapb.html?menucode=S20403&bqflag=1',
      );
      expect(urls.pcExamMarker, 'ksap.ksapb.html');
    });
  });
}
