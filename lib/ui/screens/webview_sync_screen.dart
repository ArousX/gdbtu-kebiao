import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../../models/app_config.dart';
import '../../models/course.dart';
import '../../services/credential_service.dart';
import '../widgets/metaballs_loading.dart';

class SyncPayload {
  final List<CourseItem> courses;
  final List<UnslottedCourse> unslottedCourses;
  final String? semesterName;
  final String? semesterStartMonday;
  final int? totalWeeks;

  const SyncPayload({
    required this.courses,
    required this.unslottedCourses,
    this.semesterName,
    this.semesterStartMonday,
    this.totalWeeks,
  });
}

class WebViewSyncScreen extends StatefulWidget {
  final AppRemoteConfig config;
  final String parserScript;
  final bool isRefreshMode;

  const WebViewSyncScreen({
    super.key,
    required this.config,
    required this.parserScript,
    this.isRefreshMode = false,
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
  double _loadProgress = 0;

  String? _detectedSemesterName;
  String? _detectedStartMonday;
  int? _detectedTotalWeeks;

  String? _lastRedirectedTarget;
  DateTime? _lastRedirectAt;
  int _waitingHomepageTicks = 0;

  final CredentialService _credentialService = const CredentialService();
  bool _rememberCredentials = true;
  bool _autoLoginAttempted = false;
  bool _autoLoginInProgress = false;

  String get _initialUrl => widget.isRefreshMode
      ? (widget.config.urls.pcCasLoginUrl.isNotEmpty
          ? widget.config.urls.pcCasLoginUrl
          : widget.config.urls.entryUrl)
      : widget.config.urls.entryUrl;

  @override
  void initState() {
    super.initState();
    _statusTitle = widget.isRefreshMode ? '正在后台刷新课表' : '正在连接统一身份认证';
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
        courses: demoCourses,
        unslottedCourses: const [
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

  Future<void> _injectCasCredentialCaptureHook() async {
    final controller = _controller;
    if (controller == null || kIsWeb || !_rememberCredentials) return;
    await controller.evaluateJavascript(source: '''
(function() {
  if (window.__gdbtuCredHooked) return;
  const pw = document.querySelector('input[type="password"], #password');
  if (!pw) return;
  const form = pw.closest('form') || document;
  const user = form.querySelector('#username, input[name="username"], input[name="user"], input[type="text"], input[type="tel"]');
  if (!user) return;
  window.__gdbtuCredHooked = true;
  const send = function() {
    const u = (user.value || '').trim();
    const p = pw.value || '';
    if (u && p && window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
      window.flutter_inappwebview.callHandler('onCasCredentialsCaptured', { username: u, password: p });
    }
  };
  if (form && form.tagName === 'FORM') {
    form.addEventListener('submit', send, true);
  }
  const btns = form.querySelectorAll('#login-submit, button[type="submit"], input[type="submit"], .login-btn, button');
  btns.forEach(function(b) { b.addEventListener('click', send, true); });
})();
''');
  }

  Future<void> _handleLoginRequiredStage() async {
    await _injectCasCredentialCaptureHook();
    if (_rememberCredentials && !_autoLoginAttempted && !_autoLoginInProgress) {
      _autoLoginInProgress = true;
      try {
        final creds = await _credentialService.loadCredentials();
        if (creds != null && _controller != null && mounted && !_finished) {
          _autoLoginAttempted = true;
          final res = await _controller!.evaluateJavascript(source: '''
(function(u, p) {
  const pw = document.querySelector('input[type="password"], #password');
  if (!pw) return 'NO_FORM';
  const form = pw.closest('form') || document;
  const user = form.querySelector('#username, input[name="username"], input[name="user"], input[type="text"], input[type="tel"]');
  if (!user) return 'NO_FORM';
  const errEl = document.querySelector('#msg, .errors, .alert-danger, .error-msg, #errormsg, .tip-err');
  const errText = errEl ? (errEl.innerText || '').trim() : '';
  if (errText.length > 0 && /错误|失败|锁定|无效|验证码/.test(errText)) return 'HAS_ERROR';
  const captcha = form.querySelector('input[name*="captcha" i], #captcha, input[name*="code" i][type="text"]');
  if (captcha && captcha.offsetParent !== null) return 'HAS_CAPTCHA';
  const setVal = function(el, val) {
    const proto = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value');
    if (proto && proto.set) proto.set.call(el, val);
    else el.value = val;
    el.dispatchEvent(new Event('input', { bubbles: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
  };
  setVal(user, u);
  setVal(pw, p);
  const btn = form.querySelector('#login-submit, button[type="submit"], input[type="submit"], .login-btn, button');
  if (btn) btn.click();
  else if (typeof form.submit === 'function') form.submit();
  return 'SUBMITTED';
})(${jsonEncode(creds.username)}, ${jsonEncode(creds.password)})
''');
          if (!mounted || _finished) return;
          if (res == 'SUBMITTED') {
            setState(() {
              _statusTitle = '正在使用本机加密凭据自动登录';
              _statusSubtitle = '学号 ${creds.maskedUsername} · 仅本机 Keystore 加密存储';
            });
            return;
          }
          if (res == 'HAS_ERROR' || res == 'HAS_CAPTCHA') {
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
    _slowFallbackTimer = Timer(const Duration(seconds: 12), () {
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

  void _startPolling() {
    _probeTimer?.cancel();
    _probeTimer = Timer.periodic(
      const Duration(milliseconds: 900),
      (_) => _probePage(),
    );
  }

  Future<void> _navigateOnce(String url, String title, String subtitle) async {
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
    await _controller?.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
  }

  Future<void> _probePage({bool manualTrigger = false}) async {
    if (_finished || _controller == null) return;
    final currentUri = await _controller!.getUrl();
    if (!_isAllowedHost(currentUri)) return;

    try {
      final hasParser = await _controller!.evaluateJavascript(
        source: 'Boolean(window.__GDBTU_PARSER__)',
      );
      if (hasParser != true) {
        await _controller!.evaluateJavascript(source: widget.parserScript);
      }

      final configJson = jsonEncode(widget.config.toJson());
      final rawResult = await _controller!.evaluateJavascript(
        source:
            'JSON.stringify(window.__GDBTU_PARSER__.probeWebViewState($configJson))',
      );
      if (rawResult == null || rawResult is! String) return;

      final state = jsonDecode(rawResult) as Map<String, dynamic>;
      final stage = state['stage'] as String? ?? 'LOADING';

      if (!mounted || _finished) return;

      switch (stage) {
        case 'LOGIN_REQUIRED':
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

        case 'DONE':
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

          _finished = true;
          _probeTimer?.cancel();
          _slowFallbackTimer?.cancel();
          final semName =
              (state['semesterName'] as String?) ?? _detectedSemesterName;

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

          // Morph MetaBalls fluid into an emerald green checkmark before popping
          if (mounted) {
            HapticFeedback.mediumImpact();
            setState(() {
              _hideWebViewWithMetaBalls = true;
              _userForcedWebViewVisible = false;
              _showSlowFallbackButton = false;
              _unmountWebView = true;
              _syncCompleted = true;
              _statusTitle = '同步完成';
              _statusSubtitle = '已读取 ${courses.length} 条排课，正在打开课表';
            });
            await Future<void>.delayed(const Duration(milliseconds: 950));
          }

          if (mounted) {
            Navigator.of(context).pop(
              SyncPayload(
                courses: courses,
                unslottedCourses: unslotted,
                semesterName: semName,
                semesterStartMonday: _detectedStartMonday,
                totalWeeks: _detectedTotalWeeks,
              ),
            );
          }
          break;

        default:
          if (manualTrigger && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('请先完成登录并等待同步完成')),
            );
          }
      }
    } catch (_) {
      // Page might be mid-navigation; next poll tick will retry safely
    }
  }

  Future<void> _clearCookiesAndRestart() async {
    await CookieManager.instance().deleteAllCookies();
    _lastRedirectedTarget = null;
    _waitingHomepageTicks = 0;
    _autoLoginAttempted = true;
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
          title: Text(widget.isRefreshMode ? '刷新课表' : '同步教务课表'),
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
                        child: Text(showCover ? '查看后台原网页' : '切回流体加载页'),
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
                              _statusTitle,
                              style: TextStyle(
                                fontSize: 13,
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
                        ),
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
                                  await _credentialService.saveCredentials(
                                    username: u,
                                    password: p,
                                  );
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
                        onLoadStop: (_, __) => _probePage(),
                        onCreateWindow: (controller, action) async {
                          final target = action.request.url;
                          if (target != null) {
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

            // Full-screen React Bits MetaBalls background-sync cover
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
