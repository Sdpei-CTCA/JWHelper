import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:JWHelper/features/library/data/book_cover_service.dart';
import 'package:JWHelper/features/library/presentation/library_provider.dart';
import 'package:JWHelper/shared/motion/app_motion.dart';

/// 零网络依赖的图书书脊封面组件，根据中图分类号生成和谐渐变配色。
///
/// 避免直接请求 Interlib 的明文 HTTP 封面源，严格遵守 Android 网络安全配置与 iOS ATS。
class BookCoverBadge extends StatelessWidget {
  const BookCoverBadge({
    super.key,
    required this.title,
    this.callNo = '',
    this.width = 58,
    this.height = 80,
  });

  final String title;
  final String callNo;
  final double width;
  final double height;

  /// 根据中图分类号首字母/二级类目映射书封主色与深色。
  static (Color start, Color end) paletteForCallNo(String rawCallNo) {
    final code = rawCallNo.trim().toUpperCase();
    if (code.startsWith('G8')) {
      return (const Color(0xFF0E7C7B), const Color(0xFF0A4D68)); // 体育科学：青蓝
    }
    if (code.isEmpty) {
      return (const Color(0xFF52667A), const Color(0xFF334155));
    }
    return switch (code[0]) {
      'A' || 'D' => (const Color(0xFF9F2B2B), const Color(0xFF6B1D1D)), // 政法/马列：绛红
      'B' => (const Color(0xFF5B4B8A), const Color(0xFF372C5F)), // 哲学：靛紫
      'C' || 'F' => (const Color(0xFF2B6CB0), const Color(0xFF1A365D)), // 社科经济：深蓝
      'G' => (const Color(0xFF2F855A), const Color(0xFF1F543A)), // 文教：森绿
      'H' => (const Color(0xFF97266D), const Color(0xFF5F1846)), // 语言：玫紫
      'I' => (const Color(0xFFC05621), const Color(0xFF7B341E)), // 文学：暖陶
      'J' => (const Color(0xFFB7791F), const Color(0xFF744210)), // 艺术：赭金
      'K' => (const Color(0xFF7B5E3B), const Color(0xFF4A3722)), // 历史：古铜
      'O' || 'N' => (const Color(0xFF3C5A99), const Color(0xFF24345E)), // 数理：钴蓝
      'P' || 'Q' => (const Color(0xFF2C7A7B), const Color(0xFF1D4D4F)), // 生物/地学：松青
      'R' => (const Color(0xFF1E8E6E), const Color(0xFF115E49)), // 医药：翡翠
      'T' || 'U' || 'V' => (const Color(0xFF385F71), const Color(0xFF1F3642)), // 工业科技：钢青
      _ => (const Color(0xFF4A5568), const Color(0xFF2D3748)),
    };
  }

  String get _shortCallNo {
    final trimmed = callNo.trim();
    if (trimmed.isEmpty) return '馆藏';
    return trimmed.length > 7 ? trimmed.substring(0, 7) : trimmed;
  }

  String get _leadChar {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return '书';
    return trimmed.characters.first;
  }

  @override
  Widget build(BuildContext context) {
    final (start, end) = paletteForCallNo(callNo);
    final isCompact = width < 68;
    final radius = BorderRadius.circular(isCompact ? 8 : 12);

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [start, end],
        ),
        boxShadow: [
          BoxShadow(
            color: end.withValues(alpha: 0.28),
            blurRadius: isCompact ? 6 : 12,
            offset: Offset(0, isCompact ? 3 : 5),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // 左侧书脊折痕高光
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: isCompact ? 5 : 7,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.16),
                border: Border(
                  right: BorderSide(
                    color: Colors.white.withValues(alpha: 0.22),
                    width: 0.7,
                  ),
                ),
              ),
            ),
          ),
          // 装饰性细框线
          Positioned.fill(
            left: isCompact ? 9 : 13,
            right: isCompact ? 5 : 8,
            top: isCompact ? 6 : 9,
            bottom: isCompact ? 6 : 9,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _shortCallNo,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.86),
                    fontSize: isCompact ? 8.5 : 10,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.2,
                  ),
                ),
                Align(
                  alignment: Alignment.center,
                  child: Text(
                    _leadChar,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.96),
                      fontSize: isCompact ? 22 : 30,
                      fontWeight: FontWeight.bold,
                      height: 1.0,
                    ),
                  ),
                ),
                Container(
                  height: 2,
                  width: isCompact ? 22 : 32,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 智能图书封面组件：开启自动封面且具备有效 ISBN 时，异步加载真实封面并以
/// 柔和的淡入缩放过渡替换中图分类书脊兜底封面；可选绑定 [heroTag] 实现跨页飞行过渡。
class BookCoverView extends StatefulWidget {
  const BookCoverView({
    super.key,
    required this.title,
    this.callNo = '',
    this.isbn,
    this.bookrecno = '',
    this.width = 58,
    this.height = 80,
    this.heroTag,
  });

  final String title;
  final String callNo;
  final String? isbn;
  final String bookrecno;
  final double width;
  final double height;
  final String? heroTag;

  @override
  State<BookCoverView> createState() => _BookCoverViewState();
}

class _BookCoverViewState extends State<BookCoverView> {
  Uint8List? _coverBytes;
  String _requestedKey = '';
  bool _lastEnabled = false;

  @override
  void didUpdateWidget(covariant BookCoverView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isbn != widget.isbn ||
        oldWidget.bookrecno != widget.bookrecno) {
      _coverBytes = null;
      _requestedKey = '';
    }
  }

  void _syncCoverLoad({
    required LibraryProvider? provider,
    required bool enabled,
  }) {
    if (provider == null) return;
    final cleanIsbn = BookCoverService.normalizeIsbn(widget.isbn ?? '');
    final cleanRecno = widget.bookrecno.trim();

    if (!enabled) {
      if (_coverBytes != null || _lastEnabled) {
        _coverBytes = null;
        _requestedKey = '';
        _lastEnabled = false;
      }
      return;
    }
    _lastEnabled = true;

    final reqKey = '$cleanIsbn|$cleanRecno';
    if ((cleanIsbn.isEmpty && cleanRecno.isEmpty) || _requestedKey == reqKey) {
      return;
    }
    _requestedKey = reqKey;

    provider
        .loadBookCover(cleanIsbn, bookrecno: cleanRecno)
        .then((bytes) {
      if (!mounted || _requestedKey != reqKey) return;
      if (bytes != null && bytes.isNotEmpty) {
        setState(() => _coverBytes = bytes);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    LibraryProvider? provider;
    var enabled = false;
    try {
      provider = Provider.of<LibraryProvider>(context, listen: false);
      enabled = context.select<LibraryProvider, bool>((p) => p.autoFetchCovers);
    } on ProviderNotFoundException {
      provider = null;
    }
    _syncCoverLoad(provider: provider, enabled: enabled);

    final isCompact = widget.width < 68;
    final radius = BorderRadius.circular(isCompact ? 8 : 12);
    final bytes = _coverBytes;
    final cacheWidth =
        (widget.width * MediaQuery.devicePixelRatioOf(context))
            .round()
            .clamp(64, 480);

    final coverChild = AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : AppMotion.standard,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1.0).animate(animation),
          child: child,
        ),
      ),
      child: bytes != null
          ? Container(
              key: ValueKey<String>('img_$_requestedKey'),
              width: widget.width,
              height: widget.height,
              decoration: BoxDecoration(
                borderRadius: radius,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.16),
                    blurRadius: isCompact ? 6 : 12,
                    offset: Offset(0, isCompact ? 3 : 5),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.memory(
                    bytes,
                    fit: BoxFit.cover,
                    cacheWidth: cacheWidth,
                    filterQuality: FilterQuality.medium,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => BookCoverBadge(
                      title: widget.title,
                      callNo: widget.callNo,
                      width: widget.width,
                      height: widget.height,
                    ),
                  ),
                  // 左侧微弱书脊折光，保持实体书质感
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: isCompact ? 4 : 6,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.black.withValues(alpha: 0.18),
                            Colors.white.withValues(alpha: 0.10),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            )
          : KeyedSubtree(
              key: const ValueKey<String>('badge_fallback'),
              child: BookCoverBadge(
                title: widget.title,
                callNo: widget.callNo,
                width: widget.width,
                height: widget.height,
              ),
            ),
    );

    final boundedCover = RepaintBoundary(child: coverChild);
    if (widget.heroTag == null || widget.heroTag!.isEmpty) {
      return boundedCover;
    }

    return Hero(
      tag: widget.heroTag!,
      child: Material(
        color: Colors.transparent,
        child: boundedCover,
      ),
    );
  }
}
