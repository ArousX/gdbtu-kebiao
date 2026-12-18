import 'app_config.dart';
import 'timetable_state.dart';

enum ExamStatus {
  upcoming,
  ongoing,
  finished,
  unscheduled,
}

class ExamSemesterOption {
  final String code;
  final String name;

  const ExamSemesterOption({
    required this.code,
    required this.name,
  });

  factory ExamSemesterOption.fromJson(Map<String, dynamic> json) {
    return ExamSemesterOption(
      code: (json['code'] as String?)?.trim() ?? '',
      name: (json['name'] as String?)?.trim() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'code': code,
        'name': name,
      };
}

class ExamItem {
  final String id;
  final String semesterCode;
  final String semesterName;
  final String roundCode;
  final String roundName;
  final String courseCode;
  final String courseName;
  final String credits;
  final String rawTime;
  final String date; // YYYY-MM-DD
  final String weekText;
  final String weekdayText;
  final String startTime; // HH:mm
  final String endTime; // HH:mm
  final String location;
  final String campus;
  final String room;
  final String seatNo;

  const ExamItem({
    required this.id,
    this.semesterCode = '',
    this.semesterName = '',
    this.roundCode = '',
    this.roundName = '',
    this.courseCode = '',
    required this.courseName,
    this.credits = '',
    this.rawTime = '',
    this.date = '',
    this.weekText = '',
    this.weekdayText = '',
    this.startTime = '',
    this.endTime = '',
    this.location = '',
    this.campus = '',
    this.room = '',
    this.seatNo = '',
  });

  DateTime? get dateOnly {
    final parts = date.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    return DateTime(y, m, d);
  }

  int? get startMinutes => _parseMinutes(startTime);
  int? get endMinutes => _parseMinutes(endTime);

  DateTime? get startDateTime {
    final d = dateOnly;
    final mins = startMinutes;
    if (d == null || mins == null) return null;
    return d.add(Duration(minutes: mins));
  }

  DateTime? get endDateTime {
    final d = dateOnly;
    final mins = endMinutes;
    if (d == null || mins == null) return null;
    return d.add(Duration(minutes: mins));
  }

  String get timeRangeText {
    if (startTime.isNotEmpty && endTime.isNotEmpty) {
      return '$startTime - $endTime';
    }
    return rawTime.isNotEmpty ? rawTime : '时间待定';
  }

  String get shortLocation {
    if (room.isNotEmpty) return room;
    if (location.isNotEmpty) return location;
    return '地点待定';
  }

  String get roundBadgeText {
    if (roundName.contains('期初补考')) return '期初补考';
    if (roundName.contains('结业')) return '结业补考';
    if (roundName.contains('补考')) return '补考';
    if (roundName.contains('期末')) return '期末考试';
    if (roundName.contains('期中')) return '期中考试';
    if (roundName.isNotEmpty) return roundName;
    return '课程考试';
  }

  ExamStatus statusAt(DateTime now) {
    final s = startDateTime;
    final e = endDateTime;
    if (s == null || e == null) {
      final d = dateOnly;
      if (d == null) return ExamStatus.unscheduled;
      final today = DateTime(now.year, now.month, now.day);
      if (d.isBefore(today)) return ExamStatus.finished;
      return ExamStatus.upcoming;
    }
    if (now.isBefore(s)) return ExamStatus.upcoming;
    if (!now.isAfter(e)) return ExamStatus.ongoing;
    return ExamStatus.finished;
  }

  String countdownLabelAt(DateTime now) {
    final status = statusAt(now);
    switch (status) {
      case ExamStatus.ongoing:
        return '进行中';
      case ExamStatus.finished:
        return '已结束';
      case ExamStatus.unscheduled:
        return '时间待定';
      case ExamStatus.upcoming:
        final d = dateOnly;
        if (d == null) return '即将开考';
        final today = DateTime(now.year, now.month, now.day);
        final diffDays = d.difference(today).inDays;
        final timePart = startTime.isNotEmpty ? ' $startTime' : '';
        if (diffDays == 0) {
          final s = startDateTime;
          if (s != null) {
            final diffMins = s.difference(now).inMinutes;
            if (diffMins <= 0) return '即将开考';
            if (diffMins < 60) return '$diffMins 分钟后';
          }
          return '今天$timePart';
        }
        if (diffDays == 1) return '明天$timePart';
        if (diffDays == 2) return '后天$timePart';
        return '$diffDays 天后';
    }
  }

  /// Maps this exam's [startTime]-[endTime] to overlapping period numbers on the Week Grid.
  (int startPeriod, int endPeriod) resolvePeriodSpan(AppRemoteConfig config) {
    final sMin = startMinutes;
    final eMin = endMinutes;
    final bells = config.bellSchedule;
    if (sMin == null || eMin == null || bells.isEmpty) {
      return (1, 2);
    }

    final overlapping = bells
        .where((b) => b.endMinutes > sMin && b.startMinutes < eMin)
        .map((b) => b.period)
        .toList();
    if (overlapping.isNotEmpty) {
      overlapping.sort();
      return (overlapping.first, overlapping.last);
    }

    // Fallback: pick closest bell period if exam happens purely inside a break
    var bestPeriod = bells.first.period;
    var bestDist = 1 << 30;
    for (final b in bells) {
      final mid = (b.startMinutes + b.endMinutes) ~/ 2;
      final dist = (mid - sMin).abs();
      if (dist < bestDist) {
        bestDist = dist;
        bestPeriod = b.period;
      }
    }
    return (bestPeriod, bestPeriod);
  }

  /// Computes exact vertical `(top, height)` on the Week Grid canvas using bell period interpolation.
  (double top, double height) resolveGridVerticalGeometry(
    AppRemoteConfig config,
    double rowHeight, {
    int maxPeriod = 11,
  }) {
    final sMin = startMinutes;
    final eMin = endMinutes;
    if (sMin == null || eMin == null || eMin <= sMin) {
      final span = resolvePeriodSpan(config);
      final top = (span.$1 - 1) * rowHeight + 3;
      final height =
          ((span.$2 - span.$1 + 1).clamp(1, maxPeriod) * rowHeight - 6)
              .clamp(rowHeight * 1.35, maxPeriod * rowHeight);
      return (top, height);
    }

    final startY = _minuteToGridY(sMin, config, rowHeight, maxPeriod);
    final endY = _minuteToGridY(eMin, config, rowHeight, maxPeriod);
    final top = (startY + 2).clamp(0.0, (maxPeriod - 1) * rowHeight);
    final rawHeight = endY - startY - 4;
    final minHeight = rowHeight * 1.45;
    final height = rawHeight < minHeight ? minHeight : rawHeight;
    return (top, height);
  }

  static double _minuteToGridY(
    int minute,
    AppRemoteConfig config,
    double rowHeight,
    int maxPeriod,
  ) {
    final bells = config.bellSchedule;
    if (bells.isEmpty) return 0;
    if (minute <= bells.first.startMinutes) return 0;

    for (var i = 0; i < bells.length && bells[i].period <= maxPeriod; i++) {
      final b = bells[i];
      if (minute <= b.startMinutes) {
        return (b.period - 1) * rowHeight;
      }
      if (minute <= b.endMinutes) {
        final duration = (b.endMinutes - b.startMinutes).clamp(1, 600);
        final frac = (minute - b.startMinutes) / duration;
        return (b.period - 1 + frac.clamp(0.0, 1.0)) * rowHeight;
      }
    }
    return maxPeriod * rowHeight;
  }

  static int? _parseMinutes(String hhmm) {
    final parts = hhmm.split(':');
    if (parts.length != 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return null;
    return h * 60 + m;
  }

  factory ExamItem.fromJson(Map<String, dynamic> json) {
    final courseName = (json['courseName'] as String?)?.trim() ?? '';
    final semesterCode = (json['semesterCode'] as String?)?.trim() ?? '';
    final roundCode = (json['roundCode'] as String?)?.trim() ?? '';
    final courseCode = (json['courseCode'] as String?)?.trim() ?? '';
    final date = (json['date'] as String?)?.trim() ?? '';
    final startTime = (json['startTime'] as String?)?.trim() ?? '';

    final rawId = (json['id'] as String?)?.trim() ?? '';
    final id = rawId.isNotEmpty
        ? rawId
        : [
            semesterCode,
            roundCode,
            courseCode.isNotEmpty ? courseCode : courseName,
            date,
            startTime,
          ].join('|');

    return ExamItem(
      id: id,
      semesterCode: semesterCode,
      semesterName: (json['semesterName'] as String?)?.trim() ?? '',
      roundCode: roundCode,
      roundName: (json['roundName'] as String?)?.trim() ?? '',
      courseCode: courseCode,
      courseName: courseName,
      credits: (json['credits'] as String?)?.trim() ?? '',
      rawTime: (json['rawTime'] as String?)?.trim() ?? '',
      date: date,
      weekText: (json['weekText'] as String?)?.trim() ?? '',
      weekdayText: (json['weekdayText'] as String?)?.trim() ?? '',
      startTime: startTime,
      endTime: (json['endTime'] as String?)?.trim() ?? '',
      location: (json['location'] as String?)?.trim() ?? '',
      campus: (json['campus'] as String?)?.trim() ?? '',
      room: (json['room'] as String?)?.trim() ?? '',
      seatNo: (json['seatNo'] as String?)?.trim() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'semesterCode': semesterCode,
        'semesterName': semesterName,
        'roundCode': roundCode,
        'roundName': roundName,
        'courseCode': courseCode,
        'courseName': courseName,
        'credits': credits,
        'rawTime': rawTime,
        'date': date,
        'weekText': weekText,
        'weekdayText': weekdayText,
        'startTime': startTime,
        'endTime': endTime,
        'location': location,
        'campus': campus,
        'room': room,
        'seatNo': seatNo,
      };
}

class ExamSnapshot {
  final DateTime? syncedAt;
  final List<ExamItem> exams;
  final List<ExamSemesterOption> semesters;

  const ExamSnapshot({
    this.syncedAt,
    this.exams = const [],
    this.semesters = const [],
  });

  const ExamSnapshot.empty()
      : syncedAt = null,
        exams = const [],
        semesters = const [];

  bool get hasSyncedOnce => syncedAt != null;
  bool get isEmpty => exams.isEmpty;

  static String formatDateKey(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  List<ExamItem> examsForDate(DateTime date) {
    final key = formatDateKey(date);
    final list = exams.where((e) => e.date == key).toList()
      ..sort(_compareChronological);
    return list;
  }

  List<ExamItem> examsInTeachingWeek(TimetableData timetable, int week) {
    final list = exams.where((e) {
      final d = e.dateOnly;
      if (d == null) return false;
      return timetable.weekNumberForDate(d) == week;
    }).toList()
      ..sort(_compareChronological);
    return list;
  }

  List<ExamItem> upcomingAndOngoingAt(DateTime now) {
    final list = exams.where((e) {
      final st = e.statusAt(now);
      return st == ExamStatus.upcoming ||
          st == ExamStatus.ongoing ||
          st == ExamStatus.unscheduled;
    }).toList()
      ..sort(_compareChronological);
    return list;
  }

  List<ExamItem> finishedAt(DateTime now) {
    final list =
        exams.where((e) => e.statusAt(now) == ExamStatus.finished).toList()
          ..sort((a, b) => _compareChronological(b, a));
    return list;
  }

  List<ExamItem> examsForSemester(String? semesterCode) {
    if (semesterCode == null || semesterCode.isEmpty) {
      return [...exams]..sort(_compareChronological);
    }
    return exams.where((e) => e.semesterCode == semesterCode).toList()
      ..sort(_compareChronological);
  }

  static int _compareChronological(ExamItem a, ExamItem b) {
    final sa = a.startDateTime;
    final sb = b.startDateTime;
    if (sa != null && sb != null) {
      final cmp = sa.compareTo(sb);
      if (cmp != 0) return cmp;
    } else if (sa != null) {
      return -1;
    } else if (sb != null) {
      return 1;
    }
    final dc = a.date.compareTo(b.date);
    if (dc != 0) return dc;
    return a.courseName.compareTo(b.courseName);
  }

  factory ExamSnapshot.fromJson(Map<String, dynamic> json) {
    final syncedStr = json['syncedAt'] as String?;
    return ExamSnapshot(
      syncedAt: syncedStr != null ? DateTime.tryParse(syncedStr) : null,
      exams: ((json['exams'] as List<dynamic>?) ?? const [])
          .map((e) => ExamItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      semesters: ((json['semesters'] as List<dynamic>?) ?? const [])
          .map((e) => ExamSemesterOption.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        if (syncedAt != null) 'syncedAt': syncedAt!.toIso8601String(),
        'exams': exams.map((e) => e.toJson()).toList(),
        'semesters': semesters.map((e) => e.toJson()).toList(),
      };
}
