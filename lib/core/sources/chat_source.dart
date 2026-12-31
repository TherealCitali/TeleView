import '../models/channel.dart';
import '../models/fetch_page.dart';
import '../models/message.dart';

/// Pluggable data source for channel content.
///
/// The app ships with [WebPreviewSource] (account-free, zero credentials)
/// and may later gain an opt-in MTProto source (user's own credentials)
/// for public groups and preview-disabled channels. UI code depends only
/// on this interface, so swapping the backend never touches the UI.
abstract class ChatSource {
  /// Channel metadata (title, description, subscriber count, avatar).
  Future<Channel> getChannel(String username);

  /// A page of the feed, newest first. [before] paginates to older posts
  /// (next `?before=` value from a previous page), [query] filters
  /// within the channel (`?q=`).
  Future<FetchPage> getMessages(String username,
      {int? before, String? query, int limit = 20});

  /// A single post by id (from a permalink like t.me/<channel>/<id>).
  Future<Message?> getMessage(String username, int id);
}
