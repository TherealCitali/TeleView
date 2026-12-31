import 'package:flutter/material.dart';

import '../core/http/http_preview_client.dart';
import '../core/sources/app_settings.dart';
import '../core/sources/channel_store.dart';
import '../core/sources/web_preview_source.dart';
import '../core/urls/url_normalizer.dart';
import '../core/utils/dynamic_color.dart';
import 'feed_page.dart';

/// Home screen: list of saved channels + add a new one by username or link.
/// Tapping a channel opens its [FeedPage].
///
/// Supports dark mode (system / light / dark toggle), per-channel dynamic
/// Material 3 color seeds, group-vs-channel icons, and a notification badge
/// showing the count of new (unread) messages per channel.
class HomePage extends StatefulWidget {
  final ChannelStore store;
  final AppSettings settings;
  final ValueChanged<String> onThemeModeChanged;
  const HomePage({
    super.key,
    required this.store,
    required this.settings,
    required this.onThemeModeChanged,
  });

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _controller = TextEditingController();
  late final HttpPreviewClient _http;
  late final WebPreviewSource _source;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _http = HttpPreviewClient();
    _source = WebPreviewSource(http: _http);
  }

  @override
  void dispose() {
    _http.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// Check all saved channels for new messages since the last-seen ID and
  /// update their unread badges. Returns the total new-message count.
  Future<int> _checkForNewMessages() async {
    if (_checking) return 0;
    setState(() => _checking = true);
    int total = 0;
    try {
      for (final username in widget.store.usernames) {
        final lastSeen = widget.store.getLatestId(username);
        // Skip channels never opened (no baseline to compare against).
        if (lastSeen == null) continue;
        try {
          final page = await _source.getMessages(username);
          if (!mounted) break;
          final newer =
              page.messages.where((m) => m.id > lastSeen).toList();
          if (newer.isNotEmpty) {
            final count = newer.length;
            widget.settings.setUnreadCount(username, count);
            total += count;
          }
          // Update the baseline so the next check starts fresh.
          widget.store.setLatestId(username, page.messages.first.id);
        } catch (_) {
          // non-fatal: skip this channel, keep others
        }
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
    return total;
  }

  void _addChannel() {
    final raw = _controller.text.trim();
    if (raw.isEmpty) return;

    String username;
    try {
      username = parseChannelInput(raw).username;
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e is InvalidChannelInput ? e.message : 'Invalid input'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (widget.store.add(username)) {
      // Pre-seed a dynamic color so the channel has a distinct palette
      // from the moment it's added.
      final existing = widget.settings.getChannelColor(username);
      if (existing == null) {
        widget.settings.setChannelColor(username, DynamicColor.fromSeed(username));
      }
      _controller.clear();
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Added $username'), backgroundColor: Colors.green),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$username is already saved'), backgroundColor: Colors.orange),
      );
    }
  }

  void _removeChannel(String username) {
    widget.store.remove(username);
    setState(() {});
  }

  void _cycleThemeMode() {
    final current = widget.settings.themeMode;
    final next = switch (current) {
      'system' => 'light',
      'light' => 'dark',
      _ => 'system',
    };
    widget.onThemeModeChanged(next);
  }

  IconData _themeIcon(String mode) => switch (mode) {
        'system' => Icons.brightness_auto_outlined,
        'light' => Icons.light_mode_outlined,
        _ => Icons.dark_mode_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final usernames = widget.store.usernames;
    final themeMode = widget.settings.themeMode;
    return Scaffold(
      appBar: AppBar(
        title: const Text('TeleView'),
        actions: [
          IconButton(
            icon: Icon(_themeIcon(themeMode)),
            tooltip: 'Theme: $themeMode (tap to cycle)',
            onPressed: _cycleThemeMode,
          ),
          IconButton(
            icon: _checking
                ? const SizedBox(
                    width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.refresh),
            tooltip: 'Check for new messages',
            onPressed: _checking ? null : _checkForNewMessages,
          ),
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: () => _showAddDialog(),
            tooltip: 'Add channel',
          ),
        ],
      ),
      body: usernames.isEmpty
          ? const _EmptyState()
          : ListView.separated(
              itemCount: usernames.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final name = usernames[i];
                return _ChannelTile(
                  username: name,
                  store: widget.store,
                  settings: widget.settings,
                );
              },
            ),
      floatingActionButton: FloatingActionButton(
        onPressed: _showAddDialog,
        child: const Icon(Icons.add),
        tooltip: 'Add channel',
      ),
    );
  }

  void _showAddDialog() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Add a channel',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _controller,
                  autofocus: true,
                  textCapitalization: TextCapitalization.none,
                  decoration: const InputDecoration(
                    hintText: 'username or https://t.me/<channel>',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _addChannel(),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: _addChannel,
                      child: const Text('Add'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A single channel row in the home list. Shows a group-or-channel icon
/// with a dynamic color, the channel name, and an unread notification badge.
class _ChannelTile extends StatelessWidget {
  final String username;
  final ChannelStore store;
  final AppSettings settings;

  const _ChannelTile({
    required this.username,
    required this.store,
    required this.settings,
  });

  @override
  Widget build(BuildContext context) {
    final colorSeed = settings.getChannelColor(username) ??
        DynamicColor.fromSeed(username);
    final color = DynamicColor.hexToColor(colorSeed);
    final unread = settings.getUnreadCount(username);
    final isGroup = settings.getChannelIsGroup(username);

    return ListTile(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => _FeedPageWrapper(
            username: username,
            store: store,
            settings: settings,
          ),
        ),
      ),
      leading: _ChannelIcon(color: color, isGroup: isGroup),
      title: Text(username),
      subtitle: Text('t.me/s/$username'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (unread > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFFEF4444),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                unread > 99 ? '99+' : '$unread',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          PopupMenuButton<String>(
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'open', child: Text('Open')),
              PopupMenuItem(value: 'remove', child: Text('Remove')),
            ],
            onSelected: (v) {
              if (v == 'open') {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => _FeedPageWrapper(
                      username: username,
                      store: store,
                      settings: settings,
                    ),
                  ),
                );
              } else if (v == 'remove') {
                store.remove(username);
              }
            },
          ),
        ],
      ),
    );
  }
}

/// Renders a deterministic icon for a channel or group. Groups get a
/// `groups` icon, broadcast channels get a `send` icon. The color is the
/// channel's dynamic color seed. Falls back to a generic icon before the
/// channel type has been learned.
class _ChannelIcon extends StatelessWidget {
  final int color;
  final bool? isGroup;

  const _ChannelIcon({required this.color, this.isGroup});

  @override
  Widget build(BuildContext context) {
    final iconData = isGroup == true
        ? Icons.groups_outlined
        : isGroup == false
            ? Icons.send_outlined
            : Icons.forum_outlined;
    return CircleAvatar(
      backgroundColor: Color(color),
      child: Icon(iconData, color: Colors.white, size: 22),
    );
  }
}

/// Wraps FeedPage with a ChannelStoreBridge + AppSettings so the feed can
/// update the latest message id, clear unread counts, and store colors.
class _FeedPageWrapper extends StatelessWidget {
  final String username;
  final ChannelStore store;
  final AppSettings settings;
  const _FeedPageWrapper({
    required this.username,
    required this.store,
    required this.settings,
  });

  @override
  Widget build(BuildContext context) {
    return FeedPage(
      username: username,
      store: _StoreBridge(store: store, settings: settings),
    );
  }
}

class _StoreBridge implements ChannelStoreBridge {
  final ChannelStore store;
  final AppSettings settings;
  const _StoreBridge({required this.store, required this.settings});

  @override
  int? getLatestId(String username) => store.getLatestId(username);

  @override
  void setLatestId(String username, int latestId) =>
      store.setLatestId(username, latestId);

  @override
  int getUnreadCount(String username) => settings.getUnreadCount(username);

  @override
  void setUnreadCount(String username, int count) =>
      settings.setUnreadCount(username, count);

  @override
  void clearUnread(String username) => settings.clearUnread(username);

  @override
  String? getChannelColor(String username) => settings.getChannelColor(username);

  @override
  void setChannelColor(String username, String hex) =>
      settings.setChannelColor(username, hex);

  @override
  bool? getChannelIsGroup(String username) => settings.getChannelIsGroup(username);

  @override
  void setChannelIsGroup(String username, bool isGroup) =>
      settings.setChannelIsGroup(username, isGroup);
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.send_outlined,
                size: 64, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 16),
            const Text(
              'No channels yet',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            const Text(
              'Add a public Telegram channel by username or link.\n'
              'Example: durov  or  https://t.me/durov',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.black54),
            ),
          ],
        ),
      ),
    );
  }
}
