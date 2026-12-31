import 'package:flutter/material.dart';

import '../core/sources/channel_store.dart';
import '../core/urls/url_normalizer.dart';
import 'feed_page.dart';

/// Home screen: list of saved channels + add a new one by username or link.
/// Tapping a channel opens its [FeedPage].
class HomePage extends StatefulWidget {
  final ChannelStore store;
  const HomePage({super.key, required this.store});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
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

  @override
  Widget build(BuildContext context) {
    final usernames = widget.store.usernames;
    return Scaffold(
      appBar: AppBar(
        title: const Text('TeleView'),
        actions: [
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
                return ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Colors.transparent,
                    child: Icon(Icons.send, color: Colors.grey),
                  ),
                  title: Text(name),
                  subtitle: Text('t.me/s/$name'),
                  trailing: PopupMenuButton<String>(
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'open', child: Text('Open')),
                      PopupMenuItem(value: 'remove', child: Text('Remove')),
                    ],
                    onSelected: (v) {
                      if (v == 'open') {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => _FeedPageWrapper(
                              username: name,
                              store: widget.store,
                            ),
                          ),
                        );
                      } else if (v == 'remove') {
                        _removeChannel(name);
                      }
                    },
                  ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => _FeedPageWrapper(
                        username: name,
                        store: widget.store,
                      ),
                    ),
                  ),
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

/// Wraps FeedPage with a ChannelStoreBridge so the feed can update
/// the latest message id.
class _FeedPageWrapper extends StatelessWidget {
  final String username;
  final ChannelStore store;
  const _FeedPageWrapper({required this.username, required this.store});

  @override
  Widget build(BuildContext context) {
    return FeedPage(
      username: username,
      store: _StoreBridge(store: store),
    );
  }
}

class _StoreBridge implements ChannelStoreBridge {
  final ChannelStore store;
  const _StoreBridge({required this.store});

  @override
  int? getLatestId(String username) => store.getLatestId(username);

  @override
  void setLatestId(String username, int latestId) =>
      store.setLatestId(username, latestId);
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
