import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Saves media (photos, videos) from a CDN URL to the device.
///
/// Telegram CDN URLs carry expiring tokens, so downloads must happen
/// at view time — never persist the URL for later. Files are saved
/// into the app's downloads directory with a safe filename derived
/// from the URL and a timestamp.
class DownloadManager {
  final http.Client _client;

  DownloadManager({http.Client? client})
      : _client = client ?? http.Client();

  /// Download [url] and save it. Returns the absolute file path.
  /// Throws on network or write failure.
  Future<String> download(String url) async {
    final dir = await getTemporaryDirectory();
    // Use a timestamped, extension-aware filename.
    final ext = _extensionFor(url);
    final name =
        'teleview_${DateTime.now().millisecondsSinceEpoch}$ext';
    final dest = File(p.join(dir.path, name));

    final resp = await _client.get(Uri.parse(url), headers: const {
      'User-Agent':
          'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/124.0 Safari/537.36',
    });
    if (resp.statusCode != 200) {
      throw Exception('Download failed: HTTP ${resp.statusCode}');
    }

    final sink = dest.openWrite();
    try {
      await resp.stream.pipe(sink);
    } finally {
      await sink.close();
    }
    return dest.path;
  }

  /// Save to the persistent downloads directory (Android: Downloads/TeleView).
  Future<String> saveToDownloads(String url, String baseName) async {
    final dir = await _downloadsDir();
    dir.createSync(recursive: true);
    final ext = _extensionFor(url);
    final safeName = _sanitize(baseName) + ext;
    final dest = File(p.join(dir.path, safeName));

    final resp = await _client.get(Uri.parse(url), headers: const {
      'User-Agent':
          'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/124.0 Safari/537.36',
    });
    if (resp.statusCode != 200) {
      throw Exception('Download failed: HTTP ${resp.statusCode}');
    }

    final sink = dest.openWrite();
    try {
      await resp.stream.pipe(sink);
    } finally {
      await sink.close();
    }
    return dest.path;
  }

  Future<Directory> _downloadsDir() async {
    if (Platform.isAndroid) {
      // Use app-specific external files dir (no storage permission needed).
      final ext =
          await getExternalAppDocumentsDirectory();
      return Directory(p.join(ext.path, 'TeleView'));
    }
    final doc = await getApplicationDocumentsDirectory();
    return Directory(p.join(doc.path, 'TeleView'));
  }

  String _extensionFor(String url) {
    final path = Uri.parse(url).path;
    final dot = path.lastIndexOf('.');
    if (dot > 0 && dot > path.lastIndexOf('/')) {
      final ext = path.substring(dot);
      // Whitelist known media extensions; default to .bin.
      const allowed = <String>{
        '.jpg', '.jpeg', '.png', '.webp', '.gif',
        '.mp4', '.webm', '.mp3', '.ogg',
      };
      if (allowed.contains(ext.toLowerCase())) return ext;
    }
    return '.bin';
  }

  String _sanitize(String name) {
    return name
        .replaceAll(RegExp(r'[^\w.\- ]'), '')
        .replaceAll(RegExp(r'\s+'), '_')
        .trim();
  }

  void dispose() => _client.close();
}
