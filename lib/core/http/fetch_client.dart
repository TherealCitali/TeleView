/// HTTP layer for fetching Telegram's public preview pages.
///
/// Enforces the safety rules of the reference implementation:
/// - one request at a time per channel, global pacing (~1 req/s)
/// - short timeout, descriptive User-Agent
/// - retry with backoff on 429/5xx
/// - captures the final URL (redirect target) so private/nonexistent
///   previews (redirect to telegram.org) can be classified as typed errors
///
/// The actual `http.Client` is supplied by the app; this wrapper adds
/// pacing and retry behavior on top.
abstract class PreviewHttpClient {
  /// Perform a GET with the given headers and return
  /// (statusCode, finalUrl, body). Throws on network errors.
  Future<PreviewHttpResponse> get(String url);

  /// Wait so consecutive requests stay politely spaced.
  Future<void> pace();
}

class PreviewHttpResponse {
  final int statusCode;
  final String finalUrl;
  final String body;
  const PreviewHttpResponse({
    required this.statusCode,
    required this.finalUrl,
    required this.body,
  });
}

class PreviewHttpClientConfig {
  /// Minimum seconds between requests.
  final double requestDelaySeconds;
  /// Per-request timeout.
  final Duration timeout;
  /// Max automatic retries for 429/5xx.
  final int maxRetries;
  final String userAgent;

  const PreviewHttpClientConfig({
    this.requestDelaySeconds = 1.2,
    this.timeout = const Duration(seconds: 30),
    this.maxRetries = 2,
    this.userAgent =
        'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/124.0 Safari/537.36',
  });
}
