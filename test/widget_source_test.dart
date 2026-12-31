import 'package:tg_viewer/core/http/fetch_client.dart';
import 'package:tg_viewer/core/models/message.dart';
import 'package:tg_viewer/core/sources/widget_cache.dart';
import 'package:tg_viewer/core/sources/widget_source.dart';
import 'package:test/test.dart';

/// Fake HTTP client that simulates Telegram's widget surface over a set of
/// existing message ids — no network. Mirrors tools/validate_widget_search.py.
class FakeHttpClient implements PreviewHttpClient {
  final Set<int> existing;
  final String chat;
  FakeHttpClient({required this.existing, this.chat = 'mockchat'});

  @override
  Future<void> pace() async {}

  @override
  Future<PreviewHttpResponse> get(String url) async {
    // embed URL: https://t.me/<chat>/<mid>?embed=1
    final embed = RegExp(r't\.me/[^/]+/(\d+)\?embed=1').firstMatch(url);
    if (embed != null) {
      final mid = int.parse(embed.group(1)!);
      if (existing.contains(mid)) {
        return PreviewHttpResponse(
            statusCode: 200,
            finalUrl: url,
            body: '<html><div class="tgme_widget_message" '
                'data-post="$chat/$mid"><div class="tgme_widget_message_text">'
                'post $mid</div><span class="tgme_widget_message_date">'
                '<time datetime="2026-01-01T00:00:00+00:00">now</time>'
                '</span></div></html>');
      }
      return PreviewHttpResponse(
          statusCode: 200, finalUrl: url,
          body: '<html><title>Telegram Widget</title>Post not found</html>');
    }
    // info card: https://t.me/<chat>
    if (url.endsWith(chat)) {
      return PreviewHttpResponse(
          statusCode: 200,
          finalUrl: url,
          body: '<html><meta property="og:title" content="Mock Chat">'
              '</html>');
    }
    return PreviewHttpResponse(statusCode: 404, finalUrl: url, body: '');
  }
}

void main() {
  const latest = 1500000;

  group('probe', () {
    test('existing id -> true, missing id -> false', () async {
      final src = WidgetSource(
          http: FakeHttpClient(existing: {42}), cache: MemoryWidgetCache());
      expect(await src.probe('mockchat', 42), isTrue);
      expect(await src.probe('mockchat', 999), isFalse);
    });
  });

  group('fetchPost', () {
    test('returns the parsed message for an existing id', () async {
      final src = WidgetSource(
          http: FakeHttpClient(existing: {42}), cache: MemoryWidgetCache());
      final m = await src.fetchPost('mockchat', 42);
      expect(m, isNotNull);
      expect(m!.id, 42);
      expect(m.textHtml.contains('post 42'), isTrue);
    });

    test('returns null for a missing id', () async {
      final src = WidgetSource(
          http: FakeHttpClient(existing: {42}), cache: MemoryWidgetCache());
      expect(await src.fetchPost('mockchat', 999), isNull);
    });
  });

  group('findLatestId (gap-tolerant search)', () {
    test('finds the latest id for a contiguous chat', () async {
      final ids = Set<int>.of(List.generate(21, (i) => latest - 20 + i));
      final src = WidgetSource(
          http: FakeHttpClient(existing: ids), cache: MemoryWidgetCache());
      expect(await src.findLatestId('mockchat'), latest);
    });

    test('jumps a deletion gap below the latest', () async {
      final ids = Set<int>.of([
        ...List.generate(50, (i) => latest - 100 + i), // block below gap
        ...List.generate(21, (i) => latest - 20 + i), // recent block
      ]);
      final src = WidgetSource(
          http: FakeHttpClient(existing: ids), cache: MemoryWidgetCache());
      expect(await src.findLatestId('mockchat'), latest);
    });

    test('finds an isolated latest across a large gap', () async {
      final ids = Set<int>.of([
        ...List.generate(10, (i) => latest - 1000 + i),
        latest,
      ]);
      final src = WidgetSource(
          http: FakeHttpClient(existing: ids), cache: MemoryWidgetCache());
      expect(await src.findLatestId('mockchat'), latest);
    });

    test('final scan finds a latest slightly above the anchor', () async {
      final ids = Set<int>.of([
        ...List.generate(21, (i) => latest - 20 + i),
        latest + 5,
      ]);
      final src = WidgetSource(
          http: FakeHttpClient(existing: ids), cache: MemoryWidgetCache());
      expect(await src.findLatestId('mockchat'), latest + 5);
    });

    test('returns null for an empty chat', () async {
      final src = WidgetSource(
          http: FakeHttpClient(existing: {}), cache: MemoryWidgetCache());
      expect(await src.findLatestId('mockchat'), isNull);
    });
  });

  group('getMessages (feed)', () {
    test('collects a feed newest-first from the cached latest', () async {
      final ids = Set<int>.of(List.generate(15, (i) => latest - 14 + i));
      final cache = MemoryWidgetCache();
      await cache.setLatestId('mockchat', latest);
      final src = WidgetSource(http: FakeHttpClient(existing: ids), cache: cache);
      final page = await src.getMessages('mockchat', limit: 10);
      expect(page.messages.length, 10);
      expect(page.messages.first.id, latest);
      // ids descending (newest first)
      for (var i = 1; i < page.messages.length; i++) {
        expect(page.messages[i].id,
            lessThan(page.messages[i - 1].id));
      }
    });

    test('pagination with before returns older posts', () async {
      final ids = Set<int>.of(List.generate(20, (i) => latest - 19 + i));
      final src = WidgetSource(
          http: FakeHttpClient(existing: ids), cache: MemoryWidgetCache());
      final page = await src.getMessages('mockchat', before: latest, limit: 5);
      expect(page.messages.length, 5);
      expect(page.messages.every((m) => m.id < latest), isTrue);
    });
  });

  group('getNewMessages', () {
    test('finds posts newer than the cached latest', () async {
      final ids = Set<int>.of([
        ...List.generate(10, (i) => latest - 9 + i),
        latest + 1,
        latest + 2,
      ]);
      final cache = MemoryWidgetCache();
      await cache.setLatestId('mockchat', latest);
      final src = WidgetSource(http: FakeHttpClient(existing: ids), cache: cache);
      final fresh = await src.getNewMessages('mockchat', latest, limit: 5);
      expect(fresh.length, 2);
      expect(fresh.map((m) => m.id).toSet(), containsAll([latest + 1, latest + 2]));
    });
  });

  group('getChannel', () {
    test('reads the title from the info card', () async {
      final src = WidgetSource(
          http: FakeHttpClient(existing: {1}), cache: MemoryWidgetCache());
      final ch = await src.getChannel('mockchat');
      expect(ch.username, 'mockchat');
      expect(ch.title, 'Mock Chat');
    });
  });
}
