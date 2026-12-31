import 'dart:convert';

/// Best-effort HTML -> plain text. Preserves <br> as newlines.
/// Mirrors tools/tg_preview.py strip_tags.
String stripTags(String html) {
  var s = html.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
  s = s.replaceAll(RegExp(r'</(?:p|div|span|a|i|b|strong|em|u)>', caseSensitive: false), '\n');
  s = s.replaceAll(RegExp(r'<[^>]+>'), '');
  s = s
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&#39;', "'")
      .replaceAll('&quot;', '"')
      .replaceAll('&#x27;', "'");
  s = s.replaceAll(RegExp(r'[ \t]+'), ' ');
  s = s.replaceAll(RegExp(r'\n{3,}'), '\n\n');
  return s.trim();
}

/// Best-effort HTML -> markdown: preserves links, keeps newlines.
/// Mirrors tools/tg_preview.py html_to_markdown.
String htmlToMarkdown(String html) {
  var s = html.replaceAllMapped(
    RegExp(r'<a[^>]*href="([^"]+)"[^>]*>(.*?)</a>', caseSensitive: false, multiLine: true),
    (m) => '[${stripTags(m.group(2)!)}]${m.group(1)!}',
  );
  s = s.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
  s = s.replaceAll(RegExp(r'</?(?:p|div|span|i|b|strong|em|u)[^>]*>', caseSensitive: false), '');
  s = s.replaceAll(RegExp(r'<[^>]+>'), '');
  s = s
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&#39;', "'")
      .replaceAll('&quot;', '"');
  s = s.replaceAll(RegExp(r'[ \t]+'), ' ');
  return s.trim();
}

final _viewRe = RegExp(r'^([\d.,]+)\s*([KM]?)$');

/// Parses Telegram's rounded view/reaction counts.
/// '1.91M' -> 1910000, '39.4K' -> 39400. Always approximate (Telegram rounds).
/// Returns null when unparseable.
int? parseViews(String? text) {
  if (text == null || text.trim().isEmpty) return null;
  final m = _viewRe.firstMatch(text.trim());
  if (m == null) return null;
  final mult = {'': 1, 'K': 1000, 'M': 1000000}[m.group(2)!] ?? 1;
  final n = double.tryParse(m.group(1)!.replaceAll(',', ''));
  if (n == null) return null;
  return (n * mult).toInt();
}

/// Extracts a URL from a CSS `background-image: url('...')` style string.
String? extractBackgroundUrl(String? style) {
  if (style == null) return null;
  final m = RegExp(r"url\('?([^')]+)'?\)").firstMatch(style);
  return m?.group(1);
}

/// Unescapes HTML entities already handled by stripTags; kept for symmetry
/// with entity handling in the reference implementation.
String decodeEntities(String s) {
  final es = HtmlEscape();
  return es.convert(s);
}
