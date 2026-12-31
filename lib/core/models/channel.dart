/// Canonical channel metadata extracted from a public Telegram preview.
/// Mirrors the reference implementation in tools/tg_preview.py (validated
/// against real t.me/s/ markup in tools/validate_fixtures.py).
class Channel {
  final String username;
  final String? title;
  final String? description;
  final String? subscribers; // e.g. "8.87M subscribers" (rounded by Telegram)
  final String? avatarUrl;
  final bool verified;
  final bool previewAvailable;
  final DateTime? lastFetchedAt;

  const Channel({
    required this.username,
    this.title,
    this.description,
    this.subscribers,
    this.avatarUrl,
    this.verified = false,
    this.previewAvailable = false,
    this.lastFetchedAt,
  });

  factory Channel.fromJson(Map<String, dynamic> j) => Channel(
        username: j['username'] as String,
        title: j['title'] as String?,
        description: j['description'] as String?,
        subscribers: j['subscribers'] as String?,
        avatarUrl: j['avatarUrl'] as String?,
        verified: j['verified'] as bool? ?? false,
        previewAvailable: j['previewAvailable'] as bool? ?? false,
        lastFetchedAt: j['lastFetchedAt'] != null
            ? DateTime.tryParse(j['lastFetchedAt'] as String)
            : null,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'username': username,
        'title': title,
        'description': description,
        'subscribers': subscribers,
        'avatarUrl': avatarUrl,
        'verified': verified,
        'previewAvailable': previewAvailable,
        'lastFetchedAt': lastFetchedAt?.toIso8601String(),
      };
}
