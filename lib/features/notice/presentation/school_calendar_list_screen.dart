import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:JWHelper/shared/motion/app_motion.dart';
import 'package:provider/provider.dart';
import 'package:JWHelper/features/attendance/presentation/attendance_account_form.dart';
import 'package:JWHelper/features/notice/data/merge_portal_calendar_source.dart';
import 'package:JWHelper/features/notice/data/notice_source.dart';
import 'package:JWHelper/features/notice/domain/school_calendar_item.dart';
import 'package:JWHelper/features/notice/presentation/notice_web_screen.dart';
import 'package:JWHelper/features/notice/presentation/school_calendar_detail_screen.dart';
import 'package:JWHelper/features/notice/presentation/school_calendar_provider.dart';

/// 校历列表页。
///
/// 从通知公告页标题栏的日历按钮进入，展示学校发布的各学期校历；
/// 点击任意学期即可打开校历图片查看器。
class SchoolCalendarListScreen extends StatefulWidget {
  const SchoolCalendarListScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const SchoolCalendarListScreen(),
      ),
    );
  }

  @override
  State<SchoolCalendarListScreen> createState() =>
      _SchoolCalendarListScreenState();
}

class _SchoolCalendarListScreenState extends State<SchoolCalendarListScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final calendar = context.read<SchoolCalendarProvider>();
      if (!calendar.hasLoaded || calendar.items.isEmpty) {
        calendar.refresh();
      }
    });
  }

  Future<void> _bindAccount() async {
    final saved = await AttendanceAccountDialog.show(context);
    if (!mounted || !saved) return;
    await context.read<SchoolCalendarProvider>().refresh();
  }

  void _openWeb() {
    NoticeWebScreen.open(
      context,
      url: Uri.parse(MergePortalCalendarSource.queryPageUrl),
      title: '校历',
    );
  }

  Future<void> _copyDiagnostics(SchoolCalendarProvider calendar) async {
    final text = [
      calendar.errorMessage ?? '',
      calendar.diagnostics,
      calendar.structureSummary,
    ].where((e) => e.trim().isNotEmpty).join('\n\n');

    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('诊断信息已复制，可直接粘贴反馈')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final calendar = context.watch<SchoolCalendarProvider>();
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
            const Text('校历', style: TextStyle(fontWeight: FontWeight.bold)),
            if (calendar.items.isNotEmpty)
              Text(
                '共 ${calendar.items.length} 份',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.normal,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                ),
              ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '刷新',
            icon: const Icon(Icons.refresh),
            onPressed: calendar.isRefreshing ? null : () => calendar.refresh(),
          ),
          IconButton(
            tooltip: '网页版',
            icon: const Icon(Icons.open_in_browser),
            onPressed: _openWeb,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => calendar.refresh(),
        child: _buildBody(calendar),
      ),
    );
  }

  Widget _buildBody(SchoolCalendarProvider calendar) {
    if (calendar.items.isEmpty) {
      if (calendar.isLoading || calendar.isRefreshing) {
        return const _CalendarSkeleton();
      }
      if (calendar.errorMessage != null) {
        return _buildError(calendar);
      }
      return _buildEmpty();
    }

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: calendar.items.length + (calendar.errorMessage != null ? 1 : 0),
      itemBuilder: (context, index) {
        if (calendar.errorMessage != null) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _CalendarStaleBanner(onRetry: () => calendar.refresh()),
            );
          }
          index -= 1;
        }

        final item = calendar.items[index];
        final tile = Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _CalendarCard(
            item: item,
            isLatest: index == 0,
            onTap: () => SchoolCalendarDetailScreen.open(context, item),
          ),
        );

        return AppEntrance.staggered(
          index: index,
          maxAnimatedIndex: 8,
          step: const Duration(milliseconds: 26),
          duration: const Duration(milliseconds: 220),
          slideOffset: const Offset(0, 0.06),
          child: AppPressable(child: tile),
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
            Icons.calendar_month_outlined,
            size: 44,
            color: theme.colorScheme.onSurface.withValues(alpha: 0.35),
          ),
          const SizedBox(height: 12),
          Center(
            child: Text(
              '暂无校历数据',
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

  Widget _buildError(SchoolCalendarProvider calendar) {
    final theme = Theme.of(context);
    final kind = calendar.errorKind;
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
            calendar.errorMessage ?? '加载校历失败',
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
                OutlinedButton(
                  onPressed: () => calendar.refresh(),
                  child: const Text('重试'),
                ),
                OutlinedButton(onPressed: _openWeb, child: const Text('网页版')),
              ],
            ),
          ),
          if (calendar.diagnostics.isNotEmpty ||
              calendar.structureSummary.isNotEmpty) ...[
            const SizedBox(height: 24),
            if (calendar.diagnostics.isNotEmpty)
              Text(
                calendar.diagnostics,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.35),
                  fontSize: 11,
                ),
              ),
            const SizedBox(height: 8),
            Center(
              child: TextButton.icon(
                onPressed: () => _copyDiagnostics(calendar),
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

class _CalendarCard extends StatelessWidget {
  const _CalendarCard({
    required this.item,
    required this.isLatest,
    required this.onTap,
  });

  final SchoolCalendarItem item;
  final bool isLatest;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final meta = [
      if (item.school.isNotEmpty) item.school,
      if (item.imageSources.length > 1) '共 ${item.imageSources.length} 张图片',
    ].join(' · ');

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: theme.dividerColor,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.calendar_month_outlined,
                  color: theme.colorScheme.primary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              height: 1.35,
                            ),
                          ),
                        ),
                        if (isLatest) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primary
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '最新',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (meta.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        meta,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurface
                              .withValues(alpha: 0.55),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.chevron_right,
                size: 20,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.4),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CalendarSkeleton extends StatelessWidget {
  const _CalendarSkeleton();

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
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        itemCount: 6,
        itemBuilder: (context, index) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: theme.dividerColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bar(index.isEven ? 0.72 : 0.58, 15),
                  const SizedBox(height: 8),
                  bar(0.32, 11),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _CalendarStaleBanner extends StatelessWidget {
  const _CalendarStaleBanner({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(10),
      ),
      padding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
      child: Row(
        children: [
          Icon(
            Icons.cloud_off_outlined,
            size: 16,
            color: theme.colorScheme.onErrorContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '刷新失败，当前显示已加载的校历',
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
