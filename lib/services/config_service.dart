import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/app_config.dart';

class ConfigService {
  static const String remoteConfigUrl = 'https://arousx.fun/kebiao/config.json';
  static const String _trustedHost = 'arousx.fun';
  static const String _trustedPathPrefix = '/kebiao/';
  static const String _cachedConfigKey = 'remote_config_json_v1';
  static const String _cachedParserKey = 'remote_parser_js_v1';

  @visibleForTesting
  static bool isAllowedParserUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) return false;
    return uri.scheme == 'https' &&
        uri.userInfo.isEmpty &&
        uri.host.toLowerCase() == _trustedHost &&
        uri.path.startsWith(_trustedPathPrefix);
  }

  /// Loads cached remote config if available, otherwise bundled asset config.
  /// Always succeeds offline in milliseconds.
  Future<AppRemoteConfig> loadInitialConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(_cachedConfigKey);
    if (cached != null && cached.isNotEmpty) {
      try {
        return AppRemoteConfig.fromJson(
          jsonDecode(cached) as Map<String, dynamic>,
        );
      } catch (_) {
        // Fallback to bundled asset
      }
    }
    final bundled = await rootBundle.loadString('assets/config/config.json');
    return AppRemoteConfig.fromJson(
      jsonDecode(bundled) as Map<String, dynamic>,
    );
  }

  @visibleForTesting
  static String extractParserVersion(String script) {
    final m = RegExp(r"version\s*:\s*['\x22](\d+(?:\.\d+)*)['\x22]")
        .firstMatch(script);
    if (m != null) return m.group(1)!;
    final header =
        RegExp(r'Version:\s*(\d+(?:\.\d+)*)').firstMatch(script);
    return header?.group(1) ?? '0';
  }

  @visibleForTesting
  static int compareDotVersions(String a, String b) {
    final pa = a.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final pb = b.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final len = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 0; i < len; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return 0;
  }

  @visibleForTesting
  static bool shouldUseRemoteParser({
    required String remoteScript,
    required String bundledScript,
  }) {
    if (!remoteScript.contains('__GDBTU_PARSER__')) return false;
    if (bundledScript.contains('parseKingoExamDocument') &&
        !remoteScript.contains('parseKingoExamDocument')) {
      return false;
    }
    final remoteVer = extractParserVersion(remoteScript);
    final bundledVer = extractParserVersion(bundledScript);
    return compareDotVersions(remoteVer, bundledVer) >= 0;
  }

  /// Loads cached remote parser.js ONLY if it is at least as new and capable
  /// as the bundled asset parser.js (preventing stale remote hotfix scripts from
  /// overriding new client features such as exam schedule scraping).
  Future<String> loadParserScript() async {
    final bundled = await rootBundle.loadString('assets/config/parser.js');
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(_cachedParserKey);
    if (cached != null &&
        shouldUseRemoteParser(remoteScript: cached, bundledScript: bundled)) {
      return cached;
    }
    return bundled;
  }

  /// Silently checks https://arousx.fun/kebiao/config.json & parser.js.
  /// Never uploads any student data. Returns updated config if successful.
  Future<AppRemoteConfig?> refreshRemoteConfig() async {
    try {
      final res = await http
          .get(Uri.parse(remoteConfigUrl))
          .timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;

      final decoded = utf8.decode(res.bodyBytes);
      final map = jsonDecode(decoded) as Map<String, dynamic>;
      final config = AppRemoteConfig.fromJson(map);
      if (config.bellSchedule.isEmpty) return null;

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cachedConfigKey, decoded);

      // Also fetch latest parser.js over HTTPS from trusted host/path only
      final parserUrl = config.urls.parserScriptUrl;
      if (isAllowedParserUrl(parserUrl)) {
        try {
          final jsRes = await http
              .get(Uri.parse(parserUrl))
              .timeout(const Duration(seconds: 6));
          if (jsRes.statusCode == 200) {
            final jsBody = utf8.decode(jsRes.bodyBytes);
            final bundled =
                await rootBundle.loadString('assets/config/parser.js');
            if (shouldUseRemoteParser(
                remoteScript: jsBody, bundledScript: bundled)) {
              await prefs.setString(_cachedParserKey, jsBody);
            }
          }
        } catch (_) {
          // Keep cached or bundled parser.js
        }
      }

      return config;
    } catch (_) {
      return null;
    }
  }
}
