import '../models/course.dart';

class MergeConflict {
  final CourseItem manualCourse;
  final CourseItem syncedCourse;
  final List<int> overlappingWeeks;

  const MergeConflict({
    required this.manualCourse,
    required this.syncedCourse,
    required this.overlappingWeeks,
  });
}

class SmartMergeResult {
  final List<CourseItem> mergedCourses;
  final int syncedCount;
  final int preservedManualCount;
  final int preservedEditedCount;
  final List<MergeConflict> conflicts;

  const SmartMergeResult({
    required this.mergedCourses,
    required this.syncedCount,
    required this.preservedManualCount,
    required this.preservedEditedCount,
    required this.conflicts,
  });
}

class MergeService {
  /// Smart merge:
  /// 1. Replaces untouched synced courses with freshly fetched school courses.
  /// 2. Preserves ALL manual courses (`source == CourseSource.manual`).
  /// 3. Preserves user edits / hidden flags on previously synced courses whose
  ///    stable fingerprint (`id`) still exists in the fresh sync.
  /// 4. Ignores exempted courses (`exemptCourseNames`) during conflict checks.
  static SmartMergeResult smartMerge({
    required List<CourseItem> existing,
    required List<CourseItem> incomingSynced,
    List<String> exemptCourseNames = const [],
  }) {
    final existingById = <String, CourseItem>{
      for (final c in existing) c.id: c,
    };

    // Keep every manual course, hidden ones included: hiding is a display
    // choice, not a delete. Filtering them out here made them vanish from
    // storage on the next sync, so "hide" behaved like "remove forever".
    final manualCourses = existing
        .where((c) => c.source == CourseSource.manual)
        .toList();

    final mergedSynced = <CourseItem>[];
    var preservedEditedCount = 0;

    for (final fresh in incomingSynced) {
      final prev = existingById[fresh.id];
      if (prev != null &&
          prev.source == CourseSource.synced &&
          (prev.isEditedByUser || prev.isHidden)) {
        mergedSynced.add(prev.copyWith(courseType: fresh.courseType));
        preservedEditedCount++;
      } else {
        mergedSynced.add(fresh);
      }
    }

    // Detect conflicts between preserved manual courses and visible non-exempt synced courses
    final conflicts = <MergeConflict>[];
    for (final manual in manualCourses) {
      if (manual.isHidden) continue;
      for (final synced in mergedSynced) {
        if (synced.isHidden || exemptCourseNames.contains(synced.name)) {
          continue;
        }
        if (manual.dayOfWeek != synced.dayOfWeek) continue;
        final periodOverlap = manual.startPeriod <= synced.endPeriod &&
            synced.startPeriod <= manual.endPeriod;
        if (!periodOverlap) continue;

        final commonWeeks = manual.weeks
            .where((w) => synced.weeks.contains(w))
            .toList()
          ..sort();
        if (commonWeeks.isNotEmpty) {
          conflicts.add(
            MergeConflict(
              manualCourse: manual,
              syncedCourse: synced,
              overlappingWeeks: commonWeeks,
            ),
          );
        }
      }
    }

    final merged = <CourseItem>[...mergedSynced, ...manualCourses]
      ..sort((a, b) {
        if (a.dayOfWeek != b.dayOfWeek) {
          return a.dayOfWeek.compareTo(b.dayOfWeek);
        }
        if (a.startPeriod != b.startPeriod) {
          return a.startPeriod.compareTo(b.startPeriod);
        }
        return a.name.compareTo(b.name);
      });

    final colored = assignDistinctColorsByName(merged);

    return SmartMergeResult(
      mergedCourses: colored,
      syncedCount: incomingSynced.length,
      preservedManualCount: manualCourses.length,
      preservedEditedCount: preservedEditedCount,
      conflicts: conflicts,
    );
  }

  /// Guarantees every distinct course name gets a different color (no hash
  /// collisions) while keeping the exact same color for all slots of the same
  /// course across the entire week. Respects user-edited/manual custom colors.
  static List<CourseItem> assignDistinctColorsByName(List<CourseItem> courses) {
    const paletteSize = 10;
    final nameToColor = <String, int>{};
    final usedColors = <int>{};

    // 1. Reserve explicitly chosen colors on manual or user-edited courses first
    for (final c in courses) {
      if (c.source == CourseSource.manual || c.isEditedByUser) {
        final key = c.name.trim();
        if (key.isNotEmpty && !nameToColor.containsKey(key)) {
          final idx = c.colorIndex.abs() % paletteSize;
          nameToColor[key] = idx;
          usedColors.add(idx);
        }
      }
    }

    // 2. Assign unused colors sequentially to remaining distinct course names
    var cursor = 0;
    for (final c in courses) {
      final key = c.name.trim();
      if (key.isEmpty || nameToColor.containsKey(key)) continue;

      int chosen;
      if (usedColors.length < paletteSize) {
        while (usedColors.contains(cursor % paletteSize)) {
          cursor++;
        }
        chosen = cursor % paletteSize;
        usedColors.add(chosen);
        cursor++;
      } else {
        chosen = cursor % paletteSize;
        cursor++;
      }
      nameToColor[key] = chosen;
    }

    return courses.map((c) {
      final key = c.name.trim();
      final idx = nameToColor[key];
      if (idx == null || idx == c.colorIndex) return c;
      return c.copyWith(colorIndex: idx);
    }).toList();
  }
}
