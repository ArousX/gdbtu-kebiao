import 'package:flutter/material.dart';
import '../../models/app_config.dart';

/// 公告横幅：列表页只展示标题 + 正文首段（过长会截断）。
/// 点击横幅主体弹出完整详情弹窗，避免小屏 / 长文案显示不完整。
/// warning 等级用告警橙（amber）配色，info 等级跟随主题主色。
class AnnouncementBanner extends StatelessWidget {
  final AnnouncementConfig announcement;
  final ValueChanged<String>? onDismissAnnouncement;

  const AnnouncementBanner({
    super.key,
    required this.announcement,
    this.onDismissAnnouncement,
  });

  bool get _isWarning => announcement.level == 'warning';

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;

    final Color bg;
    final Color fg;
    if (_isWarning) {
      bg = dark
          ? const Color(0xFF4A3410).withValues(alpha: 0.78)
          : const Color(0xFFFFF1DC);
      fg = dark ? const Color(0xFFFFD79A) : const Color(0xFF8A5200);
    } else {
      bg = scheme.primaryContainer.withValues(alpha: 0.65);
      fg = scheme.onPrimaryContainer;
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _showDetail(context),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 9, 6, 9),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: fg.withValues(alpha: 0.18)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  _isWarning
                      ? Icons.warning_amber_rounded
                      : Icons.campaign_rounded,
                  size: 18,
                  color: fg,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (announcement.title.isNotEmpty)
                      Text(
                        announcement.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: fg,
                        ),
                      ),
                    if (announcement.content.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        announcement.content,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.3,
                          color: fg.withValues(alpha: 0.9),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (announcement.dismissible && onDismissAnnouncement != null)
                Padding(
                  padding: const EdgeInsets.only(left: 2),
                  child: IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 32, minHeight: 32),
                    tooltip: '关闭公告',
                    icon: Icon(Icons.close_rounded, size: 16, color: fg),
                    onPressed: () => onDismissAnnouncement!(announcement.id),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(top: 2, right: 2),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: fg.withValues(alpha: 0.7),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showDetail(BuildContext context) {
    final isWarning = _isWarning;
    final accent =
        isWarning ? const Color(0xFFF59E0B) : Theme.of(context).colorScheme.primary;
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  isWarning
                      ? Icons.warning_amber_rounded
                      : Icons.campaign_rounded,
                  color: accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  announcement.title.isNotEmpty
                      ? announcement.title
                      : '公告详情',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          content: announcement.content.isEmpty
              ? null
              : SingleChildScrollView(
                  child: Text(
                    announcement.content,
                    style: const TextStyle(fontSize: 14.5, height: 1.55),
                  ),
                ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('知道了'),
            ),
          ],
        );
      },
    );
  }
}
