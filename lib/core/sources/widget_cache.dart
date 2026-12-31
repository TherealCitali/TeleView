import 'dart:convert';
import 'dart:io';

/// Cache for the widget source: remembers the latest discovered message id
/// per chat so revisits are instant and "check for new messages" only probes
/// the few ids above the cached value.
///
/// The interface is deliberately tiny. Persistent implementations (Room /
/// SharedPreferences) can replace these in the sync milestone.
abstract class WidgetCache {
  Future<int?> getLatestId(String chat);
  Future<void> setLatestId(String chat, int latestId);
}

/// In-memory cache (default; lost when the app restarts until re-searched).
class MemoryWidgetCache implements WidgetCache {
  final Map<String, int> _latest = {};

  @override
  Future<int?> getLatestId(String chat) async => _latest[chat];

  @override
  Future<void> setLatestId(String chat, int latestId) async {
    _latest[chat] = latestId;
  }
}

/// JSON-file cache — a simple persistent fallback that works on every
/// platform without a database. Each chat's latest id is stored in a flat
/// JSON map. Swap for Room/SharedPreferences in the sync milestone.
class JsonFileWidgetCache implements WidgetCache {
  final String _path;
  Map<String, int> _data = {};

  JsonFileWidgetCache(this._path) {
    _load();
  }

  void _load() {
    try {
      final file = File(_path);
      if (file.existsSync()) {
        final decoded = jsonDecode(file.readAsStringSync()) as Map;
        _data = Map<String, int>.from(decoded);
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
      // non-fatal: the cache is a best-effort optimization
    }
  }

  @override
  Future<int?> getLatestId(String chat) async => _data[chat];

  @override
  Future<void> setLatestId(String chat, int latestId) async {
    _data[chat] = latestId;
    _save();
  }
}
