import 'package:flutter/material.dart';

import '../core/download/download_manager.dart';
import '../core/errors/preview_errors.dart';
import '../core/http/http_preview_client.dart';
import '../core/models/channel.dart';
import '../core/models/fetch_page.dart';
import '../core/models/message.dart';
import '../core/sources/app_settings.dart';
import '../core/sources/chat_source.dart';
import '../core/sources/web_preview_source.dart';
import '../core/utils/dynamic_color.dart';

/// A single channel's feed: newest-first messages with pagination,
/// media preview, and download. Backed by [WebPreviewSource] (account-free).
class FeedPage extends StatefulWidget {
  final String username;
  final ChannelStoreBridge? store;
  const FeedPage({super.key, required this.username, this.store});

  @override
  State<FeedPage> createState() => _FeedPageState();
}

/// Bridge to ChannelStore + AppSettings (imported lazily to avoid a tight
/// coupling in the widget tree). Exposes latest-id, unread counts,
/// per-channel dynamic colors, and the channel type (group vs channel).
abstract class ChannelStoreBridge {
  int? getLatestId(String username);
  void setLatestId(String username, int latestId);
  int getUnreadCount(String username);
  void setUnreadCount(String username, int count);
  void clearUnread(String username);
  String? getChannelColor(String username);
  void setChannelColor(String username, String hex);
  bool? getChannelIsGroup(String username);
  void setChannelIsGroup(String username, bool isGroup);
}

class _FeedPageState extends State<FeedPage> {
  late final ChatSource _source;
  late final DownloadManager _downloads;
  late final HttpPreviewClient _http;

  Channel? _channel;
  List<Message> _messages = [];
  int? _nextBefore;
  bool _hasMore = false;
  bool _loading = false;
  bool _initialLoading = true;
  PreviewError? _error;

  @override
  void initState() {
    super.initState();
    _http = HttpPreviewClient();
    _source = WebPreviewSource(http: _http);
    _downloads = DownloadManager();
    _loadInitial();
  }

  @override
  void dispose() {
    _http.dispose();
    _downloads.dispose();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    setState(() => _initialLoading = true);
    try {
      final page = await _source.getMessages(widget.username);
      _channel = page.channel;
      _messages = page.messages;
      _nextBefore = page.nextBefore;
      _hasMore = page.hasMore;
      _applyChannelState(page.channel);
      if (widget.store != null && page.messages.isNotEmpty) {
        final latest = page.messages.first.id;
        widget.store!.setLatestId(widget.username, latest);
      }
      _error = null;
    } catch (e) {
      _error = e is PreviewError ? e : PreviewError(PreviewErrorKinds.network, '$e');
    } finally {
      setState(() => _initialLoading = false);
    }
  }

  /// Store the channel's dynamic color seed, remember whether it's a
  /// group, and clear its unread badge (the user is now viewing the feed).
  void _applyChannelState(Channel channel) {
    final bridge = widget.store;
    if (bridge == null) return;
    // Dynamic color: prefer a stored color, otherwise derive one
    // deterministically from the channel username.
    final existing = bridge.getChannelColor(widget.username);
    if (existing == null) {
      final hex = DynamicColor.fromSeed(widget.username);
      bridge.setChannelColor(widget.username, hex);
    }
    // Remember the channel type so the home tile can show the right icon.
    bridge.setChannelIsGroup(widget.username, channel.isGroup);
    bridge.clearUnread(widget.username);
  }

  Future<void> _loadMore() async {
    if (_loading || !_hasMore || _nextBefore == null) return;
    setState(() => _loading = true);
    try {
      final page = await _source.getMessages(
        widget.username,
        before: _nextBefore,
      );
      setState(() {
        // Older messages go on top.
        _messages = [...page.messages, ..._messages];
        _nextBefore = page.nextBefore;
        _hasMore = page.hasMore;
      });
    } catch (_) {
      // keep what we have; a pull-to-refresh can retry
    } finally {
      setState(() => _loading = false);
    }
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    try {
      final page = await _source.getMessages(widget.username);
      _channel = page.channel;
      _messages = page.messages;
      _nextBefore = page.nextBefore;
      _hasMore = page.hasMore;
      _applyChannelState(page.channel);
      if (widget.store != null && page.messages.isNotEmpty) {
        widget.store!.setLatestId(widget.username, page.messages.first.id);
      }
      _error = null;
    } catch (e) {
      _error = e is PreviewError ? e : PreviewError(PreviewErrorKinds.network, '$e');
    } finally {
      setState(() => _loading = false);
    }
  }

  Future<void> _downloadMedia(Media media) async {
    final url = media.url ?? media.previewUrl;
    if (url == null || url.isEmpty) return;
    final baseName = '${widget.username}_${media.type}_${DateTime.now().millisecondsSinceEpoch}';
    try {
      final path = await _downloads.saveToDownloads(url, baseName);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Saved to: $path'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Download failed: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Apply the channel's dynamic color seed to the feed's theme so the
    // Material 3 palette is derived from the channel's identity color.
    final colorHex = widget.store?.getChannelColor(widget.username);
    final seedColor = colorHex != null
        ? Color(DynamicColor.hexToColor(colorHex))
        : const Color(0xFF0B57D0);

    return Theme(
      data: Theme.of(context).copyWith(
        colorScheme: ColorScheme.fromSeed(
          seedColor: seedColor,
          brightness: Theme.of(context).brightness,
        ),
      ),
      child: Scaffold(
        appBar: AppBar(
          title: Text(_channel?.title ?? widget.username),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: _loading ? null : _refresh,
            ),
          ],
        ),
        body: _buildBody(_loadInitial),
        floatingActionButton: _hasMore
            ? FloatingActionButton(
                onPressed: _loadMore,
                child: const Icon(Icons.download),
              )
            : null,
      ),
    );
  }

  Widget _buildBody(void Function() onRetry) {
    if (_initialLoading && _messages.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _messages.isEmpty) {
      return _ErrorView(error: _error!, onRetry: onRetry);
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: _messages.length + (_hasMore ? 1 : 0),
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (context, i) {
          if (i == _messages.length && _hasMore) {
            return Center(
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: CircularProgressIndicator(),
                    )
                  : Padding(
                      padding: const EdgeInsets.all(16),
                      child: FilledButton.tonalIcon(
                        onPressed: _loadMore,
                        icon: const Icon(Icons.download),
                        label: const Text('Load older'),
                      ),
                    ),
            );
          }
          return _MessageCard(
            message: _messages[i],
            onDownload: (media) => _downloadMedia(media),
          );
        },
      ),
    );
  }
}

class _MessageCard extends StatelessWidget {
  final Message message;
  final void Function(Media) onDownload;

  const _MessageCard({required this.message, required this.onDownload});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Author + date row
          if (message.postAuthor != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                message.postAuthor!,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          Row(
            children: [
              if (message.forwardFrom != null)
                Text(
                  '⤴ ${message.forwardFrom}',
                  style: theme.textTheme.labelSmall,
                ),
              const Spacer(),
              Text(
                message.dateDisplay,
                style: theme.textTheme.labelSmall,
              ),
            ],
          ),
          const SizedBox(height: 4),
          // Text
          if (message.textHtml.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: _MessageText(html: message.textHtml),
            ),
          // Media
          if (message.media.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final media in message.media)
                  _MediaView(media: media, onDownload: onDownload),
              ],
            ),
          // Views + reactions
          if (message.viewsDisplay != null || message.reactions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  if (message.viewsDisplay != null)
                    Text(
                      '👁 ${message.viewsDisplay}',
                      style: theme.textTheme.labelSmall,
                    ),
                  if (message.reactions.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    ...message.reactions.map((r) {
                      final label = r.emoji ?? r.emojiId ?? '?';
                      return Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: FilterChip(
                          label: Text('$label ${r.count ?? ""}'.trim()),
                          onSelected: (_) {},
                          visualDensity: VisualDensity.compact,
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 4),
          // Permalink
          GestureDetector(
            onTap: () => _openPermalink(context, message.url),
            child: Text(
              message.url,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.primary,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openPermalink(BuildContext context, String url) {
    // Link previews / permalinks open externally.
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Open: $url'),
        action: SnackBarAction(
          label: 'OPEN',
          textColor: Theme.of(context).colorScheme.primary,
          onPressed: () =>
              _launchUrl(context, url),
        ),
      ),
    );
  }

  void _launchUrl(BuildContext context, String url) {
    // Use url_launcher-style external open via the platform.
    // For now, show the URL; a real launcher can be wired in M2.5.
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('External open pending: see browser')),
    );
  }
}

/// Renders message text with basic HTML-to-rich-text conversion.
/// Uses the html package's DOM to extract inline structure.
class _MessageText extends StatelessWidget {
  final String html;
  const _MessageText({required this.html});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Simple approach: strip tags and render as styled text,
    // preserving newlines. Full inline formatting is a polish item.
    final text = _stripToText(html);
    return Text(
      text,
      style: theme.textTheme.bodyMedium?.copyWith(
        height: 1.4,
        color: theme.colorScheme.onBackground,
      ),
    );
  }

  String _stripToText(String html) {
    var s = html.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
    s = s.replaceAll(RegExp(r'</?(?:p|div|span|a|i|b|strong|em|u)[^>]*>', caseSensitive: false), '');
    s = s.replaceAll(RegExp(r'<[^>]+>'), '');
    s = s
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&#39;', "'")
        .replaceAll('&quot;', '"');
    return s.trim();
  }
}

class _MediaView extends StatelessWidget {
  final Media media;
  final void Function(Media) onDownload;

  const _MediaView({required this.media, required this.onDownload});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    switch (media.type) {
      case 'photo':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (media.previewUrl != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(
                  media.previewUrl!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => _MediaPlaceholder(
                    icon: Icons.broken_image_outlined,
                    label: 'image unavailable',
                  ),
                ),
              ),
            _DownloadButton(media: media, onDownload: onDownload),
          ],
        );

      case 'video':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: 200,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0x33000000), Color(0x66000000)],
                ),
              ),
              child: Stack(
                children: [
                  if (media.previewUrl != null)
                    Positioned.fill(
                      child: Image.network(
                        media.previewUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const _MediaPlaceholder(
                          icon: Icons.play_circle_outline,
                          label: 'video',
                        ),
                      ),
                    ),
                  const Center(
                    child: Icon(Icons.play_circle_fill,
                        size: 48, color: Colors.white70),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            _DownloadButton(media: media, onDownload: onDownload),
          ],
        );

      case 'link_preview':
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withOpacity(0.5),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: theme.dividerColor),
          ),
          child: Row(
            children: [
              const Icon(Icons.link, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (media.note != null)
                      Text(
                        media.note!,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    Text(
                      media.url ?? '',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );

      default:
        return const SizedBox.shrink();
    }
  }
}

class _DownloadButton extends StatelessWidget {
  final Media media;
  final void Function(Media) onDownload;
  const _DownloadButton({required this.media, required this.onDownload});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topRight,
      child: IconButton.filledTonal(
        icon: const Icon(Icons.download, size: 18),
        tooltip: 'Download',
        onPressed: () => onDownload(media),
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}

class _MediaPlaceholder extends StatelessWidget {
  final IconData icon;
  final String label;
  const _MediaPlaceholder({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 32, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 4),
          Text(label, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.outline)),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  final PreviewError error;
  final VoidCallback onRetry;
  const _ErrorView({required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final message = switch (error.kind) {
      PreviewErrorKinds.privateOrNotFound =>
          'This channel has no public preview. It may be private or deleted.',
      PreviewErrorKinds.rateLimited =>
          'Telegram is rate-limiting requests. Wait a moment and try again.',
      PreviewErrorKinds.noPreview =>
          'No preview available for this channel.',
      PreviewErrorKinds.network =>
          'Network error. Check your connection and try again.',
      _ => error.detail,
    };
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off,
                size: 48, color: Theme.of(context).colorScheme.error),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            FilledButton.tonalIcon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}
