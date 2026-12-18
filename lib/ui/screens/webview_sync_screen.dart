import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../../models/app_config.dart';
import '../../models/course.dart';
import '../../models/exam_data.dart';
import '../../services/credential_service.dart';
import '../widgets/earth_loader.dart';
import '../widgets/metaballs_loading.dart';

enum SyncMode {
  timetableOnly,
  examOnly,
  all,
}

class SyncPayload {
  final List<CourseItem> courses;
  final List<UnslottedCourse> unslottedCourses;
  final String? semesterName;
  final String? semesterStartMonday;
  final int? totalWeeks;
  final bool hasTimetablePayload;
  final List<ExamItem>? exams;
  final List<ExamSemesterOption>? examSemesters;
  final bool hasExamPayload;

  const SyncPayload({
    this.courses = const [],
    this.unslottedCourses = const [],
    this.semesterName,
    this.semesterStartMonday,
    this.totalWeeks,
    this.hasTimetablePayload = true,
    this.exams,
    this.examSemesters,
    this.hasExamPayload = false,
  });
}

class WebViewSyncScreen extends StatefulWidget {
  final AppRemoteConfig config;
  final String parserScript;
  final bool isRefreshMode;
  final SyncMode syncMode;

  const WebViewSyncScreen({
    super.key,
    required this.config,
    required this.parserScript,
    this.isRefreshMode = false,
    this.syncMode = SyncMode.all,
  });

  @override
  State<WebViewSyncScreen> createState() => _WebViewSyncScreenState();
}

class _WebViewSyncScreenState extends State<WebViewSyncScreen> {
  InAppWebViewController? _controller;
  Timer? _probeTimer;
  Timer? _slowFallbackTimer;

  String _statusTitle = '正在连接教务系统';
  String _statusSubtitle = '全程在本机后台解析，不上传账号密码';
  bool _hideWebViewWithMetaBalls = true;
  bool _userForcedWebViewVisible = false;
  bool _showSlowFallbackButton = false;
  bool _syncCompleted = false;
  bool _unmountWebView = false;
  bool _isExitingCover = false;
  bool _finished = false;
  bool _isProbing = false;
  double _loadProgress = 0;

  String? _detectedSemesterName;
  String? _detectedStartMonday;
  int? _detectedTotalWeeks;
  List<CourseItem>? _pendingCourses;
  List<UnslottedCourse>? _pendingUnslotted;

  String? _lastRedirectedTarget;
  DateTime? _lastRedirectAt;
  int _waitingHomepageTicks = 0;

  final CredentialService _credentialService = const CredentialService();
  bool _rememberCredentials = true;
  bool _autoLoginAttempted = false;
  bool _autoLoginInProgress = false;
  DateTime? _autoLoginSubmittedAt;
  String? _pendingCapturedUsername;
  String? _pendingCapturedPassword;
  bool _credentialsCommitted = false;
  bool _hasLeftLoginStage = false;

  String get _modeJsName => switch (widget.syncMode) {
        SyncMode.timetableOnly => 'timetable',
        SyncMode.examOnly => 'exam',
        SyncMode.all => 'all',
      };

  String get _initialUrl => widget.isRefreshMode
      ? (widget.config.urls.pcCasLoginUrl.isNotEmpty
          ? widget.config.urls.pcCasLoginUrl
          : widget.config.urls.entryUrl)
      : widget.config.urls.entryUrl;

  @override
  void initState() {
    super.initState();
    _statusTitle = switch (widget.syncMode) {
      SyncMode.examOnly => '正在连接教务系统查询考试安排',
      SyncMode.all =>
        widget.isRefreshMode ? '正在后台同步课表与考试' : '正在连接统一身份认证',
      SyncMode.timetableOnly =>
        widget.isRefreshMode ? '正在后台刷新课表' : '正在连接统一身份认证',
    };
    _statusSubtitle = widget.syncMode == SyncMode.examOnly
        ? '只查询本学期考试轮次，通常 2~4 秒完成'
        : '全程在本机后台解析，不上传账号密码';
    _loadCredentialPreference();
    if (kIsWeb) {
      _runWebPreviewDemoSync();
    } else {
      _armSlowFallbackTimer();
    }
  }

  /// On Flutter Web (VS Code Chrome preview), cross-origin iframes cannot scrape
  /// vpn.gdbtu.edu.cn directly, so we play the full real MetaBalls -> green
  /// checkmark flow and return realistic GDBTU preview data for UI testing.
  Future<void> _runWebPreviewDemoSync() async {
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    if (!mounted || _finished) return;
    setState(() {
      _statusTitle = '已识别当前第 15 周';
      _statusSubtitle = 'Chrome 预览模式：正在载入模拟课表...';
    });
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    if (!mounted || _finished) return;
    _finished = true;
    setState(() {
      _syncCompleted = true;
      _statusTitle = '同步完成';
      _statusSubtitle = '已载入 8 条模拟排课（真机 APK 将连接学校真实教务）';
    });
    await Future<void>.delayed(const Duration(milliseconds: 1050));
    if (!mounted) return;
    final allWeeks = List.generate(18, (i) => i + 1);
    final demoCourses = [
      CourseItem.fromParserJson({
        'name': '前端开发技术（JsJq）',
        'teacher': '郭源',
        'dayOfWeek': 1,
        'startPeriod': 1,
        'endPeriod': 2,
        'weeks': allWeeks,
        'weeksText': '1-18周',
        'location': '明辨楼302 软件体系架构设计实训室',
        'courseType': '初修',
        'credits': '4.0',
      }),
      CourseItem.fromParserJson({
        'name': '前端开发技术（JsJq）',
        'teacher': '郭源',
        'dayOfWeek': 1,
        'startPeriod': 3,
        'endPeriod': 4,
        'weeks': allWeeks,
        'weeksText': '1-18周',
        'location': '明辨楼302 软件体系架构设计实训室',
        'courseType': '初修',
        'credits': '4.0',
      }),
      CourseItem.fromParserJson({
        'name': '高等数学A（一）',
        'teacher': '梁拯',
        'dayOfWeek': 1,
        'startPeriod': 3,
        'endPeriod': 4,
        'weeks': allWeeks,
        'weeksText': '1-18周',
        'location': '致知楼410',
        'courseType': '重修',
        'credits': '4.0',
      }),
      CourseItem.fromParserJson({
        'name': '大学英语（三）',
        'teacher': '赵老师',
        'dayOfWeek': 1,
        'startPeriod': 5,
        'endPeriod': 6,
        'weeks': allWeeks,
        'weeksText': '1-18周',
        'location': '信义楼304',
        'courseType': '初修',
        'credits': '3.0',
      }),
      CourseItem.fromParserJson({
        'name': '马克思主义基本原理',
        'teacher': '李老师',
        'dayOfWeek': 2,
        'startPeriod': 1,
        'endPeriod': 2,
        'weeks': allWeeks,
        'weeksText': '1-18周',
        'location': '致知楼205',
        'courseType': '初修',
        'credits': '3.0',
      }),
      CourseItem.fromParserJson({
        'name': '数据结构与算法分析',
        'teacher': '陈老师',
        'dayOfWeek': 2,
        'startPeriod': 3,
        'endPeriod': 4,
        'weeks': allWeeks,
        'weeksText': '1-18周',
        'location': '明辨楼404 信息安全实训室',
        'courseType': '初修',
        'credits': '4.0',
      }),
      CourseItem.fromParserJson({
        'name': '高等数学A（一）',
        'teacher': '梁拯',
        'dayOfWeek': 4,
        'startPeriod': 3,
        'endPeriod': 4,
        'weeks': allWeeks,
        'weeksText': '1-18周',
        'location': '信义楼405',
        'courseType': '重修',
        'credits': '4.0',
      }),
      CourseItem.fromParserJson({
        'name': '大学英语（三）',
        'teacher': '赵老师',
        'dayOfWeek': 5,
        'startPeriod': 1,
        'endPeriod': 2,
        'weeks': allWeeks,
        'weeksText': '1-18周',
        'location': '信义楼304',
        'courseType': '初修',
        'credits': '3.0',
      }),
    ];
    Navigator.of(context).pop(
      SyncPayload(
        courses: widget.syncMode == SyncMode.examOnly ? const [] : demoCourses,
        unslottedCourses: widget.syncMode == SyncMode.examOnly
            ? const []
            : const [
                UnslottedCourse(
                  name: '大学美育',
                  courseCode: '0006210',
                  credits: '1.0',
                  timeLocation: '1-16周',
                ),
              ],
        semesterName: '2026-2027学年第一学期',
        semesterStartMonday: '2026-08-31',
        totalWeeks: 20,
        hasTimetablePayload: widget.syncMode != SyncMode.examOnly,
        hasExamPayload: widget.syncMode != SyncMode.timetableOnly,
        examSemesters: const [
          ExamSemesterOption(code: '20260', name: '2026-2027学年第一学期'),
          ExamSemesterOption(code: '20251', name: '2025-2026学年第二学期'),
        ],
        exams: widget.syncMode == SyncMode.timetableOnly
            ? null
            : const [
                ExamItem(
                  id: '20260|2|0322001|2027-01-05|10:00',
                  semesterCode: '20260',
                  semesterName: '2026-2027学年第一学期',
                  roundCode: '2',
                  roundName: '2026-2027学年第一学期期末考试',
                  courseCode: '0322001',
                  courseName: '计算机组成原理',
                  credits: '3.0',
                  rawTime: '2027-01-05(19周 星期二)10:00-11:40',
                  date: '2027-01-05',
                  weekText: '19周',
                  weekdayText: '星期二',
                  startTime: '10:00',
                  endTime: '11:40',
                  location: '大旺校区 教学楼 教学楼4-402',
                  campus: '大旺校区',
                  room: '教学楼4-402',
                  seatNo: '21',
                ),
                ExamItem(
                  id: '20251|2|0325366|2026-07-07|08:40',
                  semesterCode: '20251',
                  semesterName: '2025-2026学年第二学期',
                  roundCode: '2',
                  roundName: '2025-2026学年第二学期期末考试',
                  courseCode: '0325366',
                  courseName: 'Web前端开发技术（HTML5）',
                  credits: '4.0',
                  rawTime: '2026-07-07(19周 星期二)08:40-09:40',
                  date: '2026-07-07',
                  weekText: '19周',
                  weekdayText: '星期二',
                  startTime: '08:40',
                  endTime: '09:40',
                  location: '大旺校区 孵化器楼六幢 孵化器楼6-407',
                  campus: '大旺校区',
                  room: '孵化器楼6-407',
                  seatNo: '22',
                ),
              ],
      ),
    );
  }

  @override
  void dispose() {
    _probeTimer?.cancel();
    _slowFallbackTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadCredentialPreference() async {
    final enabled = await _credentialService.isRememberEnabled();
    if (mounted) {
      setState(() => _rememberCredentials = enabled);
    }
  }

  Future<void> _commitPendingCredentials() async {
    if (!_rememberCredentials || _credentialsCommitted) return;
    final u = _pendingCapturedUsername?.trim() ?? '';
    final p = _pendingCapturedPassword ?? '';
    if (u.isEmpty || p.isEmpty) return;
    _credentialsCommitted = true;
    await _credentialService.saveCredentials(username: u, password: p);
  }

  static const String _casDomHelperJs = '''
  const isVisible = function(el) {
    if (!el) return false;
    const style = window.getComputedStyle(el);
    if (style.display === 'none' || style.visibility === 'hidden') return false;
    return !!(el.offsetWidth || el.offsetHeight || el.getClientRects().length);
  };
  const findVisibleInputs = function() {
    const pws = Array.from(document.querySelectorAll('input[type="password"]'))
      .filter(function(el) { return !el.disabled && isVisible(el); });
    const pw = pws[0];
    if (!pw) return null;
    const scope = pw.closest('form') || document;
    const textInputs = Array.from(scope.querySelectorAll(
      'input:not([type="hidden"]):not([type="password"]):not([type="button"]):not([type="submit"]):not([type="checkbox"]):not([type="radio"])'
    )).filter(function(el) {
      const meta = ((el.id || '') + ' ' + (el.name || '') + ' ' + (el.placeholder || '')).toLowerCase();
      return isVisible(el) && !/captcha|验证码|dyncode|动态/.test(meta);
    });
    const user = textInputs.find(function(el) {
      const meta = ((el.id || '') + ' ' + (el.name || '') + ' ' + (el.placeholder || '')).toLowerCase();
      return /user|account|netid|学|工/.test(meta);
    }) || textInputs[0];
    if (!user) return null;
    return { user: user, pw: pw, scope: scope };
  };
  const findLoginBtn = function(scope) {
    const root = scope || document;
    const direct = root.querySelector(
      'input[name="button"], #login-submit, button[type="submit"], input[type="submit"], .login-btn, input.el-button--primary, button.el-button--primary'
    );
    if (direct && isVisible(direct)) return direct;
    return Array.from(root.querySelectorAll('button, input[type="button"], input[type="submit"], .el-button'))
      .find(function(b) {
        return isVisible(b) && /登录|login/i.test((b.innerText || b.value || '').trim());
      }) || null;
  };
''';

  Future<void> _injectCasCredentialCaptureHook() async {
    final controller = _controller;
    if (controller == null || kIsWeb || !_rememberCredentials) return;
    await controller.evaluateJavascript(source: '''
(function() {
  if (window.__gdbtuCredHooked) return;
  $_casDomHelperJs
  if (!findVisibleInputs()) return;
  window.__gdbtuCredHooked = true;
  const send = function(commit) {
    const found = findVisibleInputs();
    if (!found) return;
    const u = (found.user.value || '').trim();
    const p = found.pw.value || '';
    if (u && p && window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
      window.flutter_inappwebview.callHandler('onCasCredentialsCaptured', {
        username: u,
        password: p,
        commit: Boolean(commit)
      });
    }
  };
  document.addEventListener('input', function() { send(false); }, true);
  document.addEventListener('change', function() { send(false); }, true);
  document.addEventListener('submit', function() { send(true); }, true);
  document.addEventListener('keydown', function(e) {
    if (e.key === 'Enter' || e.keyCode === 13) send(true);
  }, true);
  document.addEventListener('click', function(e) {
    const target = e.target;
    if (!target || !target.closest) return;
    const btn = target.closest('button, input[type="button"], input[type="submit"], .el-button, [name="button"], .login-btn, [role="button"]');
    if (btn) send(true);
  }, true);
})();
''');
  }

  Future<void> _handleLoginRequiredStage() async {
    final currentUri = await _controller?.getUrl();
    if (!_isAllowedNavigationUri(currentUri)) return;
    final path = currentUri!.path;
    final isCasPath = path.contains('/cas/') ||
        path.contains(widget.config.urls.casLoginMarker) ||
        !path.startsWith('/http');
    if (!isCasPath) return;

    await _injectCasCredentialCaptureHook();

    if (_rememberCredentials && !_autoLoginAttempted && !_autoLoginInProgress) {
      _autoLoginInProgress = true;
      try {
        final creds = await _credentialService.loadCredentials();
        if (creds != null && _controller != null && mounted && !_finished) {
          final res = await _controller!.evaluateJavascript(source: '''
(function(u, p) {
  $_casDomHelperJs
  const found = findVisibleInputs();
  if (!found) return 'NO_FORM';
  const errSelectors = '#loginError1, #loginError2, #msg, .errors, .alert-danger, .error-msg, #errormsg, .tip-err, .el-message--error, .el-form-item__error';
  const hasErr = Array.from(document.querySelectorAll(errSelectors)).some(function(el) {
    const t = (el.innerText || el.textContent || '').trim();
    return isVisible(el) && t.length > 0 && /错误|失败|锁定|无效|验证码|过期|异常/.test(t);
  });
  if (hasErr) return 'HAS_ERROR';
  const captcha = Array.from(found.scope.querySelectorAll('input[name*="captcha" i], #captcha, input[name*="code" i]:not([type="hidden"])'))
    .find(function(el) { return isVisible(el); });
  if (captcha) return 'HAS_CAPTCHA';

  const setVal = function(el, val) {
    const proto = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value');
    if (proto && proto.set) proto.set.call(el, val);
    else el.value = val;
    el.dispatchEvent(new Event('input', { bubbles: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
  };
  setVal(found.user, u);
  setVal(found.pw, p);

  const btn = findLoginBtn(found.scope) || findLoginBtn(document);
  if (btn) {
    window.setTimeout(function() { btn.click(); }, 120);
    return 'SUBMITTED';
  }
  if (found.scope && typeof found.scope.submit === 'function') {
    found.scope.submit();
    return 'SUBMITTED';
  }
  return 'NO_BUTTON';
})(${jsonEncode(creds.username)}, ${jsonEncode(creds.password)})
''');
          if (!mounted || _finished) return;
          if (res == 'SUBMITTED') {
            _autoLoginAttempted = true;
            _autoLoginSubmittedAt = DateTime.now();
            setState(() {
              _statusTitle = '正在使用本机加密凭据自动登录';
              _statusSubtitle = '学号 ${creds.maskedUsername} · 仅本机 Keystore 加密存储';
            });
            return;
          }
          if (res == 'HAS_ERROR' || res == 'HAS_CAPTCHA') {
            _autoLoginAttempted = true;
            _autoLoginSubmittedAt = null;
            setState(() {
              _hideWebViewWithMetaBalls = false;
              _userForcedWebViewVisible = false;
              _statusTitle = '请确认账号密码或输入验证码后登录';
            });
            return;
          }
        }
      } finally {
        _autoLoginInProgress = false;
      }
    }

    // Hold cover briefly (~4s) right after auto-submit so CAS 500ms delay + redirect won't flicker
    if (_autoLoginSubmittedAt != null &&
        DateTime.now().difference(_autoLoginSubmittedAt!).inMilliseconds < 4000) {
      final hasBlocker = await _controller?.evaluateJavascript(source: '''
(function() {
  $_casDomHelperJs
  const errSelectors = '#loginError1, #loginError2, #msg, .errors, .alert-danger, .error-msg, #errormsg, .tip-err, .el-message--error, .el-form-item__error';
  const hasErr = Array.from(document.querySelectorAll(errSelectors)).some(function(el) {
    const t = (el.innerText || el.textContent || '').trim();
    return isVisible(el) && t.length > 0 && /错误|失败|锁定|无效|验证码|过期|异常/.test(t);
  });
  const captcha = Array.from(document.querySelectorAll('input[name*="captcha" i], #captcha, input[name*="code" i]:not([type="hidden"])'))
    .find(function(el) { return isVisible(el); });
  return Boolean(hasErr || captcha);
})()
''');
      if (hasBlocker != true) {
        return;
      }
      _autoLoginSubmittedAt = null;
    }

    if (_hideWebViewWithMetaBalls && mounted) {
      setState(() {
        _hideWebViewWithMetaBalls = false;
        _userForcedWebViewVisible = false;
        _statusTitle = widget.isRefreshMode
            ? '登录态已过期，请重新登录统一身份认证'
            : '请登录统一身份认证，登录后后台自动同步';
      });
    }
  }

  void _armSlowFallbackTimer() {
    _slowFallbackTimer?.cancel();
    _showSlowFallbackButton = false;
    final delaySec = widget.syncMode == SyncMode.examOnly ? 15 : 12;
    _slowFallbackTimer = Timer(Duration(seconds: delaySec), () {
      if (mounted && _hideWebViewWithMetaBalls && !_finished) {
        setState(() => _showSlowFallbackButton = true);
      }
    });
  }

  bool _isAllowedHost(WebUri? uri) {
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    return widget.config.urls.allowedScriptHosts
        .any((allowed) => host == allowed.toLowerCase());
  }

  bool _isAllowedNavigationUri(WebUri? uri) {
    if (uri == null) return false;
    return uri.scheme.toLowerCase() == 'https' &&
        uri.userInfo.isEmpty &&
        _isAllowedHost(uri);
  }

  void _startPolling() {
    _probeTimer?.cancel();
    _probeTimer = Timer.periodic(
      const Duration(milliseconds: 300),
      (_) => _probePage(),
    );
  }

  Future<void> _navigateOnce(String url, String title, String subtitle) async {
    final targetUri = WebUri(url);
    if (!_isAllowedNavigationUri(targetUri)) return;
    final now = DateTime.now();
    if (_lastRedirectedTarget == url &&
        _lastRedirectAt != null &&
        now.difference(_lastRedirectAt!).inSeconds < 5) {
      return;
    }
    _lastRedirectedTarget = url;
    _lastRedirectAt = now;
    if (mounted) {
      setState(() {
        _hideWebViewWithMetaBalls = true;
        _statusTitle = title;
        _statusSubtitle = subtitle;
      });
    }
    await _controller?.loadUrl(urlRequest: URLRequest(url: targetUri));
  }

  Future<void> _completeAndPop(
    SyncPayload payload, {
    required String subtitle,
  }) async {
    _finished = true;
    _probeTimer?.cancel();
    _slowFallbackTimer?.cancel();

    // Blank the DOM and completely unmount the Android PlatformView WebView
    // immediately when the green checkmark appears (950ms BEFORE pop()),
    // so the route exit animation never flashes the school portal page.
    final activeController = _controller;
    _controller = null;
    if (activeController != null) {
      try {
        await activeController.evaluateJavascript(
          source:
              "document.documentElement.style.visibility='hidden';document.documentElement.style.background='#0E1117';",
        );
      } catch (_) {}
    }

    if (mounted) {
      HapticFeedback.mediumImpact();
      setState(() {
        _hideWebViewWithMetaBalls = true;
        _userForcedWebViewVisible = false;
        _showSlowFallbackButton = false;
        _unmountWebView = true;
        _syncCompleted = true;
        _statusTitle = '同步完成';
        _statusSubtitle = subtitle;
      });
      await Future<void>.delayed(const Duration(milliseconds: 950));
    }

    if (mounted) {
      Navigator.of(context).pop(payload);
    }
  }

  Future<void> _probePage({bool manualTrigger = false}) async {
    if (_finished || _controller == null || _isProbing) return;
    _isProbing = true;
    try {
      final currentUri =
          await _controller!.getUrl().timeout(const Duration(seconds: 3));
      if (!_isAllowedHost(currentUri)) {
        debugPrint('[KebiaoSync] skip host: ${currentUri?.host}');
        return;
      }

      final hasParser = await _controller!
          .evaluateJavascript(
            source:
                "Boolean(window.__GDBTU_PARSER__ && typeof window.__GDBTU_PARSER__.probeWebViewState === 'function')",
          )
          .timeout(const Duration(seconds: 3));
      if (hasParser != true) {
        await _controller!
            .evaluateJavascript(source: widget.parserScript)
            .timeout(const Duration(seconds: 4));
      }

      final configJson = jsonEncode(widget.config.toJson());
      final modeJson = jsonEncode(_modeJsName);
      final rawResult = await _controller!
          .evaluateJavascript(
            source:
                'JSON.stringify(window.__GDBTU_PARSER__.probeWebViewState($configJson, $modeJson))',
          )
          .timeout(const Duration(seconds: 3));
      if (rawResult == null || rawResult is! String) {
        debugPrint('[KebiaoSync] null rawResult on ${currentUri?.path}');
        return;
      }

      final state = jsonDecode(rawResult) as Map<String, dynamic>;
      final stage = state['stage'] as String? ?? 'LOADING';
      debugPrint(
        '[KebiaoSync] stage=$stage path=${currentUri?.path} prog=${state['progress'] ?? ''}',
      );

      if (!mounted || _finished) return;

      if (stage != 'LOGIN_REQUIRED' && stage != 'LOADING') {
        _hasLeftLoginStage = true;
        _autoLoginSubmittedAt = null;
        await _commitPendingCredentials();
      }

      switch (stage) {
        case 'LOGIN_REQUIRED':
          _hasLeftLoginStage = false;
          await _handleLoginRequiredStage();
          break;

        case 'NAVIGATE':
          final target = state['url'] as String?;
          if (target != null && target.isNotEmpty) {
            _armSlowFallbackTimer();
            await _navigateOnce(
              target,
              '登录成功，正在进入教务系统',
              '已切入后台同步，无需任何手动操作',
            );
          }
          break;

        case 'CALENDAR_READY_NAVIGATE':
          final cal = state['calendar'] as Map<String, dynamic>?;
          if (cal != null) {
            _detectedStartMonday = cal['startMonday'] as String?;
            _detectedTotalWeeks = (cal['totalWeeks'] as num?)?.toInt();
            _detectedSemesterName = cal['semesterName'] as String?;
          }
          final wk = cal?['currentWeek'];
          final target = state['url'] as String?;
          setState(() {
            _hideWebViewWithMetaBalls = true;
            _statusTitle = wk != null ? '已识别当前第 $wk 周' : '已读取本学期校历';
            _statusSubtitle = '正在后台拉取整学期课程表...';
          });
          if (target != null && target.isNotEmpty) {
            await _navigateOnce(
              target,
              _statusTitle,
              _statusSubtitle,
            );
          }
          break;

        case 'WAITING_HOMEPAGE':
          _waitingHomepageTicks++;
          setState(() {
            _hideWebViewWithMetaBalls = true;
            _statusTitle = '正在读取校历与当前教学周';
            _statusSubtitle = '后台处理中，通常仅需 1~2 秒';
          });
          if (_waitingHomepageTicks >= 5) {
            final fallbackUrl = state['fallbackUrl'] as String?;
            if (fallbackUrl != null && fallbackUrl.isNotEmpty) {
              await _navigateOnce(
                fallbackUrl,
                '正在进入个人课表',
                '后台解析整学期排课数据...',
              );
            }
          }
          break;

        case 'WAITING_REPORT':
          setState(() {
            _hideWebViewWithMetaBalls = true;
            _statusTitle = '正在后台解析整学期课表';
            _statusSubtitle = '马上完成，轻触屏幕可与流体互动';
          });
          break;

        case 'TIMETABLE_READY_NAVIGATE':
          final rawCourses = (state['courses'] as List<dynamic>?) ?? const [];
          final rawUnslotted =
              (state['unslottedCourses'] as List<dynamic>?) ?? const [];
          _pendingCourses = rawCourses
              .map((e) => CourseItem.fromParserJson(e as Map<String, dynamic>))
              .toList();
          _pendingUnslotted = rawUnslotted
              .map((e) => UnslottedCourse.fromJson(e as Map<String, dynamic>))
              .toList();
          if (state['semesterName'] is String &&
              (state['semesterName'] as String).isNotEmpty) {
            _detectedSemesterName = state['semesterName'] as String;
          }
          final examUrl = state['url'] as String?;
          if (examUrl != null && examUrl.isNotEmpty) {
            _armSlowFallbackTimer();
            await _navigateOnce(
              examUrl,
              '课表已读取，正在获取考试安排',
              '后台自动遍历学期与考试轮次...',
            );
          }
          break;

        case 'WAITING_EXAMS':
          final prog = state['progress'] as Map<String, dynamic>?;
          final msg = prog?['message'] as String?;
          final nextSub = (msg != null && msg.isNotEmpty)
              ? msg
              : '正在查询本学期考试轮次...';
          if (!_hideWebViewWithMetaBalls ||
              _statusTitle != '正在同步本学期考试安排' ||
              _statusSubtitle != nextSub) {
            setState(() {
              _hideWebViewWithMetaBalls = true;
              _statusTitle = '正在同步本学期考试安排';
              _statusSubtitle = nextSub;
            });
          }
          break;

        case 'EXAM_DONE':
        case 'EXAM_ERROR':
          final isError = stage == 'EXAM_ERROR';
          final rawExams = (state['exams'] as List<dynamic>?) ?? const [];
          final rawSemesters =
              (state['semesters'] as List<dynamic>?) ?? const [];
          final exams = rawExams
              .map((e) => ExamItem.fromJson(e as Map<String, dynamic>))
              .toList();
          final examSemesters = rawSemesters
              .map(
                  (e) => ExamSemesterOption.fromJson(e as Map<String, dynamic>))
              .toList();

          // In-place `all` mode returns courses/unslottedCourses directly inside EXAM_DONE
          final inlineRawCourses =
              (state['courses'] as List<dynamic>?) ?? const [];
          final inlineRawUnslotted =
              (state['unslottedCourses'] as List<dynamic>?) ?? const [];
          final combinedCourses = _pendingCourses ??
              (inlineRawCourses.isNotEmpty
                  ? inlineRawCourses
                      .map((e) =>
                          CourseItem.fromParserJson(e as Map<String, dynamic>))
                      .toList()
                  : null);
          final combinedUnslotted = _pendingUnslotted ??
              inlineRawUnslotted
                  .map((e) =>
                      UnslottedCourse.fromJson(e as Map<String, dynamic>))
                  .toList();
          final combinedSemName =
              (state['semesterName'] as String?) ?? _detectedSemesterName;

          if (isError &&
              widget.syncMode == SyncMode.examOnly &&
              exams.isEmpty &&
              manualTrigger &&
              mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('获取考试安排失败：${state['error'] ?? '请稍后重试'}'),
              ),
            );
            return;
          }

          await _completeAndPop(
            SyncPayload(
              courses: combinedCourses ?? const [],
              unslottedCourses: combinedUnslotted,
              semesterName: combinedSemName,
              semesterStartMonday: _detectedStartMonday,
              totalWeeks: _detectedTotalWeeks,
              hasTimetablePayload: combinedCourses != null,
              exams: exams,
              examSemesters: examSemesters,
              hasExamPayload: !isError || exams.isNotEmpty,
            ),
            subtitle: combinedCourses != null
                ? '已同步 ${combinedCourses.length} 条排课、${exams.length} 场考试'
                : '已同步 ${exams.length} 场考试安排',
          );
          break;

        case 'DONE':
          // If examOnly somehow gets timetable DONE, stay in-place on homes.action
          // or show guidance rather than doing a blocked top-level redirect.
          if (widget.syncMode == SyncMode.examOnly) {
            setState(() {
              _hideWebViewWithMetaBalls = true;
              _statusTitle = '正在进入课程考试页面';
              _statusSubtitle = '请稍候...';
            });
            return;
          }

          final rawCourses = (state['courses'] as List<dynamic>?) ?? const [];
          final rawUnslotted =
              (state['unslottedCourses'] as List<dynamic>?) ?? const [];
          final courses = rawCourses
              .map((e) => CourseItem.fromParserJson(e as Map<String, dynamic>))
              .toList();
          final unslotted = rawUnslotted
              .map((e) => UnslottedCourse.fromJson(e as Map<String, dynamic>))
              .toList();

          if (courses.isEmpty && unslotted.isEmpty) {
            if (manualTrigger && mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('当前页面未检测到课程数据，请确认已打开个人课表页')),
              );
            }
            return;
          }

          final semName =
              (state['semesterName'] as String?) ?? _detectedSemesterName;
          await _completeAndPop(
            SyncPayload(
              courses: courses,
              unslottedCourses: unslotted,
              semesterName: semName,
              semesterStartMonday: _detectedStartMonday,
              totalWeeks: _detectedTotalWeeks,
              hasTimetablePayload: true,
            ),
            subtitle: '已读取 ${courses.length} 条排课，正在打开课表',
          );
          break;

        default:
          if (manualTrigger && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('请先完成登录并等待同步完成')),
            );
          }
      }
    } catch (err) {
      debugPrint('[KebiaoSync] probe err: $err');
      // Page might be mid-navigation; next poll tick will retry safely
    } finally {
      _isProbing = false;
    }
  }

  Future<void> _clearCookiesAndRestart() async {
    await CookieManager.instance().deleteAllCookies();
    _lastRedirectedTarget = null;
    _waitingHomepageTicks = 0;
    _autoLoginAttempted = true;
    _autoLoginSubmittedAt = null;
    _pendingCapturedUsername = null;
    _pendingCapturedPassword = null;
    _credentialsCommitted = false;
    _hasLeftLoginStage = false;
    setState(() {
      _hideWebViewWithMetaBalls = false;
      _userForcedWebViewVisible = false;
      _statusTitle = '已清除登录态，请重新登录统一身份认证';
    });
    await _controller?.loadUrl(
      urlRequest: URLRequest(url: WebUri(widget.config.urls.entryUrl)),
    );
  }

  Future<void> _exitCleanlyFromCover() async {
    if (_isExitingCover || _syncCompleted) return;
    _isExitingCover = true;
    _finished = true;
    _probeTimer?.cancel();
    _slowFallbackTimer?.cancel();
    _controller = null;
    if (mounted) {
      setState(() => _unmountWebView = true);
    }
    await Future<void>.delayed(const Duration(milliseconds: 60));
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final showCover = _hideWebViewWithMetaBalls && !_userForcedWebViewVisible;
    final coverBgColor =
        isDark ? const Color(0xFF0E1117) : const Color(0xFF0F172A);

    return PopScope(
      canPop: !showCover && !_syncCompleted,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _syncCompleted) return;
        _exitCleanlyFromCover();
      },
      child: Scaffold(
        backgroundColor: showCover ? coverBgColor : null,
        appBar: AppBar(
          automaticallyImplyLeading: !_syncCompleted,
          title: Text(switch (widget.syncMode) {
            SyncMode.examOnly => '同步考试安排',
            SyncMode.all => widget.isRefreshMode ? '刷新课表与考试' : '同步教务数据',
            SyncMode.timetableOnly =>
              widget.isRefreshMode ? '刷新课表' : '同步教务课表',
          }),
          actions: _syncCompleted
              ? const []
              : [
                  if (!showCover)
                    IconButton(
                      tooltip: '手动提取当前页',
                      icon: const Icon(Icons.download_done_rounded),
                      onPressed: () => _probePage(manualTrigger: true),
                    ),
                  PopupMenuButton<String>(
                    onSelected: (value) {
                      if (value == 'reload') {
                        _controller?.reload();
                      } else if (value == 'clear') {
                        _clearCookiesAndRestart();
                      } else if (value == 'toggle_web') {
                        setState(() => _userForcedWebViewVisible =
                            !_userForcedWebViewVisible);
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                          value: 'reload', child: Text('重新加载')),
                      const PopupMenuItem(
                          value: 'clear', child: Text('切换账号（清除登录态）')),
                      PopupMenuItem(
                        value: 'toggle_web',
                        child: Text(showCover
                            ? '查看后台原网页'
                            : (widget.syncMode == SyncMode.examOnly
                                ? '切回加载页'
                                : '切回流体加载页')),
                      ),
                    ],
                  ),
                ],
        ),
        body: Stack(
          children: [
            // Underlying live WebView (unmounted immediately on DONE/exit so PlatformView never flashes)
            if (!_unmountWebView)
              Column(
                children: [
                  if (!showCover)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 10),
                      color: scheme.primaryContainer,
                      child: Row(
                        children: [
                          Icon(
                            Icons.verified_user_outlined,
                            size: 18,
                            color: scheme.onPrimaryContainer,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _statusSubtitle.isNotEmpty
                                  ? '$_statusTitle · $_statusSubtitle'
                                  : _statusTitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                color: scheme.onPrimaryContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (!showCover && _loadProgress > 0 && _loadProgress < 1)
                    LinearProgressIndicator(value: _loadProgress, minHeight: 2),
                  if (!kIsWeb)
                    Expanded(
                      child: InAppWebView(
                        initialUrlRequest:
                            URLRequest(url: WebUri(_initialUrl)),
                        initialSettings: InAppWebViewSettings(
                          javaScriptEnabled: true,
                          domStorageEnabled: true,
                          thirdPartyCookiesEnabled: true,
                          sharedCookiesEnabled: true,
                          supportMultipleWindows: true,
                          javaScriptCanOpenWindowsAutomatically: true,
                          useWideViewPort: true,
                          loadWithOverviewMode: true,
                          useShouldInterceptRequest: true,
                        ),
                        shouldInterceptRequest: (_, request) async {
                          final uri = request.url;
                          final host = uri.host.toLowerCase();
                          final path = uri.path.toLowerCase();
                          if (host == 'localhost.lodop.net' ||
                              ((host == 'localhost' || host == '127.0.0.1') &&
                                  path.contains('clodop'))) {
                            return WebResourceResponse(
                              contentType: 'application/javascript',
                              contentEncoding: 'utf-8',
                              statusCode: 200,
                              reasonPhrase: 'OK',
                              data: Uint8List(0),
                            );
                          }
                          return null;
                        },
                        onWebViewCreated: (controller) {
                          _controller = controller;
                          controller.addJavaScriptHandler(
                            handlerName: 'onCasCredentialsCaptured',
                            callback: (args) async {
                              if (!_rememberCredentials || args.isEmpty) return;
                              final uri = await controller.getUrl();
                              if (!_isAllowedHost(uri)) return;
                              final raw = args.first;
                              if (raw is Map) {
                                final u = (raw['username'] ?? '').toString().trim();
                                final p = (raw['password'] ?? '').toString();
                                if (u.isNotEmpty && p.isNotEmpty) {
                                  _pendingCapturedUsername = u;
                                  _pendingCapturedPassword = p;
                                  _credentialsCommitted = false;
                                  if (raw['commit'] == true &&
                                      _hasLeftLoginStage) {
                                    await _commitPendingCredentials();
                                  }
                                }
                              }
                            },
                          );
                          _startPolling();
                        },
                        onProgressChanged: (_, progress) {
                          if (mounted) {
                            setState(() => _loadProgress = progress / 100.0);
                          }
                        },
                        shouldOverrideUrlLoading: (_, navigationAction) async {
                          final uri = navigationAction.request.url;
                          if (navigationAction.isForMainFrame &&
                              uri != null &&
                              uri.scheme.toLowerCase() != 'about' &&
                              !_isAllowedNavigationUri(uri)) {
                            debugPrint('[KebiaoSync] blocked nav: ${uri.host}${uri.path}');
                            return NavigationActionPolicy.CANCEL;
                          }
                          return NavigationActionPolicy.ALLOW;
                        },
                        onConsoleMessage: (_, msg) {
                          debugPrint('[KebiaoWebConsole] ${msg.messageLevel}: ${msg.message}');
                        },
                        onReceivedError: (_, req, err) {
                          if (req.isForMainFrame == true) {
                            debugPrint('[KebiaoWebErr] ${err.type} ${err.description} ${req.url}');
                          }
                        },
                        onLoadStop: (_, url) {
                          debugPrint('[KebiaoSync] onLoadStop: ${url?.host}${url?.path}');
                          _probePage();
                        },
                        onCreateWindow: (controller, action) async {
                          final target = action.request.url;
                          if (target != null &&
                              _isAllowedNavigationUri(target)) {
                            await controller.loadUrl(
                              urlRequest: URLRequest(url: target),
                            );
                          }
                          return false;
                        },
                      ),
                    ),
                  if (!showCover && !kIsWeb)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 6),
                      color: scheme.surfaceContainerHighest,
                      child: SafeArea(
                        top: false,
                        child: Row(
                          children: [
                            Icon(
                              Icons.lock_outline_rounded,
                              size: 16,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                '记住学号密码（仅本机 Keystore 加密存储）',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                            Switch.adaptive(
                              value: _rememberCredentials,
                              onChanged: (val) async {
                                setState(() => _rememberCredentials = val);
                                if (!val) {
                                  _pendingCapturedUsername = null;
                                  _pendingCapturedPassword = null;
                                  _credentialsCommitted = false;
                                }
                                await _credentialService
                                    .setRememberEnabled(val);
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),

            // Full-screen background-sync cover (EarthLoader for exams, MetaBalls for timetable)
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !showCover,
                child: AnimatedOpacity(
                  opacity: showCover ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                  child: Container(
                    color: coverBgColor,
                    child: SafeArea(
                      child: Column(
                        children: [
                          const Spacer(),
                          if (widget.syncMode == SyncMode.examOnly) ...[
                            EarthLoader(
                              size: 128,
                              active: showCover,
                              completed: _syncCompleted,
                              label: _syncCompleted ? '同步完成' : 'Connecting...',
                            ),
                            const SizedBox(height: 18),
                          ] else ...[
                            SizedBox(
                              height: 230,
                              width: 260,
                              child: MetaBallsCanvas(
                                color: Colors.white,
                                successColor: const Color(0xFF22C55E),
                                completed: _syncCompleted,
                                ballCount: 15,
                                speed: 0.34,
                                animationSize: 44,
                                clumpFactor: 0.78,
                                stickiness: 0.5,
                                stretch: 0.5,
                                wobble: 0.5,
                                cursorBallSize: 2.4,
                                clickBurst: true,
                                intro: true,
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 28),
                            child: Column(
                              children: [
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 220),
                                  child: Text(
                                    _statusTitle,
                                    key: ValueKey(_statusTitle),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 19,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 220),
                                  child: Text(
                                    _statusSubtitle,
                                    key: ValueKey(_statusSubtitle),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.65),
                                      fontSize: 13.5,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          if (_showSlowFallbackButton)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 18),
                              child: TextButton(
                                onPressed: () => setState(
                                  () => _userForcedWebViewVisible = true,
                                ),
                                child: Text(
                                  '加载较慢？点此查看教务原网页',
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.72),
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            )
                          else
                            const SizedBox(height: 44),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
