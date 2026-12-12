import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'native_bridge.dart';

class ReleaseInfo {
  final String appName;
  final String version;
  final int versionCode;
  final String buildDate;
  final String apkUrl;
  final String downloadFilename;
  final List<String> notes;
  final int? apkSizeBytes;
  final String? apkSha256;

  const ReleaseInfo({
    required this.appName,
    required this.version,
    required this.versionCode,
    required this.buildDate,
    required this.apkUrl,
    required this.downloadFilename,
    required this.notes,
    this.apkSizeBytes,
    this.apkSha256,
  });

  String get sizeLabel {
    final b = apkSizeBytes;
    if (b == null || b <= 0) return 'Android 安装包';
    final mb = b / (1024 * 1024);
    return mb >= 1 ? '${mb.toStringAsFixed(1)} MB' : '${(b / 1024).round()} KB';
  }
}

class UpdateCheckResult {
  final LocalAppInfo localInfo;
  final ReleaseInfo? remote;
  final bool hasUpdate;
  final String? error;

  const UpdateCheckResult({
    required this.localInfo,
    this.remote,
    required this.hasUpdate,
    this.error,
  });
}

class UpdateService {
  static const String _trustedHost = 'arousx.fun';
  static const String _releaseBase = 'https://arousx.fun/kebiao/';
  static const String _releaseJsonUrl = 'https://arousx.fun/kebiao/release.json';

  @visibleForTesting
  static bool isAllowedApkUri(Uri uri) {
    return uri.scheme == 'https' &&
        uri.userInfo.isEmpty &&
        uri.host.toLowerCase() == _trustedHost;
  }

  @visibleForTesting
  static Uri? resolveAndValidateApkUri(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return null;
    final parsed = Uri.tryParse(trimmed);
    if (parsed == null) return null;
    final resolved = Uri.parse(_releaseBase).resolveUri(parsed);
    if (!isAllowedApkUri(resolved)) return null;
    return resolved;
  }

  static int _compareSemver(String a, String b) {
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

  static Future<UpdateCheckResult> checkForUpdate() async {
    final local = await NativeBridge.getAppInfo();
    try {
      final uri = Uri.parse(
        '$_releaseJsonUrl?t=${DateTime.now().millisecondsSinceEpoch}',
      );
      final resp = await http.get(uri).timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) {
        return UpdateCheckResult(
          localInfo: local,
          hasUpdate: false,
          error: '检查更新失败（HTTP ${resp.statusCode}）',
        );
      }

      final map = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      final version = (map['version'] as String?)?.trim() ?? '1.0.0';
      final versionCode = (map['versionCode'] as num?)?.toInt() ?? 1;
      final rawApkUrl = (map['apkUrl'] as String?)?.trim() ?? './gdbtu-kebiao.apk';
      final resolvedApkUri = resolveAndValidateApkUri(rawApkUrl);
      if (resolvedApkUri == null) {
        return UpdateCheckResult(
          localInfo: local,
          hasUpdate: false,
          error: '更新地址不受信任，已拦截',
        );
      }
      final resolvedApk = resolvedApkUri.toString();
      final rawSha256 = (map['apkSha256'] as String?)?.trim().toLowerCase();
      final apkSha256 =
          (rawSha256 != null && RegExp(r'^[0-9a-f]{64}$').hasMatch(rawSha256))
              ? rawSha256
              : null;
      final notes = ((map['notes'] as List<dynamic>?) ?? const [])
          .map((e) => e.toString())
          .toList();

      int? sizeBytes;
      bool apkExists = true;
      try {
        final head = await http
            .head(Uri.parse(resolvedApk))
            .timeout(const Duration(seconds: 5));
        apkExists = head.statusCode >= 200 && head.statusCode < 400;
        final lenHeader = head.headers['content-length'];
        if (lenHeader != null) {
          sizeBytes = int.tryParse(lenHeader);
        }
      } catch (_) {
        // Ignore HEAD failures; download step will verify cleanly
      }

      final remote = ReleaseInfo(
        appName: (map['appName'] as String?) ?? 'GClass 课刻',
        version: version,
        versionCode: versionCode,
        buildDate: (map['buildDate'] as String?) ?? '',
        apkUrl: resolvedApk,
        downloadFilename:
            (map['downloadFilename'] as String?) ?? 'GClass-v$version.apk',
        notes: notes,
        apkSizeBytes: sizeBytes,
        apkSha256: apkSha256,
      );

      final newer = (remote.versionCode > local.versionCode) ||
          (remote.versionCode == local.versionCode &&
              _compareSemver(remote.version, local.versionName) > 0);

      if (newer && !apkExists) {
        return UpdateCheckResult(
          localInfo: local,
          remote: remote,
          hasUpdate: false,
          error: '服务器上的安装包正在同步中，请稍后再试',
        );
      }

      return UpdateCheckResult(
        localInfo: local,
        remote: remote,
        hasUpdate: newer,
      );
    } catch (_) {
      return UpdateCheckResult(
        localInfo: local,
        hasUpdate: false,
        error: '网络不可用，无法连接更新服务器',
      );
    }
  }

  /// Streams the APK into the app's private cache directory and returns the saved file path.
  static Future<String> downloadApk(
    ReleaseInfo release, {
    required void Function(int received, int total) onProgress,
  }) async {
    if (kIsWeb) {
      throw UnsupportedError('Web 预览环境不支持直接安装 APK');
    }
    final apkUri = Uri.tryParse(release.apkUrl);
    if (apkUri == null || !isAllowedApkUri(apkUri)) {
      throw StateError('更新地址不受信任，已拦截');
    }
    final local = await NativeBridge.getAppInfo();
    if (local.cacheDir.isEmpty) {
      throw StateError('无法获取本机缓存目录');
    }

    final updatesDir = Directory('${local.cacheDir}/updates');
    if (!await updatesDir.exists()) {
      await updatesDir.create(recursive: true);
    }

    final outFile = File('${updatesDir.path}/gclass_v${release.versionCode}.apk');
    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(release.apkUrl));
      final response = await client.send(request).timeout(
            const Duration(seconds: 25),
          );
      if (response.statusCode != 200) {
        throw HttpException('下载失败（HTTP ${response.statusCode}）');
      }

      final total = response.contentLength ?? release.apkSizeBytes ?? 0;
      var received = 0;
      final sink = outFile.openWrite();
      try {
        await for (final chunk in response.stream) {
          sink.add(chunk);
          received += chunk.length;
          onProgress(received, total);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      final savedLen = await outFile.length();
      if (savedLen < 100 * 1024) {
        if (await outFile.exists()) {
          await outFile.delete();
        }
        throw StateError('下载文件不完整，请重试');
      }

      final expectedSha = release.apkSha256?.trim().toLowerCase();
      if (expectedSha != null && expectedSha.isNotEmpty) {
        final digest = await sha256.bind(outFile.openRead()).first;
        if (digest.toString().toLowerCase() != expectedSha) {
          if (await outFile.exists()) {
            await outFile.delete();
          }
          throw StateError('安装包完整性校验失败，请重试');
        }
      }
      return outFile.path;
    } finally {
      client.close();
    }
  }
}
