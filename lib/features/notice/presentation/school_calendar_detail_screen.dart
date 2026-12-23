import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';
import 'package:JWHelper/features/notice/data/merge_portal_calendar_source.dart';
import 'package:JWHelper/features/notice/domain/school_calendar_item.dart';
import 'package:JWHelper/features/notice/presentation/notice_web_screen.dart';
import 'package:JWHelper/features/notice/presentation/school_calendar_provider.dart';
import 'package:JWHelper/shared/motion/app_motion.dart';

/// 校历图片详情页。
///
/// 支持单张或多张校历图片浏览，提供双指缩放、双击放大/还原、重新加载与
/// 导出到系统其他应用打开。
class SchoolCalendarDetailScreen extends StatefulWidget {
  const SchoolCalendarDetailScreen({super.key, required this.item});

  final SchoolCalendarItem item;

  static Future<void> open(BuildContext context, SchoolCalendarItem item) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SchoolCalendarDetailScreen(item: item),
      ),
    );
  }

  @override
  State<SchoolCalendarDetailScreen> createState() =>
      _SchoolCalendarDetailScreenState();
}

class _SchoolCalendarDetailScreenState
    extends State<SchoolCalendarDetailScreen> {
  final PageController _pageController = PageController();
  final Map<int, Future<Uint8List?>> _pageFutures = {};
  final Map<int, Uint8List> _loadedBytes = {};
  int _currentPage = 0;
  bool _isExporting = false;
  bool _isZoomed = false;

  @override
  void initState() {
    super.initState();
    _initFutures();
  }

  @override
  void didUpdateWidget(covariant SchoolCalendarDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item != widget.item) {
      _pageFutures.clear();
      _loadedBytes.clear();
      _currentPage = 0;
      _isZoomed = false;
      _initFutures();
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _initFutures() {
    for (var i = 0; i < widget.item.imageSources.length; i++) {
      _startLoadPage(i, forceRefresh: false);
    }
  }

  void _startLoadPage(int index, {required bool forceRefresh}) {
    if (index < 0 || index >= widget.item.imageSources.length) return;
    final src = widget.item.imageSources[index];
    final provider = context.read<SchoolCalendarProvider>();
    final future = provider.loadImage(src, forceRefresh: forceRefresh);
    _pageFutures[index] = future;
    future.then((bytes) {
      if (!mounted) return;
      if (_pageFutures[index] != future) return;
      if (bytes != null && bytes.isNotEmpty) {
        setState(() {
          _loadedBytes[index] = bytes;
        });
      }
    });
  }

  void _reloadCurrentPage() {
    if (!widget.item.hasImage) return;
    setState(() {
      _loadedBytes.remove(_currentPage);
      _startLoadPage(_currentPage, forceRefresh: true);
    });
  }

  void _openPortalWeb() {
    NoticeWebScreen.open(
      context,
      url: Uri.parse(MergePortalCalendarSource.queryPageUrl),
      title: widget.item.title,
    );
  }

  Future<void> _openInExternalApp() async {
    if (_isExporting) return;
    final bytes = _loadedBytes[_currentPage];
    if (bytes == null || bytes.isEmpty) return;

    setState(() => _isExporting = true);
    final path = await context.read<SchoolCalendarProvider>().exportTempImage(
          widget.item,
          bytes,
          pageIndex: _currentPage,
        );
    if (!mounted) return;
    setState(() => _isExporting = false);

    if (path == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('校历图片导出失败')),
      );
      return;
    }

    final result = await OpenFilex.open(path);
    if (!mounted) return;
    if (result.type != ResultType.done) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('图片已保存到 $path，但没有可打开它的应用'),
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final images = widget.item.imageSources;
    final currentBytes = _loadedBytes[_currentPage];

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
            Text(
              widget.item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            if (images.length > 1)
              Text(
                '第 ${_currentPage + 1} / ${images.length} 张',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.normal,
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.55),
                ),
              ),
          ],
        ),
        actions: [
          if (widget.item.hasImage)
            IconButton(
              tooltip: '重新加载',
              icon: const Icon(Icons.refresh),
              onPressed: _reloadCurrentPage,
            ),
          if (widget.item.hasImage)
            IconButton(
              tooltip: '用其他应用打开',
              icon: _isExporting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.open_in_new),
              onPressed: currentBytes == null || _isExporting
                  ? null
                  : _openInExternalApp,
            ),
        ],
      ),
      body: _buildBody(images),
    );
  }

  Widget _buildBody(List<String> images) {
    if (images.isEmpty) {
      return _buildNoImageState();
    }

    if (images.length == 1) {
      return _CalendarImagePage(
        key: ValueKey('calendar-page-0-${images.first.hashCode}'),
        future: _pageFutures[0]!,
        onRetry: _reloadCurrentPage,
        onOpenPortal: _openPortalWeb,
        onZoomChanged: (zoomed) {
          if (_isZoomed != zoomed && mounted) {
            setState(() => _isZoomed = zoomed);
          }
        },
      );
    }

    return PageView.builder(
      controller: _pageController,
      physics: _isZoomed
          ? const NeverScrollableScrollPhysics()
          : const PageScrollPhysics(),
      itemCount: images.length,
      onPageChanged: (index) {
        setState(() {
          _currentPage = index;
          _isZoomed = false;
        });
      },
      itemBuilder: (context, index) {
        return _CalendarImagePage(
          key: ValueKey('calendar-page-$index-${images[index].hashCode}'),
          future: _pageFutures[index]!,
          onRetry: () {
            setState(() {
              _loadedBytes.remove(index);
              _startLoadPage(index, forceRefresh: true);
            });
          },
          onOpenPortal: _openPortalWeb,
          onZoomChanged: (zoomed) {
            if (index == _currentPage && _isZoomed != zoomed && mounted) {
              setState(() => _isZoomed = zoomed);
            }
          },
        );
      },
    );
  }

  Widget _buildNoImageState() {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.calendar_today_outlined,
              size: 44,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.35),
            ),
            const SizedBox(height: 14),
            Text(
              '该校历暂无可展示的图片',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.75),
              ),
            ),
            const SizedBox(height: 18),
            OutlinedButton.icon(
              onPressed: _openPortalWeb,
              icon: const Icon(Icons.open_in_browser, size: 18),
              label: const Text('打开门户网页'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CalendarImagePage extends StatefulWidget {
  const _CalendarImagePage({
    super.key,
    required this.future,
    required this.onRetry,
    required this.onOpenPortal,
    required this.onZoomChanged,
  });

  final Future<Uint8List?> future;
  final VoidCallback onRetry;
  final VoidCallback onOpenPortal;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_CalendarImagePage> createState() => _CalendarImagePageState();
}

class _CalendarImagePageState extends State<_CalendarImagePage> {
  final TransformationController _transformController =
      TransformationController();
  TapDownDetails? _doubleTapDetails;

  @override
  void initState() {
    super.initState();
    _transformController.addListener(_handleTransformChange);
  }

  @override
  void didUpdateWidget(covariant _CalendarImagePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.future != widget.future) {
      _transformController.value = Matrix4.identity();
    }
  }

  @override
  void dispose() {
    _transformController
      ..removeListener(_handleTransformChange)
      ..dispose();
    super.dispose();
  }

  void _handleTransformChange() {
    final scale = _transformController.value.getMaxScaleOnAxis();
    widget.onZoomChanged(scale > 1.05);
  }

  void _handleDoubleTap() {
    final currentScale = _transformController.value.getMaxScaleOnAxis();
    if (currentScale > 1.05) {
      _transformController.value = Matrix4.identity();
      return;
    }

    const targetScale = 2.5;
    final position = _doubleTapDetails?.localPosition ?? Offset.zero;
    final matrix = Matrix4.identity()
      ..translateByDouble(
        -position.dx * (targetScale - 1),
        -position.dy * (targetScale - 1),
        0,
        1,
      )
      ..scaleByDouble(targetScale, targetScale, 1, 1);
    _transformController.value = matrix;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return FutureBuilder<Uint8List?>(
      future: widget.future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 14),
                Text(
                  '正在加载校历图片…',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                  ),
                ),
              ],
            ),
          );
        }

        final bytes = snapshot.data;
        if (bytes == null || bytes.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.broken_image_outlined,
                    size: 44,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.4),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '校历图片加载失败，请检查网络后重试',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color:
                          theme.colorScheme.onSurface.withValues(alpha: 0.75),
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      FilledButton(
                        onPressed: widget.onRetry,
                        child: const Text('重试'),
                      ),
                      OutlinedButton.icon(
                        onPressed: widget.onOpenPortal,
                        icon: const Icon(Icons.open_in_browser, size: 18),
                        label: const Text('打开门户网页'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }

        final screen = MediaQuery.sizeOf(context);
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final maxCacheWidth = (screen.width * dpr * 2.5).round().clamp(1200, 2600);

        return AppEntrance(
          duration: const Duration(milliseconds: 260),
          beginScale: 0.985,
          child: GestureDetector(
            onDoubleTapDown: (details) => _doubleTapDetails = details,
            onDoubleTap: _handleDoubleTap,
            child: InteractiveViewer(
              transformationController: _transformController,
              minScale: 0.8,
              maxScale: 6.0,
              boundaryMargin: const EdgeInsets.all(24),
              child: SizedBox.expand(
                child: Image.memory(
                  bytes,
                  fit: BoxFit.contain,
                  cacheWidth: maxCacheWidth,
                  gaplessPlayback: true,
                  errorBuilder: (_, __, ___) => Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('校历图片解码失败'),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: widget.onRetry,
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
