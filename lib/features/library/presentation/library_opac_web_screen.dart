import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:JWHelper/core/security/app_security.dart';
import 'package:JWHelper/features/library/domain/library_book.dart';
import 'package:JWHelper/features/library/domain/opac_url_builder.dart';
import 'package:JWHelper/features/library/presentation/book_detail_screen.dart';
import 'package:JWHelper/features/library/presentation/library_provider.dart';
import 'package:JWHelper/shared/motion/app_motion.dart';

/// Interlib OPAC（`https://lib.sdpei.edu.cn:8088/opac/`）内置浏览页。
///
/// 用来补齐智慧山体接口缺少的：完整索书号、济南/日照具体书库位置、实时在架状态
/// 与 2019 年后新书。走真实 WebView 内核，遇到验证码由用户在页面自然完成。
class LibraryOpacWebScreen extends StatefulWidget {
  const LibraryOpacWebScreen({
    super.key,
    required this.url,
    this.title = 'OPAC 实时馆藏',
    this.highlightCampus = '',
  });

  final Uri url;
  final String title;
  final String highlightCampus;

  static Future<void> open(
    BuildContext context, {
    required Uri url,
    String title = 'OPAC 实时馆藏',
    String highlightCampus = '',
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LibraryOpacWebScreen(
          url: url,
          title: title,
          highlightCampus: highlightCampus,
        ),
      ),
    );
  }

  @override
  State<LibraryOpacWebScreen> createState() => _LibraryOpacWebScreenState();
}

class _LibraryOpacWebScreenState extends State<LibraryOpacWebScreen> {
  WebViewController? _controller;
  bool _isSupported = true;
  bool _isLoading = true;
  bool _canGoBack = false;
  bool _canGoForward = false;
  String? _detectedBookrecno;
  bool _savingFavorite = false;

  /// 仅注入轻量移动端 viewport 与横向滚动样式，不触碰任何表单、脚本或验证码逻辑。
  static const String _mobilePolishJs = '''
(function() {
  try {
    var head = document.head || document.getElementsByTagName('head')[0];
    if (head && !document.querySelector('meta[name="viewport"]')) {
      var meta = document.createElement('meta');
      meta.name = 'viewport';
      meta.content = 'width=device-width, initial-scale=1.0, maximum-scale=3.0, user-scalable=yes';
      head.appendChild(meta);
    }
    if (head && !document.getElementById('jwhelper-opac-style')) {
      var style = document.createElement('style');
      style.id = 'jwhelper-opac-style';
      style.textContent = 'html, body { max-width: 100%; overflow-x: auto; -webkit-text-size-adjust: 100%; } table { max-width: 100%; }';
      head.appendChild(style);
    }
  } catch (_) {}
})();
''';

  @override
  void initState() {
    super.initState();
    _isSupported = WebViewPlatform.instance != null;
    _detectedBookrecno = OpacUrlBuilder.extractBookrecno(widget.url.toString());
    if (!_isSupported) {
      _isLoading = false;
      return;
    }

    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0x00000000))
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (!AppSecurity.isAllowedWebViewNavigation(uri)) {
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onUrlChange: (change) {
            _updateDetectedBookrecno(change.url);
          },
          onPageStarted: (url) {
            _updateDetectedBookrecno(url);
            if (mounted) setState(() => _isLoading = true);
          },
          onPageFinished: (url) async {
            _updateDetectedBookrecno(url);
            await _controller?.runJavaScript(_mobilePolishJs);
            await _syncNavState();
            if (mounted) setState(() => _isLoading = false);
          },
          onWebResourceError: (_) {
            if (mounted) setState(() => _isLoading = false);
          },
        ),
      );

    final platformController = _controller?.platform;
    if (platformController is AndroidWebViewController) {
      platformController
        ..setAllowFileAccess(false)
        ..setAllowContentAccess(false);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _controller?.loadRequest(widget.url);
    });
  }

  void _updateDetectedBookrecno(String? url) {
    final next = OpacUrlBuilder.extractBookrecno(url);
    if (next != _detectedBookrecno && mounted) {
      setState(() => _detectedBookrecno = next);
    }
  }

  LibraryProvider? _maybeLibraryProvider(BuildContext context) {
    try {
      return Provider.of<LibraryProvider>(context, listen: false);
    } on ProviderNotFoundException {
      return null;
    }
  }

  Future<void> _openNativeDetailForDetectedBook() async {
    final recno = _detectedBookrecno;
    if (recno == null || recno.isEmpty) return;
    final provider = _maybeLibraryProvider(context);
    var summary = LibraryBookSummary(
      title: 'OPAC 图书 #$recno',
      bookrecno: recno,
    );
    if (provider != null) {
      final enrichment = await provider.loadOpacEnrichment(
        recno,
        includeBiblio: true,
      );
      if (!mounted) return;
      final bib = enrichment?.biblio;
      if (bib != null && bib.title.isNotEmpty) {
        summary = LibraryBookSummary(
          title: bib.title,
          author: bib.author,
          publisher: bib.publisher,
          callNo: bib.classNo.isNotEmpty
              ? bib.classNo
              : (enrichment?.fullCallNo.split('/').first ?? ''),
          bookrecno: recno,
          isbn: bib.isbn,
        );
      }
    }
    if (!mounted) return;
    await BookDetailScreen.open(context, summary);
  }

  Future<void> _toggleFavoriteForDetectedBook() async {
    final recno = _detectedBookrecno;
    final provider = _maybeLibraryProvider(context);
    if (recno == null || recno.isEmpty || provider == null || _savingFavorite) {
      return;
    }
    setState(() => _savingFavorite = true);
    try {
      final enrichment = await provider.loadOpacEnrichment(
        recno,
        includeBiblio: true,
      );
      if (!mounted) return;
      final bib = enrichment?.biblio;
      final title = bib?.title.isNotEmpty == true
          ? bib!.title
          : 'OPAC 图书 #$recno';
      final summary = LibraryBookSummary(
        title: title,
        author: bib?.author ?? '',
        publisher: bib?.publisher ?? '',
        callNo: bib?.classNo.isNotEmpty == true
            ? bib!.classNo
            : (enrichment?.fullCallNo.split('/').first ?? ''),
        bookrecno: recno,
        isbn: bib?.isbn ?? '',
      );
      final added = await provider.toggleFavorite(
        summary,
        enrichment: enrichment,
        preferredCampus: widget.highlightCampus,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            added ? '已收藏《$title》到 3D 图书书架' : '已从收藏书架移除《$title》',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _savingFavorite = false);
    }
  }

  Future<void> _syncNavState() async {
    final controller = _controller;
    if (controller == null) return;
    final back = await controller.canGoBack();
    final forward = await controller.canGoForward();
    if (!mounted) return;
    setState(() {
      _canGoBack = back;
      _canGoForward = forward;
    });
  }

  Future<void> _openInBrowser() async {
    final target = await _controller?.currentUrl();
    final uri = (target != null ? Uri.tryParse(target) : null) ?? widget.url;
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('无法打开系统浏览器')),
      );
    }
  }

  void _showLocationGuide() {
    final theme = Theme.of(context);
    final campus = widget.highlightCampus;
    final groups = <String, List<OpacLocationCode>>{};
    for (final loc in OpacUrlBuilder.campusLocations) {
      groups.putIfAbsent(loc.campus, () => []).add(loc);
    }

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.7,
            ),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              children: [
                Text(
                  '校区馆藏书库代码速查',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  campus.isEmpty
                      ? '在 OPAC 详情页看到分馆或馆藏地名称时，可参考下方对应书库。'
                      : '当前课表校区：$campus校区（已为你高亮对应书库）',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                  ),
                ),
                const SizedBox(height: 16),
                for (final entry in groups.entries) ...[
                  Row(
                    children: [
                      Text(
                        entry.key == '通用' ? '通用馆藏' : '${entry.key}校区',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: entry.key == campus
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurface,
                        ),
                      ),
                      if (entry.key == campus) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '当前校区',
                            style: TextStyle(
                              fontSize: 10,
                              color: theme.colorScheme.onPrimaryContainer,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: entry.value.map((loc) {
                      final isHighlighted = entry.key == campus;
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: isHighlighted
                              ? theme.colorScheme.primaryContainer
                                  .withValues(alpha: 0.55)
                              : theme.colorScheme.surfaceContainerHighest
                                  .withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isHighlighted
                                ? theme.colorScheme.primary
                                    .withValues(alpha: 0.45)
                                : Colors.transparent,
                          ),
                        ),
                        child: Text(
                          '${loc.name} (${loc.code})',
                          style: const TextStyle(fontSize: 12),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: '书库代码速查',
            icon: const Icon(Icons.location_on_outlined),
            onPressed: _showLocationGuide,
          ),
          IconButton(
            tooltip: '用浏览器打开',
            icon: const Icon(Icons.open_in_browser),
            onPressed: _openInBrowser,
          ),
        ],
      ),
      body: _isSupported ? _buildWebView() : _buildUnsupported(),
      bottomNavigationBar: _isSupported ? _buildBottomBar() : null,
    );
  }

  Widget _buildWebView() {
    return Stack(
      children: [
        WebViewWidget(controller: _controller!),
        if (_isLoading)
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(minHeight: 2.5),
          ),
      ],
    );
  }

  Widget _buildBottomBar() {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final recno = _detectedBookrecno;
    final provider = _maybeLibraryProvider(context);
    final isFav = recno != null &&
        provider != null &&
        context.select<LibraryProvider, bool>(
          (p) => p.favorites.any((e) => e.bookrecno == recno),
        );

    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedSize(
              duration: AppMotion.fast,
              curve: AppMotion.easeOut,
              child: recno == null || provider == null
                  ? const SizedBox.shrink()
                  : Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                      decoration: BoxDecoration(
                        color: colorScheme.primaryContainer
                            .withValues(alpha: 0.45),
                        border: Border(
                          top: BorderSide(
                            color: colorScheme.primary.withValues(alpha: 0.2),
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.auto_awesome_rounded,
                            size: 16,
                            color: colorScheme.primary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '已识别 OPAC 图书 #$recno',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: colorScheme.onPrimaryContainer,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: _openNativeDetailForDetectedBook,
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            child: const Text('原生详情', style: TextStyle(fontSize: 12)),
                          ),
                          const SizedBox(width: 4),
                          FilledButton.tonalIcon(
                            onPressed: _savingFavorite
                                ? null
                                : _toggleFavoriteForDetectedBook,
                            icon: _savingFavorite
                                ? const SizedBox(
                                    width: 13,
                                    height: 13,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Icon(
                                    isFav
                                        ? Icons.favorite_rounded
                                        : Icons.favorite_border_rounded,
                                    size: 15,
                                    color: isFav ? colorScheme.error : null,
                                  ),
                            label: Text(
                              isFav ? '已收藏' : '收进书架',
                              style: const TextStyle(fontSize: 12),
                            ),
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                IconButton(
                  tooltip: '后退',
                  icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
                  onPressed: _canGoBack
                      ? () async {
                          await _controller?.goBack();
                          await _syncNavState();
                        }
                      : null,
                ),
                IconButton(
                  tooltip: '前进',
                  icon: const Icon(
                    Icons.arrow_forward_ios_rounded,
                    size: 18,
                  ),
                  onPressed: _canGoForward
                      ? () async {
                          await _controller?.goForward();
                          await _syncNavState();
                        }
                      : null,
                ),
                IconButton(
                  tooltip: '刷新',
                  icon: const Icon(Icons.refresh_rounded, size: 21),
                  onPressed: () => _controller?.reload(),
                ),
                IconButton(
                  tooltip: '返回 OPAC 首页',
                  icon: const Icon(Icons.home_outlined, size: 21),
                  onPressed: () => _controller
                      ?.loadRequest(Uri.parse(OpacUrlBuilder.opacBaseUrl)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUnsupported() {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.web_asset_off,
              size: 44,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 12),
            const Text(
              '当前平台不支持应用内网页',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              '可以点击下方按钮直接用系统浏览器打开 Interlib OPAC 查看完整索书号与馆藏位置。',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _openInBrowser,
              icon: const Icon(Icons.open_in_browser, size: 18),
              label: const Text('用系统浏览器打开 OPAC'),
            ),
          ],
        ),
      ),
    );
  }
}
