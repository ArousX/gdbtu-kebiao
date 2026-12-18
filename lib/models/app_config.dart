import 'dart:convert';

class BellPeriod {
  final int period;
  final String label;
  final String section;
  final String start; // HH:mm
  final String end; // HH:mm

  const BellPeriod({
    required this.period,
    required this.label,
    required this.section,
    required this.start,
    required this.end,
  });

  int get startMinutes => _toMinutes(start);
  int get endMinutes => _toMinutes(end);

  BellPeriod copyWith({
    int? period,
    String? label,
    String? section,
    String? start,
    String? end,
  }) {
    return BellPeriod(
      period: period ?? this.period,
      label: label ?? this.label,
      section: section ?? this.section,
      start: start ?? this.start,
      end: end ?? this.end,
    );
  }

  static int _toMinutes(String hhmm) {
    final parts = hhmm.split(':');
    if (parts.length != 2) return 0;
    return (int.tryParse(parts[0]) ?? 0) * 60 + (int.tryParse(parts[1]) ?? 0);
  }

  factory BellPeriod.fromJson(Map<String, dynamic> json) {
    return BellPeriod(
      period: (json['period'] as num).toInt(),
      label: json['label'] as String? ?? '第${json['period']}节',
      section: json['section'] as String? ?? '',
      start: json['start'] as String? ?? '08:00',
      end: json['end'] as String? ?? '08:45',
    );
  }

  Map<String, dynamic> toJson() => {
        'period': period,
        'label': label,
        'section': section,
        'start': start,
        'end': end,
      };
}

class CampusSchedulePreset {
  final String id;
  final String name;
  final List<BellPeriod> bellSchedule;

  const CampusSchedulePreset({
    required this.id,
    required this.name,
    required this.bellSchedule,
  });

  factory CampusSchedulePreset.fromJson(String id, Map<String, dynamic> json) {
    return CampusSchedulePreset(
      id: id,
      name: json['name'] as String? ?? id,
      bellSchedule: ((json['bellSchedule'] as List<dynamic>?) ?? const [])
          .map((e) => BellPeriod.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'bellSchedule': bellSchedule.map((e) => e.toJson()).toList(),
      };
}

class SchoolUrls {
  final String entryUrl;
  final String casLoginMarker;
  final String pcOriginPrefix;
  final String pcCasLoginUrl;
  final String pcHomeMarker;
  final String pcTimetableUrl;
  final String pcTimetableMarker;
  final String pcExamUrl;
  final String pcExamMarker;
  final List<String> allowedScriptHosts;
  final String parserScriptUrl;

  const SchoolUrls({
    required this.entryUrl,
    required this.casLoginMarker,
    required this.pcOriginPrefix,
    required this.pcCasLoginUrl,
    required this.pcHomeMarker,
    required this.pcTimetableUrl,
    required this.pcTimetableMarker,
    this.pcExamUrl = '',
    this.pcExamMarker = 'ksap.ksapb.html',
    required this.allowedScriptHosts,
    required this.parserScriptUrl,
  });

  String get effectivePcExamUrl {
    if (pcExamUrl.trim().isNotEmpty) return pcExamUrl.trim();
    final prefix = pcOriginPrefix.trim().replaceAll(RegExp(r'/+$'), '');
    if (prefix.isEmpty) return '';
    return '$prefix/student/ksap.ksapb.html?menucode=S20403&bqflag=1';
  }

  factory SchoolUrls.fromJson(Map<String, dynamic> json) {
    return SchoolUrls(
      entryUrl: json['entryUrl'] as String? ?? 'https://vpn.gdbtu.edu.cn/',
      casLoginMarker: json['casLoginMarker'] as String? ?? '/cas/login',
      pcOriginPrefix: json['pcOriginPrefix'] as String? ?? '',
      pcCasLoginUrl: json['pcCasLoginUrl'] as String? ?? '',
      pcHomeMarker: json['pcHomeMarker'] as String? ?? '/frame/homes.action',
      pcTimetableUrl: json['pcTimetableUrl'] as String? ?? '',
      pcTimetableMarker: json['pcTimetableMarker'] as String? ?? 'xkjg.wdkb.jsp',
      pcExamUrl: json['pcExamUrl'] as String? ?? '',
      pcExamMarker: json['pcExamMarker'] as String? ?? 'ksap.ksapb.html',
      allowedScriptHosts: (json['allowedScriptHosts'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const ['vpn.gdbtu.edu.cn', 'gsjwc.gdbtu.edu.cn', 'gsjw.gdbtu.edu.cn'],
      parserScriptUrl: json['parserScriptUrl'] as String? ??
          'https://arousx.fun/kebiao/parser.js',
    );
  }

  Map<String, dynamic> toJson() => {
        'entryUrl': entryUrl,
        'casLoginMarker': casLoginMarker,
        'pcOriginPrefix': pcOriginPrefix,
        'pcCasLoginUrl': pcCasLoginUrl,
        'pcHomeMarker': pcHomeMarker,
        'pcTimetableUrl': pcTimetableUrl,
        'pcTimetableMarker': pcTimetableMarker,
        'pcExamUrl': effectivePcExamUrl,
        'pcExamMarker': pcExamMarker,
        'allowedScriptHosts': allowedScriptHosts,
        'parserScriptUrl': parserScriptUrl,
      };
}

class SemesterFallback {
  final String name;
  final String startMonday; // YYYY-MM-DD
  final int totalWeeks;

  const SemesterFallback({
    required this.name,
    required this.startMonday,
    required this.totalWeeks,
  });

  factory SemesterFallback.fromJson(Map<String, dynamic> json) {
    return SemesterFallback(
      name: json['name'] as String? ?? '2026-2027学年第一学期',
      startMonday: json['startMonday'] as String? ?? '2026-08-31',
      totalWeeks: (json['totalWeeks'] as num?)?.toInt() ?? 20,
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'startMonday': startMonday,
        'totalWeeks': totalWeeks,
      };
}

class AnnouncementConfig {
  final String id;
  final String title;
  final String content;
  final String level; // 'info' | 'warning'
  final String? expiresAt;
  final bool dismissible;

  const AnnouncementConfig({
    required this.id,
    required this.title,
    required this.content,
    this.level = 'info',
    this.expiresAt,
    this.dismissible = true,
  });

  bool isActiveAt(DateTime now) {
    if (id.trim().isEmpty || (title.trim().isEmpty && content.trim().isEmpty)) {
      return false;
    }
    final expStr = expiresAt?.trim();
    if (expStr != null && expStr.isNotEmpty) {
      final exp = DateTime.tryParse(expStr);
      if (exp != null && now.isAfter(exp)) {
        return false;
      }
    }
    return true;
  }

  factory AnnouncementConfig.fromJson(Map<String, dynamic> json) {
    return AnnouncementConfig(
      id: (json['id'] as String?)?.trim() ?? '',
      title: (json['title'] as String?)?.trim() ?? '',
      content: (json['content'] as String?)?.trim() ?? '',
      level: ((json['level'] as String?)?.trim().toLowerCase() == 'warning')
          ? 'warning'
          : 'info',
      expiresAt: (json['expiresAt'] as String?)?.trim(),
      dismissible: json['dismissible'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'content': content,
        'level': level,
        if (expiresAt != null && expiresAt!.isNotEmpty) 'expiresAt': expiresAt,
        'dismissible': dismissible,
      };
}

class AppRemoteConfig {
  static const String campusXinghu = 'xinghu';
  static const String campusDawang = 'dawang';

  static const List<BellPeriod> defaultXinghuBellSchedule = [
    BellPeriod(period: 1, label: '第1节', section: '上午', start: '08:00', end: '08:45'),
    BellPeriod(period: 2, label: '第2节', section: '上午', start: '08:55', end: '09:40'),
    BellPeriod(period: 3, label: '第3节', section: '上午', start: '10:00', end: '10:45'),
    BellPeriod(period: 4, label: '第4节', section: '上午', start: '10:55', end: '11:40'),
    BellPeriod(period: 5, label: '第5节', section: '下午', start: '14:30', end: '15:15'),
    BellPeriod(period: 6, label: '第6节', section: '下午', start: '15:25', end: '16:10'),
    BellPeriod(period: 7, label: '第7节', section: '下午', start: '16:30', end: '17:15'),
    BellPeriod(period: 8, label: '第8节', section: '下午', start: '17:25', end: '18:10'),
    BellPeriod(period: 9, label: '第9节', section: '晚上', start: '19:30', end: '20:15'),
    BellPeriod(period: 10, label: '第10节', section: '晚上', start: '20:25', end: '21:10'),
    BellPeriod(period: 11, label: '第11节', section: '晚上', start: '21:20', end: '22:05'),
  ];

  static const List<BellPeriod> defaultDawangBellSchedule = [
    BellPeriod(period: 1, label: '第1节', section: '上午', start: '08:15', end: '09:00'),
    BellPeriod(period: 2, label: '第2节', section: '上午', start: '09:05', end: '09:50'),
    BellPeriod(period: 3, label: '第3节', section: '上午', start: '10:05', end: '10:50'),
    BellPeriod(period: 4, label: '第4节', section: '上午', start: '10:55', end: '11:40'),
    BellPeriod(period: 5, label: '第5节', section: '下午', start: '14:15', end: '15:00'),
    BellPeriod(period: 6, label: '第6节', section: '下午', start: '15:05', end: '15:50'),
    BellPeriod(period: 7, label: '第7节', section: '下午', start: '16:00', end: '16:45'),
    BellPeriod(period: 8, label: '第8节', section: '下午', start: '16:50', end: '17:35'),
    BellPeriod(period: 9, label: '第9节', section: '晚上', start: '19:30', end: '20:15'),
    BellPeriod(period: 10, label: '第10节', section: '晚上', start: '20:20', end: '21:05'),
    BellPeriod(period: 11, label: '第11节', section: '晚上', start: '21:10', end: '21:55'),
  ];

  final int schemaVersion;
  final String configVersion;
  final String schoolId;
  final String schoolName;
  final String shortName;
  final SchoolUrls urls;
  final SemesterFallback semesterFallback;
  final List<BellPeriod> bellSchedule;
  final Map<String, CampusSchedulePreset> campusSchedules;
  final AnnouncementConfig? announcement;

  const AppRemoteConfig({
    required this.schemaVersion,
    required this.configVersion,
    required this.schoolId,
    required this.schoolName,
    required this.shortName,
    required this.urls,
    required this.semesterFallback,
    required this.bellSchedule,
    this.campusSchedules = const {},
    this.announcement,
  });

  static String campusDisplayName(String campusId) {
    return campusId == campusDawang ? '大旺校区' : '星湖校区';
  }

  List<BellPeriod> defaultScheduleForCampus(String campusId) {
    final preset = campusSchedules[campusId];
    if (preset != null && preset.bellSchedule.isNotEmpty) {
      return preset.bellSchedule;
    }
    if (campusId == campusDawang) {
      return defaultDawangBellSchedule;
    }
    return bellSchedule.isNotEmpty ? bellSchedule : defaultXinghuBellSchedule;
  }

  AppRemoteConfig withEffectiveBellSchedule({
    required String campusId,
    List<BellPeriod>? customBellSchedule,
  }) {
    final effective = (customBellSchedule != null && customBellSchedule.isNotEmpty)
        ? customBellSchedule
        : defaultScheduleForCampus(campusId);
    return AppRemoteConfig(
      schemaVersion: schemaVersion,
      configVersion: configVersion,
      schoolId: schoolId,
      schoolName: schoolName,
      shortName: shortName,
      urls: urls,
      semesterFallback: semesterFallback,
      bellSchedule: effective,
      campusSchedules: campusSchedules,
      announcement: announcement,
    );
  }

  BellPeriod? periodOf(int periodNumber) {
    for (final b in bellSchedule) {
      if (b.period == periodNumber) return b;
    }
    return null;
  }

  String timeRangeLabel(int startPeriod, int endPeriod) {
    final s = periodOf(startPeriod)?.start ?? '08:00';
    final e = periodOf(endPeriod)?.end ?? '09:40';
    return '$s - $e';
  }

  factory AppRemoteConfig.fromJson(Map<String, dynamic> json) {
    final school = (json['school'] as Map<String, dynamic>?) ?? const {};
    final baseSchedule = ((json['bellSchedule'] as List<dynamic>?) ?? const [])
        .map((e) => BellPeriod.fromJson(e as Map<String, dynamic>))
        .toList();

    final parsedCampuses = <String, CampusSchedulePreset>{};
    final rawCampuses = json['campusSchedules'];
    if (rawCampuses is Map<String, dynamic>) {
      for (final entry in rawCampuses.entries) {
        if (entry.value is Map<String, dynamic>) {
          parsedCampuses[entry.key] = CampusSchedulePreset.fromJson(
            entry.key,
            entry.value as Map<String, dynamic>,
          );
        }
      }
    }
    // Guarantee built-in Xinghu & Dawang presets even on legacy cached configs
    parsedCampuses.putIfAbsent(
      campusXinghu,
      () => CampusSchedulePreset(
        id: campusXinghu,
        name: '星湖校区',
        bellSchedule: baseSchedule.isNotEmpty
            ? baseSchedule
            : defaultXinghuBellSchedule,
      ),
    );
    parsedCampuses.putIfAbsent(
      campusDawang,
      () => const CampusSchedulePreset(
        id: campusDawang,
        name: '大旺校区',
        bellSchedule: defaultDawangBellSchedule,
      ),
    );

    return AppRemoteConfig(
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 1,
      configVersion: json['configVersion'] as String? ?? 'bundled',
      schoolId: school['id'] as String? ?? 'gdbtu',
      schoolName: school['name'] as String? ?? '广东工商职业技术大学',
      shortName: school['shortName'] as String? ?? 'GClass 课刻',
      urls: SchoolUrls.fromJson(
        (json['urls'] as Map<String, dynamic>?) ?? const {},
      ),
      semesterFallback: SemesterFallback.fromJson(
        (json['semesterFallback'] as Map<String, dynamic>?) ?? const {},
      ),
      bellSchedule:
          baseSchedule.isNotEmpty ? baseSchedule : defaultXinghuBellSchedule,
      campusSchedules: parsedCampuses,
      announcement: json['announcement'] is Map<String, dynamic>
          ? AnnouncementConfig.fromJson(
              json['announcement'] as Map<String, dynamic>,
            )
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'schemaVersion': schemaVersion,
        'configVersion': configVersion,
        'school': {
          'id': schoolId,
          'name': schoolName,
          'shortName': shortName,
        },
        'urls': urls.toJson(),
        'semesterFallback': semesterFallback.toJson(),
        'bellSchedule': bellSchedule.map((e) => e.toJson()).toList(),
        'campusSchedules': campusSchedules.map(
          (k, v) => MapEntry(k, v.toJson()),
        ),
        if (announcement != null) 'announcement': announcement!.toJson(),
      };

  String toRawJson() => jsonEncode(toJson());
}
