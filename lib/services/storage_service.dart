import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/app_config.dart';
import '../models/timetable_state.dart';

class StorageService {
  static const String _timetableKey = 'gdbtu_timetable_data_v1';
  static const String _dismissedAnnouncementsKey =
      'gdbtu_dismissed_announcements_v1';

  Future<Set<String>> loadDismissedAnnouncementIds() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_dismissedAnnouncementsKey) ?? const [];
    return list.toSet();
  }

  Future<void> dismissAnnouncementId(String id) async {
    final clean = id.trim();
    if (clean.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_dismissedAnnouncementsKey) ?? const [];
    if (!list.contains(clean)) {
      await prefs.setStringList(_dismissedAnnouncementsKey, [...list, clean]);
    }
  }

  Future<TimetableData> loadTimetable(AppRemoteConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_timetableKey);
    if (raw == null || raw.isEmpty) {
      return TimetableData.empty(config);
    }
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return TimetableData.fromJson(map, config);
    } catch (_) {
      return TimetableData.empty(config);
    }
  }

  Future<void> saveTimetable(TimetableData data) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_timetableKey, jsonEncode(data.toJson()));
  }

  Future<void> clearTimetable() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_timetableKey);
  }
}
