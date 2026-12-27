import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:JWHelper/features/library/domain/library_article.dart';
import 'package:JWHelper/features/library/presentation/library_opac_web_screen.dart';
import 'package:JWHelper/features/library/presentation/library_provider.dart';
import 'package:JWHelper/shared/motion/app_motion.dart';

/// 图书馆官网「馆务动态」与「读者服务」原生正文阅读页。
class LibraryArticleDetailScreen extends StatefulWidget {
  const LibraryArticleDetailScreen({
    super.key,
    required this.article,
  });

  final LibraryArticle article;

  static Future<void> open(BuildContext context, LibraryArticle article) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LibraryArticleDetailScreen(article: article),
      ),
    );
  }

  @override
  State<LibraryArticleDetailScreen> createState() =>
      _LibraryArticleDetailScreenState();
}

class _LibraryArticleDetailScreenState
    extends State<LibraryArticleDetailScreen> {
  LibraryArticleDetail? _detail;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load({bool forceRefresh = false}) async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await context.read<LibraryProvider>().loadArticleDetail(
            widget.article,
            forceRefresh: forceRefresh,
          );
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '').trim();
        _loading = false;
      });
    }
  }

  void _openWebFallback() {
    final uri = Uri.tryParse(widget.article.url);
    if (uri == null) return;
    LibraryOpacWebScreen.open(
      context,
      url: uri,
      title: widget.article.category.label,
    );
  }

  Future<void> _openExternal(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('无法打开该链接')),
      );
    }
  }

  void _previewImage(String url) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final screenWidth = MediaQuery.sizeOf(dialogContext).width;
        final dpr = MediaQuery.devicePixelRatioOf(dialogContext);
        final maxCacheWidth = (screenWidth * dpr * 2.5).round().clamp(1080, 2600);
        return Dialog(
          backgroundColor: Colors.black,
          insetPadding: const EdgeInsets.all(12),
          child: Stack(
            children: [
              InteractiveViewer(
                minScale: 0.8,
                maxScale: 4.0,
                child: Center(
                  child: Image.network(
                    url,
                    fit: BoxFit.contain,
                    cacheWidth: maxCacheWidth,
                  ),
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: IconButton(
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.black54,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.pop(dialogContext),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.article.category.label),
        actions: [
          IconButton(
            tooltip: '查看网页原文',
            icon: const Icon(Icons.article_outlined, size: 20),
            onPressed: _openWebFallback,
          ),
          IconButton(
            tooltip: '用浏览器打开',
            icon: const Icon(Icons.open_in_browser, size: 20),
            onPressed: () => _openExternal(widget.article.url),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _load(forceRefresh: true),
        child: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : AppMotion.standard,
          child: _loading
              ? _buildSkeleton(colorScheme)
              : _error != null
                  ? _buildError(theme, colorScheme)
                  : _buildContent(theme, colorScheme, _detail!),
        ),
      ),
    );
  }

  Widget _buildSkeleton(ColorScheme colorScheme) {
    final barColor = colorScheme.surfaceContainerHighest.withValues(alpha: 0.7);
    return ListView(
      key: const ValueKey<String>('article_loading'),
      padding: const EdgeInsets.all(20),
      children: [
        AppShimmer(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 24,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: barColor,
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              const SizedBox(height: 10),
              Container(
                height: 24,
                width: 220,
                decoration: BoxDecoration(
                  color: barColor,
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              const SizedBox(height: 16),
              Container(
                height: 14,
                width: 140,
                decoration: BoxDecoration(
                  color: barColor,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              const SizedBox(height: 26),
              for (var i = 0; i < 6; i++) ...[
                Container(
                  height: 14,
                  width: i.isEven ? double.infinity : 280,
                  decoration: BoxDecoration(
                    color: barColor,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                const SizedBox(height: 12),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildError(ThemeData theme, ColorScheme colorScheme) {
    return ListView(
      key: const ValueKey<String>('article_error'),
      padding: const EdgeInsets.all(24),
      children: [
        const SizedBox(height: 48),
        Icon(Icons.cloud_off_rounded, size: 48, color: colorScheme.outline),
        const SizedBox(height: 12),
        Text(
          _error ?? '加载失败',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 16),
        Center(
          child: Wrap(
            spacing: 10,
            children: [
              FilledButton.tonal(
                onPressed: () => _load(forceRefresh: true),
                child: const Text('重试'),
              ),
              OutlinedButton.icon(
                onPressed: _openWebFallback,
                icon: const Icon(Icons.open_in_browser, size: 17),
                label: const Text('打开原文网页'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildContent(
    ThemeData theme,
    ColorScheme colorScheme,
    LibraryArticleDetail detail,
  ) {
    final isNews = widget.article.category == LibraryArticleCategory.news;
    final tagColor = isNews ? colorScheme.primary : colorScheme.tertiary;
    final blocks = detail.effectiveBlocks;

    return ListView(
      key: const ValueKey<String>('article_ready'),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 36),
      children: [
        AppEntrance(
          slideOffset: const Offset(0, 0.03),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: tagColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      widget.article.category.label,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: tagColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (detail.publishTime.isNotEmpty ||
                      widget.article.dateText.isNotEmpty)
                    Text(
                      detail.publishTime.isNotEmpty
                          ? detail.publishTime
                          : widget.article.dateText,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              SelectableText(
                detail.title,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                  height: 1.38,
                ),
              ),
              const SizedBox(height: 14),
              const Divider(height: 1),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (blocks.isEmpty)
          Card(
            elevation: 0,
            color: colorScheme.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  const Text('该文章正文为复杂排版或嵌入内容，点击下方按钮查看原文。'),
                  const SizedBox(height: 10),
                  FilledButton.tonalIcon(
                    onPressed: _openWebFallback,
                    icon: const Icon(Icons.open_in_new_rounded, size: 17),
                    label: const Text('查看网页原文'),
                  ),
                ],
              ),
            ),
          )
        else
          for (var i = 0; i < blocks.length; i++)
            AppEntrance.staggered(
              index: i,
              maxAnimatedIndex: 10,
              slideOffset: const Offset(0, 0.02),
              child: switch (blocks[i].type) {
                LibraryArticleBlockType.heading => Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 10),
                    child: SelectableText(
                      blocks[i].text!,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: 16.5,
                        fontWeight: FontWeight.bold,
                        height: 1.45,
                      ),
                    ),
                  ),
                LibraryArticleBlockType.text => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: SelectableText(
                      blocks[i].text!,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 15,
                        height: 1.72,
                      ),
                    ),
                  ),
                LibraryArticleBlockType.image => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: _ResponsiveArticleImage(
                      imageUrl: blocks[i].imageUrl!,
                      imageWidth: blocks[i].imageWidth,
                      imageHeight: blocks[i].imageHeight,
                      onTap: () => _previewImage(blocks[i].imageUrl!),
                    ),
                  ),
              },
            ),
        if (detail.attachments.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            '相关附件',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          for (final att in detail.attachments)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppPressable(
                child: Card(
                  margin: EdgeInsets.zero,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.45),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    dense: true,
                    leading: Icon(
                      Icons.attach_file_rounded,
                      color: colorScheme.primary,
                    ),
                    title: Text(
                      att.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: const Icon(Icons.download_rounded, size: 19),
                    onTap: () => _openExternal(att.url),
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _ResponsiveArticleImage extends StatelessWidget {
  const _ResponsiveArticleImage({
    required this.imageUrl,
    required this.imageWidth,
    required this.imageHeight,
    required this.onTap,
  });

  final String imageUrl;
  final double? imageWidth;
  final double? imageHeight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final screenSize = MediaQuery.sizeOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final contentMaxWidth = math.min(constraints.maxWidth, 680.0);
        final screenHeightCap = (screenSize.height * 0.58).clamp(220.0, 540.0);

        final hasDimensions = imageWidth != null &&
            imageHeight != null &&
            imageWidth! > 0 &&
            imageHeight! > 0;

        double maxWidth = contentMaxWidth;
        double maxHeight = screenHeightCap;
        BoxFit fit = BoxFit.contain;

        if (hasDimensions) {
          final aspect = imageWidth! / imageHeight!;
          if (aspect < 0.45) {
            // 超长竖图海报按内容宽度完整铺开，避免被高度上限压成细条。
            maxWidth = contentMaxWidth;
            maxHeight = double.infinity;
            fit = BoxFit.fitWidth;
          } else if (imageWidth! <= 320 && imageHeight! > imageWidth!) {
            // 书封等小型竖版配图按屏幕宽度自适应居中展示，避免被拉满整行过高。
            maxWidth = math.min(
              contentMaxWidth,
              math.max(imageWidth!, screenSize.width * 0.52).clamp(180.0, 340.0),
            );
            maxHeight = screenHeightCap;
            fit = BoxFit.contain;
          }
        }

        final cacheWidth = (maxWidth * dpr).round().clamp(360, 1440);
        final placeholderAspect = hasDimensions
            ? (imageWidth! / imageHeight!).clamp(0.5, 2.2)
            : (16 / 9);
        final placeholderHeight = (maxWidth / placeholderAspect)
            .clamp(140.0, math.min(screenHeightCap, 280.0))
            .toDouble();

        return Center(
          child: AppPressable(
            pressedScale: 0.985,
            child: GestureDetector(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: maxWidth,
                  maxHeight: maxHeight,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.network(
                    imageUrl,
                    fit: fit,
                    cacheWidth: cacheWidth,
                    loadingBuilder: (context, child, progress) {
                      if (progress == null) return child;
                      return Container(
                        width: maxWidth,
                        height: placeholderHeight,
                        color: colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.45),
                        child: const Center(
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      );
                    },
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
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
