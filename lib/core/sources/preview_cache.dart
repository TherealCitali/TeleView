import '../models/fetch_page.dart';

/// Optional page cache for the preview source (Room on Android, IndexedDB
/// on web). The account-free source works without one; the cache keeps
/// repeated views off Telegram and preserves edit/deletion markers.
abstract class ChannelPageCache {
  Future<FetchPage?> getPage(String username, int? before, String? query);
  Future<void> putPage(FetchPage page, String username, int? before, String? query);
  Future<void> putChannel(String username, Object channel);
  Future<Object?> getChannel(String username);
}
