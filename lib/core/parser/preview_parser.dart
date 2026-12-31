import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import '../errors/preview_errors.dart';
import '../models/channel.dart';
import '../models/fetch_page.dart';
import '../models/message.dart';
import 'selectors.dart';
import 'text_utils.dart';

/// Parses Telegram's logged-out channel preview HTML into the canonical
/// model. Mirrors the validated reference implementation in
/// tools/tg_preview.py (33/33 checks against real markup).
class PreviewParser {
  const PreviewParser._();

  /// Parse a full `t.me/s/<username>` page (with optional ?before / ?q).
  static FetchPage parse(String html, String channel) {
    final doc = html_parser.parse(html);
    final root = doc;

    // ---- channel metadata ----
    final info = root.querySelector(PreviewSelectors.channelInfo);
    String? title;
    String? description;
    String? subscribers;
    String? avatarUrl;
    var verified = false;
    var isGroup = false;
    if (info != null) {
      final t = info.querySelector(PreviewSelectors.channelTitle);
      title = t != null ? stripTags(t.text) : null;
      final d = info.querySelector(PreviewSelectors.channelDescription);
      description = d != null ? stripTags(d.text) : null;

      final counters = info.querySelector(PreviewSelectors.channelCounters);
      if (counters != null) {
        for (final c in counters.querySelectorAll(PreviewSelectors.channelCounter)) {
          final value = c.querySelector(PreviewSelectors.channelCounterValue);
          final type = c.querySelector(PreviewSelectors.channelCounterType);
          if (value == null || type == null) continue;
          final typeText = stripTags(type.text).toLowerCase();
          if (typeText.contains('subscriber')) {
            subscribers = '${stripTags(value.text)} ${stripTags(type.text)}';
          } else if (typeText.contains('member')) {
            // Groups report "members" instead of "subscribers"
            subscribers = '${stripTags(value.text)} ${stripTags(type.text)}';
            isGroup = true;
          }
        }
      }
      final img = info.querySelector('img');
      avatarUrl = img?.attributes['src'];
      final lab = info.querySelector(PreviewSelectors.channelLabels);
      if (lab != null &&
          (lab.classes.contains('verified') ||
              lab.querySelector('.verified') != null)) {
        verified = true;
      }
    }

    // ---- messages ----
    final messages = <Message>[];
    for (final w in findMessageWidgets(doc.body)) {
      final post = w.attributes[PreviewSelectors.dataPostAttr] ?? '';
      if (!post.contains('/')) continue;
      final parts = post.split('/');
      final mid = int.tryParse(parts.last);
      if (mid == null) continue;
      final url = 'https://t.me/$channel/$mid';

      String dateIso = '';
      String dateDisplay = '';
      final dnode = w.querySelector(PreviewSelectors.messageDateTime);
      if (dnode != null) {
        dateIso = dnode.attributes['datetime'] ?? '';
        dateDisplay = stripTags(dnode.text);
      }

      String textHtml = '';
      final tnode = w.querySelector(PreviewSelectors.messageText);
      if (tnode != null) textHtml = tnode.innerHtml;

      String? viewsDisplay;
      int? viewsApprox;
      final vnode = w.querySelector(PreviewSelectors.messageViews);
      if (vnode != null) {
        viewsDisplay = stripTags(vnode.text);
        viewsApprox = parseViews(viewsDisplay);
      }

      final media = _extractMedia(w);
      final reactions = _extractReactions(w);
      final fwd = w.querySelector(PreviewSelectors.messageForwardFrom);
      final forwardFrom = fwd != null ? stripTags(fwd.text) : null;
      final author = w.querySelector(PreviewSelectors.messageAuthor);
      final postAuthor = author != null ? stripTags(author.text) : null;

      messages.add(Message(
        channel: channel,
        id: mid,
        url: url,
        dateIso: dateIso,
        dateDisplay: dateDisplay,
        textHtml: textHtml,
        textMd: htmlToMarkdown(textHtml),
        viewsDisplay: viewsDisplay,
        viewsApprox: viewsApprox,
        viewsApproximate: true,
        reactions: reactions,
        media: media,
        forwardFrom: forwardFrom,
        postAuthor: postAuthor,
      ));
    }

    // ---- next page ----
    int? nextBefore;
    final more = root.querySelector(PreviewSelectors.moreLink);
    if (more != null) {
      final before = more.attributes[PreviewSelectors.moreBeforeAttr];
      if (before != null && int.tryParse(before) != null) {
        nextBefore = int.parse(before);
      }
    }
    if (nextBefore == null && messages.isNotEmpty) {
      nextBefore = messages.map((m) => m.id).reduce((a, b) => a < b ? a : b);
    }
    final hasMore = nextBefore != null;

    final ch = Channel(
      username: channel,
      title: title,
      description: description,
      subscribers: subscribers,
      avatarUrl: avatarUrl,
      verified: verified,
      previewAvailable: messages.isNotEmpty || info != null,
      isGroup: isGroup,
    );
    return FetchPage(
      channel: ch,
      messages: messages,
      nextBefore: nextBefore,
      hasMore: hasMore,
    );
  }

  /// Message widgets: any element whose class contains
  /// 'tgme_widget_message' and which carries a data-post attribute
  /// (covers tgme_widget_message, tgme_widget_message_centered, ...).
  static List<Element> findMessageWidgets(Element? root) {
    final out = <Element>[];
    if (root == null) return out;
    for (final el in root.querySelectorAll('[${PreviewSelectors.dataPostAttr}]')) {
      if (el.classes.any((c) => c.startsWith(PreviewSelectors.messageWidgetPrefix))) {
        out.add(el);
      }
    }
    return out;
  }

  static List<Media> _extractMedia(Element node) {
    final media = <Media>[];

    final player = node.querySelector(PreviewSelectors.messageVideoPlayer);
    final video = node.querySelector(PreviewSelectors.messageVideo);
    if (player != null || video != null) {
      String? src = video?.attributes['src'];
      if (src == null && player != null) {
        src = player.querySelector('video')?.attributes['src'];
      }
      String? thumb;
      final thumbNode = node.querySelector(PreviewSelectors.messageVideoThumb);
      if (thumbNode != null) thumb = extractBackgroundUrl(thumbNode.attributes['style']);
      media.add(Media(
        type: 'video',
        previewUrl: thumb,
        url: src,
        note: player != null ? 'video player' : 'video file',
      ));
    }

    final photo = node.querySelector(PreviewSelectors.messagePhoto);
    if (photo != null) {
      String? url = photo.querySelector('img')?.attributes['src'];
      if (url == null) url = extractBackgroundUrl(photo.attributes['style']);
      if (url != null) media.add(Media(type: 'photo', previewUrl: url));
    }

    final lp = node.querySelector(PreviewSelectors.messageLinkPreview);
    if (lp != null) {
      final href = lp.attributes['href'];
      final titleNode = lp.querySelector(PreviewSelectors.linkPreviewTitle);
      media.add(Media(
        type: 'link_preview',
        url: href,
        note: titleNode != null ? stripTags(titleNode.text) : null,
      ));
    }

    return media;
  }

  static List<Reaction> _extractReactions(Element node) {
    final out = <Reaction>[];
    for (final r in node.querySelectorAll(PreviewSelectors.reaction)) {
      String? emoji;
      String? emojiId;

      // custom emoji: <tg-emoji emoji-id="...">
      final te = r.querySelector(PreviewSelectors.reactionEmoji);
      if (te != null) emojiId = te.attributes[PreviewSelectors.reactionEmojiIdAttr];

      // unicode emoji in a nested icon element
      final icon = r.querySelector('i.tgme_reaction_icon') ?? r.querySelector('i');
      if (icon != null) {
        final t = stripTags(icon.text);
        if (t.isNotEmpty) emoji = t;
      }
      if (emoji == null && emojiId == null) {
        // bare unicode emoji as the reaction's own text
        final raw = stripTags(r.text);
        if (raw.isNotEmpty && !RegExp(r'^[\d.,]+\s*[KM]?$').hasMatch(raw)) {
          emoji = raw;
        }
      }

      int? count;
      final cntNode = r.querySelector(PreviewSelectors.reactionCount);
      if (cntNode != null) {
        count = parseViews(stripTags(cntNode.text));
      } else {
        final raw = stripTags(r.text);
        final parsed = parseViews(raw);
        if (parsed != null && raw != emoji) count = parsed;
      }

      out.add(Reaction(
        emoji: emoji,
        emojiId: emojiId,
        count: count,
        paid: r.classes.contains(PreviewSelectors.reactionPaidClass),
      ));
    }
    return out;
  }
}

/// Classify an HTTP response as a usable preview page or a typed error.
/// Mirrors tools/tg_preview.py classify_response.
PreviewError? classifyResponse(int status, String finalUrl, String body) {
  // Telegram redirects private/nonexistent previews to telegram.org.
  if (finalUrl.contains('telegram.org') && !finalUrl.contains('/s/')) {
    return PreviewError(
        PreviewErrorKinds.privateOrNotFound,
        'redirected to $finalUrl (no public preview)');
  }
  if (status == 429) {
    return PreviewError(PreviewErrorKinds.rateLimited, 'HTTP 429 Too Many Requests');
  }
  if (!body.contains('tgme_widget_message') && !body.contains('tgme_channel_info')) {
    final lower = body.toLowerCase();
    if (lower.contains('log in') || lower.contains('sign in')) {
      return PreviewError(PreviewErrorKinds.noPreview, 'login wall encountered');
    }
    return PreviewError(PreviewErrorKinds.noPreview, 'no preview markup found');
  }
  return null;
}
