import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// 轻量级更新日志 Markdown 渲染器（替代体积较大的 `flutter_markdown` + `markdown`）。
///
/// 支持 GitHub Release 常用语法：一至三级标题、无序/有序列表、引用块、分割线，
/// 以及行内粗体、斜体、删除线、行内代码、Markdown 链接与裸 URL 点击打开。
class ReleaseNotesView extends StatefulWidget {
  final String markdown;
  final double maxHeight;

  const ReleaseNotesView({
    super.key,
    required this.markdown,
    this.maxHeight = 180,
  });

  @override
  State<ReleaseNotesView> createState() => _ReleaseNotesViewState();
}

class _ReleaseNotesViewState extends State<ReleaseNotesView> {
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  Future<void> _openHref(String href) async {
    final uri = Uri.tryParse(href.trim());
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static final RegExp _headingRe = RegExp(r'^(#{1,3})\s+(.*)$');
  static final RegExp _unorderedRe = RegExp(r'^\s*[-*+]\s+(.*)$');
  static final RegExp _orderedRe = RegExp(r'^\s*(\d+)\.\s+(.*)$');
  static final RegExp _hrRe = RegExp(r'^\s*([-*_])\1{2,}\s*$');
  static final RegExp _inlineRe = RegExp(
    r'\[([^\]]+)\]\(([^)\s]+)\)' // [label](url)
    r'|`([^`]+)`' // `code`
    r'|\*\*([^*]+)\*\*' // **bold**
    r'|__([^_]+)__' // __bold__
    r'|~~([^~]+)~~' // ~~strike~~
    r'|\*([^*]+)\*' // *italic*
    r'|(https?://[^\s<>()]+)', // bare url
  );

  List<InlineSpan> _parseInline(
    String text, {
    required TextStyle baseStyle,
    required Color linkColor,
    required Color codeBg,
  }) {
    final spans = <InlineSpan>[];
    var cursor = 0;

    for (final match in _inlineRe.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(TextSpan(
          text: text.substring(cursor, match.start),
          style: baseStyle,
        ));
      }

      if (match.group(1) != null && match.group(2) != null) {
        final label = match.group(1)!;
        final href = match.group(2)!;
        final recognizer = TapGestureRecognizer()..onTap = () => _openHref(href);
        _recognizers.add(recognizer);
        spans.add(TextSpan(
          text: label,
          style: baseStyle.copyWith(
            color: linkColor,
            decoration: TextDecoration.underline,
          ),
          recognizer: recognizer,
        ));
      } else if (match.group(3) != null) {
        spans.add(TextSpan(
          text: match.group(3)!,
          style: baseStyle.copyWith(
            fontFamily: 'monospace',
            backgroundColor: codeBg,
          ),
        ));
      } else if (match.group(4) != null || match.group(5) != null) {
        spans.add(TextSpan(
          text: match.group(4) ?? match.group(5)!,
          style: baseStyle.copyWith(fontWeight: FontWeight.bold),
        ));
      } else if (match.group(6) != null) {
        spans.add(TextSpan(
          text: match.group(6)!,
          style: baseStyle.copyWith(decoration: TextDecoration.lineThrough),
        ));
      } else if (match.group(7) != null) {
        spans.add(TextSpan(
          text: match.group(7)!,
          style: baseStyle.copyWith(fontStyle: FontStyle.italic),
        ));
      } else if (match.group(8) != null) {
        final url = match.group(8)!;
        final recognizer = TapGestureRecognizer()..onTap = () => _openHref(url);
        _recognizers.add(recognizer);
        spans.add(TextSpan(
          text: url,
          style: baseStyle.copyWith(
            color: linkColor,
            decoration: TextDecoration.underline,
          ),
          recognizer: recognizer,
        ));
      }

      cursor = match.end;
    }

    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor), style: baseStyle));
    }
    return spans;
  }

  Widget _buildRichLine(
    String text, {
    required TextStyle style,
    required Color linkColor,
    required Color codeBg,
  }) {
    final spans = _parseInline(
      text,
      baseStyle: style,
      linkColor: linkColor,
      codeBg: codeBg,
    );
    if (spans.length == 1 && spans.first is TextSpan) {
      final only = spans.first as TextSpan;
      if (only.recognizer == null) {
        return SelectableText(only.text ?? '', style: only.style ?? style);
      }
    }
    return SelectableText.rich(TextSpan(children: spans));
  }

  @override
  Widget build(BuildContext context) {
    _disposeRecognizers();

    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    final linkColor = theme.colorScheme.primary;
    final codeBg = theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55);

    final bodyStyle = (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
      fontSize: 13,
      height: 1.5,
      color: onSurface,
    );
    final h1Style = (theme.textTheme.titleLarge ?? const TextStyle()).copyWith(
      fontSize: 16,
      fontWeight: FontWeight.bold,
      color: onSurface,
    );
    final h2Style = (theme.textTheme.titleMedium ?? const TextStyle()).copyWith(
      fontSize: 15,
      fontWeight: FontWeight.bold,
      color: onSurface,
    );
    final h3Style = (theme.textTheme.titleSmall ?? const TextStyle()).copyWith(
      fontSize: 14,
      fontWeight: FontWeight.bold,
      color: onSurface,
    );

    final lines = widget.markdown.replaceAll('\r\n', '\n').split('\n');
    final children = <Widget>[];
    final paragraphBuffer = <String>[];

    void flushParagraph() {
      if (paragraphBuffer.isEmpty) return;
      final content = paragraphBuffer.join('\n').trim();
      paragraphBuffer.clear();
      if (content.isEmpty) return;
      children.add(Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: _buildRichLine(
          content,
          style: bodyStyle,
          linkColor: linkColor,
          codeBg: codeBg,
        ),
      ));
    }

    for (final rawLine in lines) {
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty) {
        flushParagraph();
        continue;
      }

      if (_hrRe.hasMatch(trimmed)) {
        flushParagraph();
        children.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Divider(height: 1, color: theme.dividerColor),
        ));
        continue;
      }

      final headingMatch = _headingRe.firstMatch(trimmed);
      if (headingMatch != null) {
        flushParagraph();
        final level = headingMatch.group(1)!.length;
        final text = headingMatch.group(2)!.trim();
        final style = switch (level) {
          1 => h1Style,
          2 => h2Style,
          _ => h3Style,
        };
        children.add(Padding(
          padding: EdgeInsets.only(top: children.isEmpty ? 0 : 8, bottom: 4),
          child: _buildRichLine(
            text,
            style: style,
            linkColor: linkColor,
            codeBg: codeBg,
          ),
        ));
        continue;
      }

      if (trimmed.startsWith('> ')) {
        flushParagraph();
        children.add(Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.only(left: 10, top: 2, bottom: 2),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: linkColor.withValues(alpha: 0.5),
                width: 3,
              ),
            ),
          ),
          child: _buildRichLine(
            trimmed.substring(2).trim(),
            style: bodyStyle.copyWith(color: onSurface.withValues(alpha: 0.78)),
            linkColor: linkColor,
            codeBg: codeBg,
          ),
        ));
        continue;
      }

      final unorderedMatch = _unorderedRe.firstMatch(rawLine);
      if (unorderedMatch != null) {
        flushParagraph();
        children.add(Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Text('•', style: bodyStyle),
              ),
              Expanded(
                child: _buildRichLine(
                  unorderedMatch.group(1)!.trim(),
                  style: bodyStyle,
                  linkColor: linkColor,
                  codeBg: codeBg,
                ),
              ),
            ],
          ),
        ));
        continue;
      }

      final orderedMatch = _orderedRe.firstMatch(rawLine);
      if (orderedMatch != null) {
        flushParagraph();
        children.add(Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Text('${orderedMatch.group(1)}.', style: bodyStyle),
              ),
              Expanded(
                child: _buildRichLine(
                  orderedMatch.group(2)!.trim(),
                  style: bodyStyle,
                  linkColor: linkColor,
                  codeBg: codeBg,
                ),
              ),
            ],
          ),
        ));
        continue;
      }

      paragraphBuffer.add(trimmed);
    }

    flushParagraph();

    return Container(
      constraints: BoxConstraints(maxHeight: widget.maxHeight),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(10),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: children,
        ),
      ),
    );
  }
}
