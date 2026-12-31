import 'dart:math' as math;

import '../errors/preview_errors.dart';
import '../http/fetch_client.dart';
import '../models/channel.dart';
import '../models/fetch_page.dart';
import '../models/message.dart';
import '../parser/preview_parser.dart';
import 'chat_source.dart';
import 'widget_cache.dart';

/// Primary account-free ChatSource for **channels and groups**.
///
/// Reads posts via Telegram's post widget surface:
/// `https://t.me/<chat>/<message_id>?embed=1`, which serves server-rendered
/// HTML. Existence detection is a plain HTTP GET + marker check (`data-post`
/// vs "Post not found") — no iframe, no WebView, no CORS.
///
/// Message ids are sequential per chat, so the latest id lets you read any
/// earlier post. The latest id is discovered once per chat with a
/// gap-tolerant search (anchor grid → 100k sweep → refinement → final scan),
/// cached via [WidgetCache], then the feed is collected by probing downward.
///
/// Zero account, zero API key, zero hosting. Validated in Python
/// (tools/widget_probe.py) and offline (tools/validate_widget_search.py).
class WidgetSource implements ChatSource {
  final PreviewHttpClient http;
  final PreviewHttpClientConfig config;
  final WidgetCache cache;

  WidgetSource({
    required this.http,
    required this.cache,
    this.config = const PreviewHttpClientConfig(),
  });

  static const String _embedBase = 'https://t.me/';

  String _embedUrl(String chat, int mid) => '$_embedBase$chat/$mid?embed=1';

  // ---- low-level ----

  /// True if the post at [mid] exists (has data-post, no "Post not found").
  Future<bool> probe(String chat, int mid) async {
    await http.pace();
    final resp = await http.get(_embedUrl(chat, mid));
    return resp.body.contains('data-post="') &&
        !resp.body.contains('Post not found');
  }

  /// Fetch and parse a single post. Returns null if it does not exist.
  Future<Message?> fetchPost(String chat, int mid) async {
    await http.pace();
    final resp = await http.get(_embedUrl(chat, mid));
    if (resp.body.contains('Post not found') &&
        !resp.body.contains('data-post="')) {
      return null;
    }
    final page = PreviewParser.parse(resp.body, chat);
    for (final m in page.messages) {
      if (m.id == mid) return m;
    }
    return page.messages.isEmpty ? null : page.messages.first;
  }

  // ---- latest-id discovery ----

  /// Gap-tolerant search for the latest existing message id.
  /// Mirrors tools/widget_probe.py find_latest (validated offline).
  Future<int?> findLatestId(String chat, {int maxId = 3000000}) async {
    // 1. anchor grid (ascending coarse probes across [1, maxId])
    final step = math.max(1, maxId ~/ 10);
    int? lo;
    for (var v = step; v <= maxId; v += step) {
      if (await probe(chat, v)) {
        if (lo == null || v > lo) lo = v;
      }
    }
    if (lo == null) return null;

    // 2. upward sweep (100k) — climb while probes exist
    var s = 100000;
    while (lo! + s <= maxId) {
      if (await probe(chat, lo + s)) {
        lo += s;
      } else {
        break;
      }
    }

    // 3. refinement (10k, 1k, 100, 10) — climb while probes exist
    for (final r in <int>[10000, 1000, 100, 10]) {
      while (lo! + r <= maxId) {
        if (await probe(chat, lo + r)) {
          lo += r;
        } else {
          break;
        }
      }
    }

    // 4. final scan — probe the ~10 ids just above lo
    for (var mid = lo! + 10; mid > lo; mid--) {
      if (await probe(chat, mid)) {
        return mid;
      }
    }
    return lo;
  }

  // ---- feed collection ----

  /// Probe downward from [startId], collecting up to [limit] existing posts
  /// (newest first). Bounded by a streak of misses so deletion gaps don't
  /// cause a runaway scan.
  Future<List<Message>> _collectFeed(String chat, int startId, int limit) async {
    final out = <Message>[];
    var misses = 0;
    var probes = 0;
    final maxProbes = limit * 4 + 40;
    for (var mid = startId; mid > 0 && out.length < limit && probes < maxProbes;
        mid--) {
      probes++;
      final m = await fetchPost(chat, mid);
      if (m != null) {
        out.add(m);
        misses = 0;
      } else {
        misses++;
        if (misses >= 40) break;
      }
    }
    return out;
  }

  // ---- ChatSource ----

  @override
  Future<Channel> getChannel(String chat) async {
    // The widget surface does not expose channel metadata. Best-effort:
    // fetch the t.me info card for the title. Falls back to a minimal
    // channel; full metadata for channels comes from WebPreviewSource.
    String? title;
    try {
      await http.pace();
      final resp = await http.get('$_embedBase$chat');
      final m = RegExp(r'<meta[^>]+property="og:title"[^>]+content="([^"]*)"')
          .firstMatch(resp.body);
      title = m?.group(1);
    } catch (_) {
      title = null;
    }
    return Channel(username: chat, title: title, previewAvailable: true);
  }

  @override
  Future<FetchPage> getMessages(String chat,
      {int? before, String? query, int limit = 20}) async {
    // Pagination: probe downward from (before - 1) or from the cached
    // latest id for the first page.
    int startId;
    if (before != null) {
      startId = before - 1;
    } else {
      final cached = await cache.getLatestId(chat);
      final latest = cached ?? await findLatestId(chat);
      if (latest == null) {
        throw PreviewError(PreviewErrorKinds.noPreview,
            'no messages found — the chat may not have a public preview');
      }
      await cache.setLatestId(chat, latest);
      startId = latest;
    }

    final messages = await _collectFeed(chat, startId, limit);
    final nextBefore = messages.isNotEmpty
        ? messages.map((m) => m.id).reduce((a, b) => a < b ? a : b)
        : null;
    final hasMore = nextBefore != null;

    return FetchPage(
      channel: Channel(username: chat, previewAvailable: true),
      messages: messages,
      nextBefore: nextBefore,
      hasMore: hasMore,
    );
  }

  /// Probe upward from [afterId] to find posts newer than the cached
  /// latest — the "check for new messages" flow. Bounded probe count.
  Future<List<Message>> getNewMessages(String chat, int afterId,
      {int limit = 10}) async {
    final out = <Message>[];
    for (var mid = afterId + 1; mid <= afterId + 200 && out.length < limit;
        mid++) {
      final m = await fetchPost(chat, mid);
      if (m != null) {
        out.add(m);
        if (out.length >= limit) break;
      }
    }
    // refresh the cached latest if we found anything newer
    if (out.isNotEmpty) {
      final newest = out.map((m) => m.id).reduce((a, b) => a > b ? a : b);
      await cache.setLatestId(chat, newest);
    }
    return out;
  }

  @override
  Future<Message?> getMessage(String chat, int id) async {
    return fetchPost(chat, id);
  }
}
