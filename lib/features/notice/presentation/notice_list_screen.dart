import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:JWHelper/shared/motion/app_motion.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:JWHelper/features/attendance/presentation/attendance_account_form.dart';
import 'package:JWHelper/features/notice/data/notice_source.dart';
import 'package:JWHelper/features/notice/data/pubinfo_notice_source.dart';
import 'package:JWHelper/features/notice/domain/notice_item.dart';
import 'package:JWHelper/features/notice/presentation/notice_detail_screen.dart';
import 'package:JWHelper/features/notice/presentation/notice_entry_style.dart';
import 'package:JWHelper/features/notice/presentation/notice_format.dart';
import 'package:JWHelper/features/notice/presentation/notice_provider.dart';
import 'package:JWHelper/features/notice/presentation/notice_settings_sheet.dart';
import 'package:JWHelper/features/notice/presentation/notice_web_screen.dart';
import 'package:JWHelper/features/notice/presentation/school_calendar_list_screen.dart';

/// 通知公告列表。
///
/// 从首页标题栏的铃铛进入，是一个 push 出来的整页，不占底部导航。
class NoticeListScreen extends StatefulWidget {
  const NoticeListScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const NoticeListScreen()),
    );
  }

  @override
  State<NoticeListScreen> createState() => _NoticeListScreenState();
}

class _NoticeListScreenState extends State<NoticeListScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final notice = context.read<NoticeProvider>();
      if (!notice.hasLoaded || notice.items.isEmpty) {
        notice.refresh();
      }
    });
  }

  Future<void> _openItem(NoticeItem item) async {
    final notice = context.read<NoticeProvider>();
    await notice.markRead(item);
    if (!mounted) return;
    await NoticeDetailScreen.open(context, item);
  }

  Future<void> _bindAccount() async {
    final saved = await AttendanceAccountDialog.show(context);
    if (!mounted || !saved) return;
    await context.read<NoticeProvider>().refresh();
  }

  Future<void> _openInBrowser() async {
    final uri = Uri.parse(PubinfoNoticeSource.origin);
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  /// 打开应用内网页版：登录态拿不到时，这是唯一能看到内容的兜底。
  void _openWeb() {
    NoticeWebScreen.open(
      context,
      url: Uri.parse(PubinfoNoticeSource.origin),
      title: '通知公告',
    );
  }

  /// 复制诊断信息。Release 包拿不到私有目录里的原始页面，这个按钮是唯一
  /// 能把「接口到底返回了什么」反馈出来的通道。
  Future<void> _copyDiagnostics(NoticeProvider notice) async {
    final text = [
      notice.errorMessage ?? '',
      notice.diagnostics,
      notice.structureSummary,
    ].where((e) => e.trim().isNotEmpty).join('\n\n');

    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('诊断信息已复制，可直接粘贴反馈')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final notice = context.watch<NoticeProvider>();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        leading: TooltipVisibility(
          visible: false,
          child: BackButton(
            onPressed: () {
              if (Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              }
            },
          ),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('通知公告', style: TextStyle(fontWeight: FontWeight.bold)),
            if (notice.items.isNotEmpty)
              Text(
                notice.unreadCount > 0
                    ? '${notice.unreadCount} 条未读'
                    : '全部已读',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.normal,
                  color: notice.unreadCount > 0
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurface.withValues(alpha: 0.55),
                ),
              ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Center(
              child: _CalendarEntryButton(
                onTap: () => SchoolCalendarListScreen.open(context),
              ),
            ),
          ),
          IconButton(
            tooltip: '全部已读',
            icon: const Icon(Icons.done_all),
            onPressed: notice.unreadCount == 0 ? null : notice.markAllRead,
          ),
          PopupMenuButton<String>(
            tooltip: '更多',
            onSelected: (value) {
              switch (value) {
                case 'refresh':
                  notice.refresh();
                  break;
                case 'settings':
                  NoticeSettingsSheet.show(context);
                  break;
                case 'browser':
                  _openInBrowser();
                  break;
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'refresh', child: Text('刷新')),
              PopupMenuItem(value: 'settings', child: Text('通知设置')),
              PopupMenuItem(value: 'browser', child: Text('用浏览器打开')),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => notice.refresh(),
        child: _buildBody(notice),
      ),
    );
  }

  Widget _buildBody(NoticeProvider notice) {
    if (notice.items.isEmpty) {
      if (notice.isLoading || notice.isRefreshing) {
        return const _NoticeSkeleton();
      }
      if (notice.errorMessage != null) {
        return _buildError(notice);
      }
      return _buildEmpty();
    }

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: notice.items.length + (notice.errorMessage != null ? 1 : 0),
      itemBuilder: (context, index) {
        if (notice.errorMessage != null) {
          if (index == 0) {
            return _StaleBanner(onRetry: () => notice.refresh());
          }
          index -= 1;
        }
        final item = notice.items[index];
        final isLast = index == notice.items.length - 1;

        final tile = Column(
          children: [
            _NoticeTile(item: item, onTap: () => _openItem(item)),
            if (!isLast)
              const Divider(height: 1, indent: 16, endIndent: 16),
          ],
        );

        // 只给前几条做入场动画：长列表滚动时反复播放会很吵。
        return AppEntrance.staggered(
          index: index,
          maxAnimatedIndex: 8,
          step: const Duration(milliseconds: 26),
          duration: const Duration(milliseconds: 220),
          slideOffset: const Offset(0, 0.06),
          child: tile,
        );
      },
    );
  }

  Widget _buildEmpty() {
    final theme = Theme.of(context);
    return AppEntrance(
      duration: const Duration(milliseconds: 260),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(height: MediaQuery.sizeOf(context).height * 0.22),
          Icon(
            Icons.notifications_none,
            size: 44,
            color: theme.colorScheme.onSurface.withValues(alpha: 0.35),
          ),
          const SizedBox(height: 12),
          Center(
            child: Text(
              '暂无通知',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Center(
            child: Text(
              '下拉刷新试试',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.4),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildError(NoticeProvider notice) {
    final theme = Theme.of(context);
    final kind = notice.errorKind;
    final needsBinding = kind == NoticeErrorKind.notConfigured;
    final needsRelogin = kind == NoticeErrorKind.authFailed;

    return AppEntrance(
      duration: const Duration(milliseconds: 240),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 28),
        children: [
          SizedBox(height: MediaQuery.sizeOf(context).height * 0.18),
          Icon(
            needsBinding || needsRelogin
                ? Icons.lock_outline
                : Icons.cloud_off_outlined,
            size: 44,
            color: theme.colorScheme.onSurface.withValues(alpha: 0.35),
          ),
          const SizedBox(height: 14),
          Text(
            notice.errorMessage ?? '加载通知失败',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.75),
              height: 1.6,
            ),
          ),
          const SizedBox(height: 20),
          Center(
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                if (needsBinding || needsRelogin)
                  FilledButton.icon(
                    onPressed: _bindAccount,
                    icon: const Icon(Icons.account_circle_outlined, size: 18),
                    label: Text(needsBinding ? '绑定账号' : '重新登录'),
                  ),
                OutlinedButton(onPressed: () => notice.refresh(), child: const Text('重试')),
                OutlinedButton(onPressed: _openWeb, child: const Text('网页版')),
              ],
            ),
          ),
          if (notice.diagnostics.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text(
              notice.diagnostics,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.35),
                fontSize: 11,
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: TextButton.icon(
                onPressed: () => _copyDiagnostics(notice),
                icon: const Icon(Icons.copy, size: 16),
                label: const Text('复制诊断信息'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _NoticeTile extends StatelessWidget {
  const _NoticeTile({required this.item, required this.onTap});

  final NoticeItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unread = !item.isRead;
    final meta = [
      if (item.department.isNotEmpty) item.department,
      if (item.publishedAt != null) formatNoticeDate(item.publishedAt),
    ].join(' · ');

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (item.isPinned)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.push_pin,
                      size: 12,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '置顶',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (unread)
                  Padding(
                    padding: const EdgeInsets.only(top: 7, right: 8),
                    child: Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                Expanded(
                  child: Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontSize: 15,
                      height: 1.45,
                      fontWeight: unread ? FontWeight.w600 : FontWeight.normal,
                      color: theme.colorScheme.onSurface
                          .withValues(alpha: unread ? 1 : 0.7),
                    ),
                  ),
                ),
                if (item.hasAttachment)
                  Padding(
                    padding: const EdgeInsets.only(left: 6, top: 3),
                    child: Icon(
                      Icons.attach_file,
                      size: 14,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.35),
                    ),
                  ),
              ],
            ),
            if (meta.isNotEmpty) ...[
              const SizedBox(height: 8),
              Padding(
                padding: EdgeInsets.only(left: unread ? 15 : 0),
                child: Text(
                  meta,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 首次加载时的骨架屏，比转圈更不像「卡住」。
class _NoticeSkeleton extends StatelessWidget {
  const _NoticeSkeleton();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final base = theme.colorScheme.onSurface.withValues(alpha: 0.06);

    Widget bar(double widthFactor, double height) {
      return FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: widthFactor,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            color: base,
            borderRadius: BorderRadius.circular(6),
          ),
        ),
      );
    }

    return AppShimmer(
      child: ListView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 8),
        itemCount: 6,
        itemBuilder: (context, index) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                bar(index.isEven ? 0.82 : 0.66, 15),
                const SizedBox(height: 8),
                bar(0.34, 11),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 有缓存但刷新失败时，在列表顶部给一条不打断阅读的提示。
class _StaleBanner extends StatelessWidget {
  const _StaleBanner({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      color: theme.colorScheme.errorContainer.withValues(alpha: 0.35),
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
      child: Row(
        children: [
          Icon(Icons.cloud_off_outlined,
              size: 16, color: theme.colorScheme.onErrorContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '显示的是上次缓存的内容',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onErrorContainer,
              ),
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('重试')),
        ],
      ),
    );
  }
}

/// 公告页标题栏的「校历」胶囊按钮，与首页「公告」入口胶囊保持一致视觉风格。
class _CalendarEntryButton extends StatelessWidget {
  const _CalendarEntryButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill =
        context.watch<NoticeEntryStyleProvider?>()?.fill ?? NoticeEntryFill.tint;
    final solid = fill == NoticeEntryFill.solid;
    final foreground = solid ? scheme.onPrimary : scheme.primary;

    return Tooltip(
      message: '校历',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(9, 5, 11, 5),
            decoration: BoxDecoration(
              color: solid
                  ? scheme.primary
                  : scheme.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: scheme.primary.withValues(alpha: solid ? 0 : 0.28),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.calendar_month_outlined,
                  size: 16,
                  color: foreground,
                ),
                const SizedBox(width: 5),
                Text(
                  '校历',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: foreground,
                    height: 1.1,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
