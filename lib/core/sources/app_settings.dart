import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Persistent app settings: theme mode, per-channel dynamic color, and
/// per-channel unread (new message) counts.
class AppSettings {
  final String _path;
  Map<String, dynamic> _data = {};

  AppSettings(String documentsDir)
      : _path = p.join(documentsDir, 'settings.json') {
    _load();
  }

  void _load() {
    try {
      final file = File(_path);
      if (file.existsSync()) {
        _data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      }
    } catch (_) {
      _data = {};
    }
  }

  void _save() {
    try {
      final file = File(_path);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(jsonEncode(_data));
    } catch (_) {
      // non-fatal
    }
  }

  // ---- theme ----

  /// 'system' | 'light' | 'dark'
  String get themeMode => _data['themeMode'] as String? ?? 'system';

  set themeMode(String mode) {
    _data['themeMode'] = mode;
    _save();
  }

  // ---- dynamic color (per channel) ----

  /// The hex seed color for a channel (e.g. '#0B57D0'), or null if
  /// not yet extracted.
  String? getChannelColor(String username) =>
      _data['colors']?[username] as String?;

  void setChannelColor(String username, String hexColor) {
    final colors = (_data['colors'] as Map?)?.cast<String, String>()
        ?? <String, String>{};
    colors[username] = hexColor;
    _data['colors'] = colors;
    _save();
  }

  // ---- channel type ----

  bool? getChannelIsGroup(String username) =>
      (_data['isGroup']?[username] as bool?);

  void setChannelIsGroup(String username, bool isGroup) {
    final groups = (_data['isGroup'] as Map?)?.cast<String, bool>()
        ?? <String, bool>{};
    groups[username] = isGroup;
    _data['isGroup'] = groups;
    _save();
  }

  // ---- unread / new message counts ----

  int getUnreadCount(String username) =>
      (_data['unread']?[username] as num?)?.toInt() ?? 0;

  void setUnreadCount(String username, int count) {
    final unread = (_data['unread'] as Map?)?.cast<String, int>()
        ?? <String, int>{};
    unread[username] = count;
    _data['unread'] = unread;
    _save();
  }

  void clearUnread(String username) => setUnreadCount(username, 0);

  /// Total unread across all saved channels.
  int get totalUnread {
    final unread = _data['unread'] as Map?;
    if (unread == null) return 0;
    return unread.values.fold<int>(0, (sum, v) => sum + (v as int));
  }
}
