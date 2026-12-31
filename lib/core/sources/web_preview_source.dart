import '../errors/preview_errors.dart';
import '../http/fetch_client.dart';
import '../models/channel.dart';
import '../models/fetch_page.dart';
import '../models/message.dart';
import '../parser/preview_parser.dart';
import 'chat_source.dart';
import 'preview_cache.dart';

/// Default, account-free ChatSource.
///
/// Fetches `https://t.me/s/<username>` — Telegram's logged-out public
/// preview — with polite pacing, classifies the response (typed errors for
/// private/nonexistent, rate limits, login walls) and parses it into the
/// canonical model. No API key, phone number, login, or session of any kind.
class WebPreviewSource implements ChatSource {
  final PreviewHttpClient http;
  final PreviewHttpClientConfig config;
  final ChannelPageCache? cache;

  WebPreviewSource({
    required this.http,
    this.config = const PreviewHttpClientConfig(),
    this.cache,
  });

  static const String baseUrl = 'https://t.me/s/';

  String _url(String username, {int? before, String? query}) {
    var url = '$baseUrl$username';
    final params = <String>[];
    if (before != null) params.add('before=$before');
    if (query != null && query.isNotEmpty) params.add('q=${Uri.encodeQueryComponent(query)}');
    if (params.isNotEmpty) url += '?${params.join('&')}';
    return url;
  }

  @override
  Future<Channel> getChannel(String username) async {
    final page = await getMessages(username);
    return page.channel;
  }

  @override
  Future<FetchPage> getMessages(String username,
      {int? before, String? query, int limit = 20}) async {
    // Try the cache first (page key includes before/query).
    if (cache != null) {
      final cached = await cache!.getPage(username, before, query);
      if (cached != null) return cached;
    }

    await http.pace();
    PreviewHttpResponse resp;
    try {
      resp = await http.get(_url(username, before: before, query: query));
    } catch (e) {
      throw PreviewError(PreviewErrorKinds.network, '$e');
    }

    final err = classifyResponse(resp.statusCode, resp.finalUrl, resp.body);
    if (err != null) throw err;

    final page = PreviewParser.parse(resp.body, username);
    cache?.putPage(page, username, before, query);
    return page;
  }

  @override
  Future<Message?> getMessage(String username, int id) async {
    // The preview pages only expose the newest ~20 posts, so a single
    // post is resolved by fetching the page it lives on (paginating back
    // until found) or, for recent posts, the first page.
    int? before;
    for (var attempt = 0; attempt < 50; attempt++) {
      final page = await getMessages(username, before: before);
      Message? found;
      for (final m in page.messages) {
        if (m.id == id) {
          found = m;
          break;
        }
      }
      if (found != null) return found;
      if (!page.hasMore || page.nextBefore == null) break;
      before = page.nextBefore;
    }
    return null;
  }

  @override
  Future<List<Message>> getNewMessages(String username, int afterId,
      {int limit = 10}) async {
    // The preview's newest page holds the latest posts; filter to those
    // newer than afterId.
    final page = await getMessages(username);
    return page.messages
        .where((m) => m.id > afterId)
        .take(limit)
        .toList();
  }
}
