import 'package:flutter_test/flutter_test.dart';
import 'package:gdbtu_kebiao/models/app_config.dart';
import 'package:gdbtu_kebiao/services/config_service.dart';
import 'package:gdbtu_kebiao/services/update_service.dart';

void main() {
  group('ConfigService.isAllowedParserUrl', () {
    test('allows https://arousx.fun/kebiao/* URLs', () {
      expect(
        ConfigService.isAllowedParserUrl('https://arousx.fun/kebiao/parser.js'),
        isTrue,
      );
      expect(
        ConfigService.isAllowedParserUrl(
          'https://arousx.fun/kebiao/v2/parser.js?v=1',
        ),
        isTrue,
      );
    });

    test('blocks http, spoofed subdomains, wrong paths, and userinfo', () {
      expect(
        ConfigService.isAllowedParserUrl('http://arousx.fun/kebiao/parser.js'),
        isFalse,
      );
      expect(
        ConfigService.isAllowedParserUrl(
          'https://arousx.fun.evil.com/kebiao/parser.js',
        ),
        isFalse,
      );
      expect(
        ConfigService.isAllowedParserUrl(
          'https://evil.com/arousx.fun/kebiao/parser.js',
        ),
        isFalse,
      );
      expect(
        ConfigService.isAllowedParserUrl('https://arousx.fun/other/parser.js'),
        isFalse,
      );
      expect(
        ConfigService.isAllowedParserUrl(
          'https://user@arousx.fun/kebiao/parser.js',
        ),
        isFalse,
      );
    });
  });

  group('UpdateService.resolveAndValidateApkUri', () {
    test('allows relative paths and trusted https://arousx.fun APK URLs', () {
      final rel = UpdateService.resolveAndValidateApkUri('./gdbtu-kebiao.apk');
      expect(rel?.toString(), 'https://arousx.fun/kebiao/gdbtu-kebiao.apk');

      final abs = UpdateService.resolveAndValidateApkUri(
        'https://arousx.fun/kebiao/releases/v1.0.3.apk',
      );
      expect(abs?.host, 'arousx.fun');
    });

    test('blocks http, spoofed domains, and external hosts', () {
      expect(
        UpdateService.resolveAndValidateApkUri(
          'http://arousx.fun/kebiao/gdbtu-kebiao.apk',
        ),
        isNull,
      );
      expect(
        UpdateService.resolveAndValidateApkUri(
          'https://arousx.fun.evil.com/kebiao/gdbtu-kebiao.apk',
        ),
        isNull,
      );
      expect(
        UpdateService.resolveAndValidateApkUri('https://evil.com/a.apk'),
        isNull,
      );
      expect(
        UpdateService.resolveAndValidateApkUri(
          'https://user@arousx.fun/kebiao/a.apk',
        ),
        isNull,
      );
    });
  });

  group('AnnouncementConfig active & expiry logic', () {
    test('checks non-empty id/content and expiresAt boundary', () {
      const active = AnnouncementConfig(
        id: '2026-12-15-exam',
        title: '期末周提示',
        content: '请刷新课表',
        level: 'warning',
        expiresAt: '2026-12-20T23:59:59+08:00',
      );
      expect(
        active.isActiveAt(DateTime.parse('2026-12-12T12:00:00+08:00')),
        isTrue,
      );
      expect(
        active.isActiveAt(DateTime.parse('2026-12-21T00:00:00+08:00')),
        isFalse,
      );

      const empty = AnnouncementConfig(id: '', title: '', content: '');
      expect(empty.isActiveAt(DateTime.now()), isFalse);
    });
  });

  group('ConfigService.shouldUseRemoteParser', () {
    const bundled = "/* Version: 2026.12.15.1 */ window.__GDBTU_PARSER__ = { version: '2026.12.15.1', parseKingoExamDocument };";

    test('rejects stale remote parser missing exam support or with older version', () {
      const staleOld = "/* Version: 2026.12.10.2 */ window.__GDBTU_PARSER__ = { version: '2026.12.10.2' };";
      const olderWithExam = "/* Version: 2026.12.14.1 */ window.__GDBTU_PARSER__ = { version: '2026.12.14.1', parseKingoExamDocument };";

      expect(
        ConfigService.shouldUseRemoteParser(
          remoteScript: staleOld,
          bundledScript: bundled,
        ),
        isFalse,
      );
      expect(
        ConfigService.shouldUseRemoteParser(
          remoteScript: olderWithExam,
          bundledScript: bundled,
        ),
        isFalse,
      );
    });

    test('accepts remote parser when version >= bundled and exam capable', () {
      const newerRemote = "/* Version: 2026.12.20.1 */ window.__GDBTU_PARSER__ = { version: '2026.12.20.1', parseKingoExamDocument };";
      expect(
        ConfigService.shouldUseRemoteParser(
          remoteScript: newerRemote,
          bundledScript: bundled,
        ),
        isTrue,
      );
    });
  });
}
