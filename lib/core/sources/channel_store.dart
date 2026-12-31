import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Persistent store of the user's saved channels.
///
/// Each entry holds the normalized username and the last-seen latest
/// message id, so "check for new messages" can probe upward from there.
/// Stored as a flat JSON file in the app's document directory.
class ChannelStore {
  final String _path;
  List<_Entry> _entries = [];

  ChannelStore(String documentsDir) : _path = p.join(documentsDir, 'channels.json') {
    _load();
  }

  void _load() {
    try {
      final file = File(_path);
      if (file.existsSync()) {
        final decoded = jsonDecode(file.readAsStringSync()) as List;
        _entries = decoded
            .map((e) => _Entry.fromJson(e as Map<String, dynamic>))
            .toList();
      }
    } catch (_) {
      _entries = [];
    }
  }

  void _save() {
    try {
      final file = File(_path);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
          jsonEncode(_entries.map((e) => e.toJson()).toList()));
    } catch (_) {
      // non-fatal
    }
  }

  /// All saved channels, newest-added last.
  List<String> get usernames => _entries.map((e) => e.username).toList();

  /// Whether a channel is already saved.
  bool contains(String username) =>
      _entries.any((e) => e.username == username);

  /// Save a new channel. Returns false if it's already saved.
  bool add(String username) {
    if (contains(username)) return false;
    _entries.add(_Entry(username: username));
    _save();
    return true;
  }

  /// Remove a channel.
  void remove(String username) {
    _entries.removeWhere((e) => e.username == username);
    _save();
  }

  /// The latest message id recorded for a channel (null if never fetched).
  int? getLatestId(String username) {
    for (final e in _entries) {
      if (e.username == username) return e.latestId;
    }
    return null;
  }

  /// Update the recorded latest message id after a successful fetch.
  void setLatestId(String username, int latestId) {
    final entry = _entries.firstWhere(
      (e) => e.username == username,
      orElse: () => _Entry(username: username),
    );
    entry.latestId = latestId;
    if (!_entries.contains(entry)) _entries.add(entry);
    _save();
  }
}

class _Entry {
  final String username;
  int? latestId;

  _Entry({required this.username, this.latestId});

  _Entry.fromJson(Map<String, dynamic> j)
      : username = j['username'] as String,
        latestId = (j['latestId'] as num?)?.toInt();

  Map<String, dynamic> toJson() =>
      <String, dynamic>{'username': username, 'latestId': latestId};
}
