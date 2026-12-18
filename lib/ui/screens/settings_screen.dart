import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../models/app_config.dart';
import '../../models/exam_data.dart';
import '../../models/timetable_state.dart';
import '../../services/credential_service.dart';
import '../../services/feedback_service.dart';
import '../../services/native_bridge.dart';
import '../../services/notification_service.dart';
import '../../services/update_service.dart';
import '../widgets/bell_schedule_editor_sheet.dart';
import '../widgets/feedback_sheet.dart';
import '../widgets/rubber_segment.dart';
import '../widgets/update_dialog.dart';
import 'creator_screen.dart';

class SettingsScreen extends StatefulWidget {
  final TimetableData data;
  final ExamSnapshot examSnapshot;
  final AppRemoteConfig config;
  final ValueChanged<bool> onReminderToggled;
  final Future<CalendarSyncResult> Function(bool enabled)
      onCalendarReminderToggled;
  final ValueChanged<int> onReminderMinutesChanged;
  final Future<TestReminderResult> Function() onSendTestReminder;
  final Future<CalendarTestResult> Function() onSendCalendarTestReminder;
  final ValueChanged<bool> onShowNonCurrentWeekChanged;
  final ValueChanged<String> onStartMondayChanged;
  final ValueChanged<String> onCampusChanged;
  final ValueChanged<List<BellPeriod>?> onCustomBellScheduleChanged;
  final ValueChanged<String> onUnexemptCourse;
  final VoidCallback onRestoreHiddenCourses;
  final VoidCallback onCheckRemoteConfig;
  final VoidCallback onResync;
  final VoidCallback? onSyncExams;
  final VoidCallback? onOpenExamOverview;
  final VoidCallback? onInjectDebugMockExams;
  final VoidCallback onReplayOnboarding;
  final VoidCallback onClearData;

  const SettingsScreen({
    super.key,
    required this.data,
    this.examSnapshot = const ExamSnapshot.empty(),
    required this.config,
    required this.onReminderToggled,
    required this.onCalendarReminderToggled,
    required this.onReminderMinutesChanged,
    required this.onSendTestReminder,
    required this.onSendCalendarTestReminder,
    required this.onShowNonCurrentWeekChanged,
    required this.onStartMondayChanged,
    required this.onCampusChanged,
    required this.onCustomBellScheduleChanged,
    required this.onUnexemptCourse,
    required this.onRestoreHiddenCourses,
    required this.onCheckRemoteConfig,
    required this.onResync,
    this.onSyncExams,
    this.onOpenExamOverview,
    this.onInjectDebugMockExams,
    required this.onReplayOnboarding,
    required this.onClearData,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  static String? _autoPromptedVersion;

  LocalAppInfo _appInfo = LocalAppInfo.fallback;
  ReminderDiagnostics _diag = ReminderDiagnostics.fallback;
  ReleaseInfo? _availableUpdate;
  int _unreadFeedbackReplies = 0;
  final CredentialService _credentialService = const CredentialService();
  bool _rememberCredentials = true;
  SavedCredentials? _savedCredentials;
  bool _checkingUpdate = false;
  bool _syncingCalendar = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadAppInfo();
    _loadCredentialState();
    _checkUpdateOnSettingsEntry();
    _checkFeedbackReplies();
  }

  Future<void> _loadCredentialState() async {
    final enabled = await _credentialService.isRememberEnabled();
    final creds = enabled ? await _credentialService.loadCredentials() : null;
    if (!mounted) return;
    setState(() {
      _rememberCredentials = enabled;
      _savedCredentials = creds;
    });
  }

  Future<void> _checkFeedbackReplies() async {
    final list = await FeedbackService.refreshReplies();
    if (!mounted) return;
    setState(() {
      _unreadFeedbackReplies = FeedbackService.countUnreadReplies(list);
    });
  }

  Future<void> _checkUpdateOnSettingsEntry() async {
    final res = await UpdateService.checkForUpdate();
    if (!mounted) return;
    setState(() {
      _appInfo = res.localInfo;
      _availableUpdate = res.hasUpdate ? res.remote : null;
    });
    if (res.hasUpdate &&
        res.remote != null &&
        _autoPromptedVersion != res.remote!.version) {
      _autoPromptedVersion = res.remote!.version;
      await showUpdateDialog(
        context,
        release: res.remote!,
        localInfo: res.localInfo,
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadAppInfo();
    }
  }

  Future<void> _loadAppInfo() async {
    final results = await Future.wait([
      NativeBridge.getAppInfo(),
      NativeBridge.getReminderDiagnostics(),
    ]);
    if (mounted) {
      setState(() {
        _appInfo = results[0] as LocalAppInfo;
        _diag = results[1] as ReminderDiagnostics;
      });
    }
  }

  Future<void> _handleCalendarToggle(bool enabled) async {
    if (_syncingCalendar) return;
    setState(() => _syncingCalendar = true);
    final res = await widget.onCalendarReminderToggled(enabled);
    await _loadAppInfo();
    if (!mounted) return;
    setState(() => _syncingCalendar = false);

    final String msg;
    if (!enabled) {
      msg = '已关闭并清空系统日历中的「GClass 课刻」课程日程';
    } else if (res.isOk) {
      msg = res.syncedCount > 0
          ? '已写入 ${res.syncedCount} 节近期课程到系统日历，开课前 ${widget.data.reminderMinutesBefore} 分钟将由系统日历准点响铃弹窗'
          : '已开启系统日历托管，同步课表后将自动写入系统日历';
    } else if (res.status == 'NO_PERMISSION') {
      msg = '未授予日历权限，请在系统弹窗或应用权限中允许「日历」读写';
    } else if (res.status == 'UNSUPPORTED') {
      msg = '系统日历同步仅支持 Android 手机端';
    } else {
      msg = '写入系统日历失败，请检查手机自带日历应用是否已启用';
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: const Duration(seconds: 4),
        action: res.status == 'NO_PERMISSION'
            ? SnackBarAction(
                label: '去授权',
                onPressed: () => NativeBridge.openAppSettings(),
              )
            : null,
      ),
    );
  }

  Future<void> _checkAppUpdate() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    final res = await UpdateService.checkForUpdate();
    if (!mounted) return;
    setState(() {
      _checkingUpdate = false;
      _appInfo = res.localInfo;
      _availableUpdate = res.hasUpdate ? res.remote : null;
    });

    if (res.hasUpdate && res.remote != null) {
      await showUpdateDialog(
        context,
        release: res.remote!,
        localInfo: res.localInfo,
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res.error ?? '当前已是最新版本 v${res.localInfo.versionName}',
        ),
      ),
    );
  }

  void _showPinWidgetSheet(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '一键添加桌面小组件',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  '选择一款样式直接添加到手机桌面，不进 App 也能随时看教室和下节倒计时：',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.view_agenda_outlined),
                        title: const Text('今日课表（推荐 · 宽卡）'),
                        subtitle: const Text('展示今日最多 3 节剩余课程，课后自动切明日预告'),
                        trailing: const Icon(Icons.add_circle_outline_rounded),
                        onTap: () => _pinWidgetFromSheet(ctx, 'today', '今日课表'),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.crop_square_rounded),
                        title: const Text('下一节课（小巧 · 方卡）'),
                        subtitle: const Text('紧凑展示下一节课程名、教室与上课时间'),
                        trailing: const Icon(Icons.add_circle_outline_rounded),
                        onTap: () => _pinWidgetFromSheet(ctx, 'next', '下一节课'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '提示：小米/红米/OPPO/vivo/华为等国产桌面可能默认拦截一键添加；如点击后未弹窗，点下方打开权限开启「桌面快捷方式」，或回到桌面双指捏合 → 添加小组件 → 搜索「GClass 课刻」手动拖放。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      NativeBridge.openAppSettings();
                    },
                    icon: const Icon(Icons.admin_panel_settings_outlined, size: 18),
                    label: const Text('打开应用权限设置（开启桌面快捷方式）'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _pinWidgetFromSheet(
    BuildContext sheetCtx,
    String kind,
    String label,
  ) async {
    final status = await NativeBridge.pinWidget(kind);
    if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
    if (!mounted) return;
    final msg = switch (status) {
      PinWidgetStatus.requested =>
        '已发起添加「$label」：若未弹出确认窗或桌面没出现，请开启「桌面快捷方式」权限或回桌面双指捏合手动添加',
      PinWidgetStatus.unsupported =>
        '当前桌面不支持一键唤起，请回到桌面双指捏合 → 小组件 → 找到「GClass 课刻」手动拖放',
      PinWidgetStatus.failed => '唤起失败，请回到桌面手动添加「GClass 课刻」小组件',
    };
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: const Duration(seconds: 5),
        action: SnackBarAction(
          label: '去开权限',
          onPressed: () => NativeBridge.openAppSettings(),
        ),
      ),
    );
  }

  Future<void> _showReminderKeepAliveSheet(BuildContext context) async {
    await _loadAppInfo();
    if (!context.mounted) return;
    final scheme = Theme.of(context).colorScheme;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            Future<void> refreshSheet() async {
              await _loadAppInfo();
              if (ctx.mounted) setSheetState(() {});
            }

            final diag = _diag;
            final channelStatusText = diag.channelReady
                ? '已开启横幅、响铃与震动'
                : '系统默认关掉了部分提醒项（${!diag.notificationsEnabled ? '总通知' : ''}${!diag.channelHasSound ? ' 铃声' : ''}${!diag.channelHasVibration ? ' 震动' : ''}${diag.channelImportance < 4 ? ' 横幅' : ''}），点此一键补开';

            return SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '提醒体检与后台防拦截测试',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '国产系统对独立 App 通知管控较严：最省心的方式是开启「托管到系统日历提醒」（天生带横幅、响铃与震动）；若使用 App 本地提醒，请确保下方各项亮绿勾：',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Card(
                      child: Column(
                        children: [
                          ListTile(
                            leading: const Icon(Icons.event_available_rounded),
                            title: const Text('系统日历提醒权限（最稳推荐）'),
                            subtitle: Text(
                              diag.hasCalendarPermission
                                  ? '已授权 · 系统日历自带横幅、响铃、震动且不杀后台'
                                  : '点此授权，开启后彻底免去手动调通知设置',
                            ),
                            trailing: Icon(
                              diag.hasCalendarPermission
                                  ? Icons.check_circle_rounded
                                  : Icons.chevron_right_rounded,
                              color: diag.hasCalendarPermission
                                  ? const Color(0xFF22C55E)
                                  : null,
                            ),
                            onTap: () async {
                              await _handleCalendarToggle(true);
                              await refreshSheet();
                            },
                          ),
                          const Divider(height: 1),
                          ListTile(
                            leading:
                                const Icon(Icons.notifications_active_rounded),
                            title: const Text('App 通知横幅、铃声与震动'),
                            subtitle: Text(channelStatusText.trim()),
                            trailing: Icon(
                              diag.channelReady
                                  ? Icons.check_circle_rounded
                                  : Icons.warning_amber_rounded,
                              color: diag.channelReady
                                  ? const Color(0xFF22C55E)
                                  : const Color(0xFFF59E0B),
                            ),
                            onTap: () async {
                              await NativeBridge.openNotificationChannelSettings(
                                diag.channelId,
                              );
                              await Future<void>.delayed(
                                const Duration(milliseconds: 500),
                              );
                              await refreshSheet();
                            },
                          ),
                          const Divider(height: 1),
                          ListTile(
                            leading: const Icon(Icons.battery_saver_rounded),
                            title: const Text('允许后台无限制运行'),
                            subtitle: Text(
                              diag.ignoringBattery
                                  ? '已加入系统电池优化白名单'
                                  : '点此将 GClass 课刻加入电池优化白名单',
                            ),
                            trailing: Icon(
                              diag.ignoringBattery
                                  ? Icons.check_circle_rounded
                                  : Icons.chevron_right_rounded,
                              color: diag.ignoringBattery
                                  ? const Color(0xFF22C55E)
                                  : null,
                            ),
                            onTap: () async {
                              await NativeBridge.openBatterySettings();
                              await Future<void>.delayed(
                                const Duration(milliseconds: 500),
                              );
                              await refreshSheet();
                            },
                          ),
                          const Divider(height: 1),
                          ListTile(
                            leading: const Icon(Icons.alarm_on_rounded),
                            title: const Text('开启精准定时闹钟'),
                            subtitle: Text(
                              diag.canExactAlarm
                                  ? '已授予精准闹钟权限'
                                  : '未开启时系统会把 5 秒/课前提醒延迟 5–15 分钟',
                            ),
                            trailing: Icon(
                              diag.canExactAlarm
                                  ? Icons.check_circle_rounded
                                  : Icons.warning_amber_rounded,
                              color: diag.canExactAlarm
                                  ? const Color(0xFF22C55E)
                                  : const Color(0xFFF59E0B),
                            ),
                            onTap: () async {
                              await NativeBridge.openExactAlarmSettings();
                              await Future<void>.delayed(
                                const Duration(milliseconds: 500),
                              );
                              await refreshSheet();
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () async {
                          final res = await widget.onSendCalendarTestReminder();
                          await refreshSheet();
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          if (mounted) {
                            final msg = res.isOk
                                ? '已写入系统日历测试日程，约 ${res.secondsUntil} 秒后系统日历将自动弹横幅并响铃震动（可直接回桌面或锁屏等待）'
                                : res.status == 'NO_PERMISSION'
                                    ? '请先授予日历权限后再测试系统日历提醒'
                                    : '写入系统日历测试日程失败';
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              SnackBar(
                                content: Text(msg),
                                duration: const Duration(seconds: 5),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.event_available_rounded),
                        label: const Text('测试系统日历提醒（约 1 分钟后 · 推荐）'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final res = await widget.onSendTestReminder();
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          if (mounted) {
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              SnackBar(
                                content: Text(res.message),
                                duration: const Duration(seconds: 5),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.notifications_active_outlined),
                        label: const Text('测试 App 原生 5 秒后提醒'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _pickStartMonday(BuildContext context) async {
    final initial = widget.data.startMondayDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2024, 1, 1),
      lastDate: DateTime(2032, 12, 31),
      helpText: '选择本学期第 1 周的周一日期',
    );
    if (picked == null) return;
    final monday = picked.subtract(Duration(days: picked.weekday - 1));
    final formatted =
        '${monday.year.toString().padLeft(4, '0')}-${monday.month.toString().padLeft(2, '0')}-${monday.day.toString().padLeft(2, '0')}';
    widget.onStartMondayChanged(formatted);
  }

  Future<void> _showBellScheduleSheet(BuildContext context) async {
    final result = await showBellScheduleEditorSheet(
      context,
      campusId: widget.data.campusId,
      currentSchedule: widget.config.bellSchedule,
      campusDefaultSchedule:
          widget.config.defaultScheduleForCampus(widget.data.campusId),
      isCustomized: widget.data.hasCustomBellSchedule,
    );
    if (result == null || !context.mounted) return;
    widget.onCustomBellScheduleChanged(
      result.resetToDefault ? null : result.customSchedule,
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final config = widget.config;
    final hiddenCount = data.courses.where((c) => c.isHidden).length;
    final syncedTime = data.lastSyncedAt;
    final syncedLabel = syncedTime == null
        ? '尚未同步'
        : '${syncedTime.month}月${syncedTime.day}日 '
            '${syncedTime.hour.toString().padLeft(2, '0')}:${syncedTime.minute.toString().padLeft(2, '0')}';

    return Scaffold(
      appBar: AppBar(title: const Text('课表设置')),
      body: ListView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          _sectionTitle(context, '课前提醒'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  dense: true,
                  title: const Text('系统日历提醒（推荐）'),
                  subtitle: Text(
                    _syncingCalendar
                        ? '正在写入「GClass 课刻」系统日历...'
                        : '写入系统日历，杀后台/重启也能准点响铃弹窗',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  value: data.calendarReminderEnabled,
                  onChanged: _syncingCalendar ? null : _handleCalendarToggle,
                ),
                const Divider(height: 1),
                SwitchListTile(
                  dense: true,
                  title: const Text('App 本地课前通知'),
                  subtitle: const Text(
                    '原生系统闹钟唤醒推送，可与日历双开',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  value: data.reminderEnabled,
                  onChanged: widget.onReminderToggled,
                ),
                if (data.reminderEnabled || data.calendarReminderEnabled)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '提前提醒时长',
                          style: TextStyle(fontSize: 12),
                        ),
                        const SizedBox(height: 6),
                        RubberSegment<int>(
                          expand: true,
                          height: 34,
                          fontSize: 12.5,
                          radius: 10,
                          inset: 3,
                          items: const [
                            RubberSegmentItem(value: 10, label: '10分'),
                            RubberSegmentItem(value: 15, label: '15分'),
                            RubberSegmentItem(value: 20, label: '20分'),
                            RubberSegmentItem(value: 30, label: '30分'),
                          ],
                          value: data.reminderMinutesBefore,
                          onChanged: widget.onReminderMinutesChanged,
                        ),
                      ],
                    ),
                  ),
                const Divider(height: 1),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.notifications_active_outlined),
                  title: const Text('提醒体检与测试'),
                  subtitle: const Text(
                    '检测权限/电池白名单并发送测试提醒',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _showReminderKeepAliveSheet(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _sectionTitle(context, '校历与显示'),
          Card(
            child: Column(
              children: [
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.calendar_month_outlined),
                  title: Text('校历 · 第 1 周周一 ${data.semesterStartMonday}'),
                  subtitle: Text(
                    '${data.semesterName} · 共 ${data.totalWeeks} 周（点击修改开学日）',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _pickStartMonday(context),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.location_city_rounded, size: 18),
                          const SizedBox(width: 8),
                          const Text(
                            '校区与作息',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: () => _showBellScheduleSheet(context),
                            style: TextButton.styleFrom(
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                            ),
                            icon: const Icon(Icons.edit_outlined, size: 14),
                            label: Text(
                              data.hasCustomBellSchedule ? '已自定义节次' : '自定义节次',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      RubberSegment<String>(
                        expand: true,
                        height: 34,
                        fontSize: 12.5,
                        radius: 10,
                        inset: 3,
                        items: const [
                          RubberSegmentItem(
                            value: AppRemoteConfig.campusXinghu,
                            label: '星湖校区（08:00）',
                          ),
                          RubberSegmentItem(
                            value: AppRemoteConfig.campusDawang,
                            label: '大旺校区（08:15）',
                          ),
                        ],
                        value: data.campusId,
                        onChanged: widget.onCampusChanged,
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.widgets_outlined),
                  title: const Text('一键添加桌面小组件'),
                  subtitle: const Text('「今日课表」与「下一节课」放桌面'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _showPinWidgetSheet(context),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  dense: true,
                  title: const Text('周课表显示非本周课程'),
                  value: data.showNonCurrentWeekInGrid,
                  onChanged: widget.onShowNonCurrentWeekChanged,
                ),
                if (data.exemptCourseNames.isNotEmpty) ...[
                  const Divider(height: 1),
                  ...data.exemptCourseNames.map(
                    (courseName) => ListTile(
                      dense: true,
                      leading: const Icon(Icons.hearing_disabled_rounded),
                      title: Text('免听：$courseName'),
                      trailing: TextButton(
                        onPressed: () => widget.onUnexemptCourse(courseName),
                        child: const Text('恢复'),
                      ),
                    ),
                  ),
                ],
                if (hiddenCount > 0) ...[
                  const Divider(height: 1),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.restore_rounded),
                    title: Text('恢复单次隐藏的课程（$hiddenCount 条）'),
                    onTap: widget.onRestoreHiddenCourses,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          _sectionTitle(context, '同步、账号与数据'),
          Card(
            child: Column(
              children: [
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.sync_rounded),
                  title: const Text('重新同步教务课表'),
                  subtitle: Text('上次同步：$syncedLabel'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.of(context).pop();
                    widget.onResync();
                  },
                ),
                if (widget.onSyncExams != null ||
                    widget.onOpenExamOverview != null) ...[
                  const Divider(height: 1),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.assignment_outlined),
                    title: const Text('考试安排与同步'),
                    subtitle: Text(
                      widget.examSnapshot.hasSyncedOnce
                          ? '已缓存 ${widget.examSnapshot.exams.length} 场考试，点击查看或刷新'
                          : '点击查看或单独同步本学期考表',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      Navigator.of(context).pop();
                      if (widget.onOpenExamOverview != null) {
                        widget.onOpenExamOverview!();
                      } else {
                        widget.onSyncExams?.call();
                      }
                    },
                  ),
                ],
                const Divider(height: 1),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.lock_outline_rounded),
                  title: const Text('记住学号密码（本机加密）'),
                  subtitle: Text(
                    _savedCredentials != null
                        ? '已保存 ${_savedCredentials!.maskedUsername} · 仅存 Keystore'
                        : '仅本机 Keystore 加密存储，过期自动填表',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_savedCredentials != null)
                        TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 6),
                          ),
                          onPressed: () async {
                            await _credentialService.clearCredentials();
                            await _loadCredentialState();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('已清除本机保存的学号与密码')),
                              );
                            }
                          },
                          child: const Text('清除',
                              style: TextStyle(fontSize: 12.5)),
                        ),
                      Switch.adaptive(
                        value: _rememberCredentials,
                        onChanged: (val) async {
                          await _credentialService.setRememberEnabled(val);
                          await _loadCredentialState();
                        },
                      ),
                    ],
                  ),
                ),
                if (kDebugMode && widget.onInjectDebugMockExams != null) ...[
                  const Divider(height: 1),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.bug_report_outlined),
                    title: const Text('载入今日/明日模拟考试（仅 Debug）'),
                    onTap: () {
                      Navigator.of(context).pop();
                      widget.onInjectDebugMockExams!();
                    },
                  ),
                ],
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextButton.icon(
                          onPressed: widget.onCheckRemoteConfig,
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                          ),
                          icon: const Icon(Icons.cloud_done_outlined, size: 16),
                          label: const Text('规则更新',
                              style: TextStyle(fontSize: 12.5)),
                        ),
                      ),
                      Expanded(
                        child: TextButton.icon(
                          onPressed: () {
                            Navigator.of(context).pop();
                            widget.onReplayOnboarding();
                          },
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                          ),
                          icon: const Icon(Icons.auto_awesome_outlined,
                              size: 16),
                          label: const Text('重看引导',
                              style: TextStyle(fontSize: 12.5)),
                        ),
                      ),
                      Expanded(
                        child: TextButton.icon(
                          onPressed: () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: const Text('清空本机课表与考试数据？'),
                                content: const Text(
                                    '将删除本机保存的所有同步课程、手动课程与考试安排，之后可随时重新登录同步。'),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.of(ctx).pop(false),
                                    child: const Text('取消'),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.of(ctx).pop(true),
                                    child: const Text('确认清空'),
                                  ),
                                ],
                              ),
                            );
                            if (ok == true) {
                              widget.onClearData();
                              if (context.mounted) Navigator.of(context).pop();
                            }
                          },
                          style: TextButton.styleFrom(
                            foregroundColor:
                                Theme.of(context).colorScheme.error,
                            padding: const EdgeInsets.symmetric(vertical: 8),
                          ),
                          icon: const Icon(Icons.delete_outline_rounded,
                              size: 16),
                          label: const Text('清空数据',
                              style: TextStyle(fontSize: 12.5)),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _sectionTitle(context, '更新与关于'),
          Card(
            child: Column(
              children: [
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.system_update_rounded),
                  title: Row(
                    children: [
                      const Text('检查软件更新'),
                      if (_availableUpdate != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFF22C55E).withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            '新版 v${_availableUpdate!.version}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF22C55E),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  subtitle: Text(
                    _availableUpdate != null
                        ? '当前 v${_appInfo.versionName} · 点击升级至 v${_availableUpdate!.version}'
                        : 'v${_appInfo.versionName} (${_appInfo.versionCode}) · 规则 ${config.configVersion}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: _checkingUpdate
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.chevron_right_rounded),
                  onTap: _checkAppUpdate,
                ),
                const Divider(height: 1),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.feedback_outlined),
                  title: Row(
                    children: [
                      const Text('意见反馈与 Bug 上报'),
                      if (_unreadFeedbackReplies > 0) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981)
                                .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            _unreadFeedbackReplies == 1
                                ? '作者已回复'
                                : '$_unreadFeedbackReplies 条新回复',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF10B981),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  subtitle: Text(
                    _unreadFeedbackReplies > 0
                        ? '作者已回复，点击进入「我的记录」查看'
                        : '问题反馈或好点子直传作者',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () async {
                    await showFeedbackSheet(
                      context,
                      configVersion: config.configVersion,
                      openHistoryFirst: _unreadFeedbackReplies > 0,
                    );
                    await _checkFeedbackReplies();
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  dense: true,
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: 32,
                      height: 32,
                      color: const Color(0xFF0B0E17),
                      child: Image.asset(
                        'assets/images/creator_avatar.png',
                        fit: BoxFit.cover,
                        filterQuality: FilterQuality.none,
                      ),
                    ),
                  ),
                  title: const Text('关于制作者 · ArousX'),
                  subtitle: const Text('主页与 GitHub 开源仓库'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => CreatorScreen(
                          versionLabel:
                              'v${_appInfo.versionName} (${_appInfo.versionCode})',
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
