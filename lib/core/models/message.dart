/// Media attached to a post in the public preview (photo / video /
/// link preview). CDN URLs carry expiring tokens — resolve them at view
/// time, do not persist long-term.
class Media {
  final String type; // photo | video | link_preview
  final String? previewUrl;
  final String? url;
  final String? duration;
  final String? note;

  const Media({
    required this.type,
    this.previewUrl,
    this.url,
    this.duration,
    this.note,
  });

  factory Media.fromJson(Map<String, dynamic> j) => Media(
        type: j['type'] as String,
        previewUrl: j['previewUrl'] as String?,
        url: j['url'] as String?,
        duration: j['duration'] as String?,
        note: j['note'] as String?,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'type': type,
        'previewUrl': previewUrl,
        'url': url,
        'duration': duration,
        'note': note,
      };
}

/// A reaction on a post. Telegram renders custom emoji as
/// <tg-emoji emoji-id="..."> plus a rounded count text (e.g. "39.4K").
class Reaction {
  final String? emoji; // unicode emoji, when not a custom one
  final String? emojiId; // custom-emoji id, when applicable
  final int? count; // parsed from the rounded display text
  final bool paid;

  const Reaction({this.emoji, this.emojiId, this.count, this.paid = false});

  factory Reaction.fromJson(Map<String, dynamic> j) => Reaction(
        emoji: j['emoji'] as String?,
        emojiId: j['emojiId'] as String?,
        count: (j['count'] as num?)?.toInt(),
        paid: j['paid'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'emoji': emoji,
        'emojiId': emojiId,
        'count': count,
        'paid': paid,
      };
}

/// A single post in a public channel, in the canonical model shared by
/// all ChatSource implementations.
class Message {
  final String channel;
  final int id;
  final String url; // permalink: https://t.me/<channel>/<id>
  final String dateIso;
  final String dateDisplay;
  final String textHtml; // preserves <br>, inline links
  final String textMd;
  final String? viewsDisplay;
  final int? viewsApprox;
  final bool viewsApproximate; // Telegram rounds: "1.9M"
  final List<Reaction> reactions;
  final List<Media> media;
  final String? forwardFrom;
  final String? postAuthor;

  const Message({
    required this.channel,
    required this.id,
    required this.url,
    required this.dateIso,
    required this.dateDisplay,
    required this.textHtml,
    required this.textMd,
    this.viewsDisplay,
    this.viewsApprox,
    this.viewsApproximate = true,
    this.reactions = const <Reaction>[],
    this.media = const <Media>[],
    this.forwardFrom,
    this.postAuthor,
  });

  factory Message.fromJson(Map<String, dynamic> j) => Message(
        channel: j['channel'] as String,
        id: (j['id'] as num).toInt(),
        url: j['url'] as String,
        dateIso: j['dateIso'] as String,
        dateDisplay: j['dateDisplay'] as String,
        textHtml: j['textHtml'] as String,
        textMd: j['textMd'] as String,
        viewsDisplay: j['viewsDisplay'] as String?,
        viewsApprox: (j['viewsApprox'] as num?)?.toInt(),
        viewsApproximate: j['viewsApproximate'] as bool? ?? true,
        reactions: (j['reactions'] as List?)
                ?.map((e) => Reaction.fromJson(e as Map<String, dynamic>))
                .toList() ??
            const <Reaction>[],
        media: (j['media'] as List?)
                ?.map((e) => Media.fromJson(e as Map<String, dynamic>))
                .toList() ??
            const <Media>[],
        forwardFrom: j['forwardFrom'] as String?,
        postAuthor: j['postAuthor'] as String?,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'channel': channel,
        'id': id,
        'url': url,
        'dateIso': dateIso,
        'dateDisplay': dateDisplay,
        'textHtml': textHtml,
        'textMd': textMd,
        'viewsDisplay': viewsDisplay,
        'viewsApprox': viewsApprox,
        'viewsApproximate': viewsApproximate,
        'reactions': reactions.map((r) => r.toJson()).toList(),
        'media': media.map((m) => m.toJson()).toList(),
        'forwardFrom': forwardFrom,
        'postAuthor': postAuthor,
      };
}
