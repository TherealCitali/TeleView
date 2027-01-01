import 'dart:async';

import 'package:http/http.dart' as http;

import 'fetch_client.dart';

/// Real [PreviewHttpClient] backed by `package:http`.
///
/// Enforces the safety rules of the reference implementation:
/// - pacing between requests (one at a time per channel, ~1 req/s)
/// - short timeout with a descriptive User-Agent
/// - retry with backoff on 429/5xx
/// - captures the final URL (redirect target) so private/nonexistent
///   previews (redirect to telegram.org) can be classified as typed errors
class HttpPreviewClient implements PreviewHttpClient {
  final http.Client _client;
  final PreviewHttpClientConfig config;
  DateTime _lastRequestAt = DateTime.fromMillisecondsSinceEpoch(0);

  HttpPreviewClient({
    http.Client? client,
    this.config = const PreviewHttpClientConfig(),
  }) : _client = client ?? http.Client();

  @override
  Future<void> pace() async {
    final now = DateTime.now();
    final elapsedMs = now.difference(_lastRequestAt).inMilliseconds;
    final delayMs = (config.requestDelaySeconds * 1000).toInt() - elapsedMs;
    if (delayMs > 0) {
      await Future<void>.delayed(Duration(milliseconds: delayMs));
    }
    _lastRequestAt = DateTime.now();
  }

  @override
  Future<PreviewHttpResponse> get(String url) async {
    final uri = Uri.parse(url);
    var attempt = 0;
    while (true) {
      final resp = await _client.get(uri, headers: {
        'User-Agent': config.userAgent,
        // Force uncompressed responses. On Android, HttpURLConnection
        // auto-decompresses gzip when Accept-Encoding: gzip is sent;
        // the http package then tries to decompress again, corrupting
        // the body. 'identity' avoids this double-decompression bug.
        'Accept-Encoding': 'identity',
      }).timeout(config.timeout);

      // Retry on 429/5xx with backoff.
      if ((resp.statusCode == 429 || resp.statusCode >= 500) &&
          attempt < config.maxRetries) {
        attempt++;
        await Future<void>.delayed(Duration(seconds: attempt * 2));
        await pace();
        continue;
      }

      final body = resp.body;
      return PreviewHttpResponse(
        statusCode: resp.statusCode,
        finalUrl: resp.request?.url.toString() ?? url,
        body: body,
      );
    }
  }

  void dispose() => _client.close();
}
