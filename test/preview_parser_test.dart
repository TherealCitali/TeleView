import 'dart:io';

import 'package:tg_viewer/core/errors/preview_errors.dart';
import 'package:tg_viewer/core/parser/preview_parser.dart';
import 'package:test/test.dart';

/// Mirrors tools/validate_fixtures.py — the empirical assertions against
/// real t.me/s/ markup. Run from the package root: `dart test`.
String fixture(String name) => File('fixtures/$name').readAsStringSync();

void main() {
  group('telegram.html (newest page)', () {
    final page = PreviewParser.parse(fixture('telegram.html'), 'telegram');

    test('parses 20 messages in ascending id order', () {
      expect(page.messages.length, 20);
      for (var i = 1; i < page.messages.length; i++) {
        expect(page.messages[i].id, greaterThan(page.messages[i - 1].id));
      }
    });

    test('channel metadata', () {
      expect(page.channel.title, contains('Telegram'));
      expect(page.channel.description, isNotEmpty);
      expect(page.channel.subscribers, isNotEmpty);
      expect(page.channel.avatarUrl, isNotEmpty);
    });

    test('first message fields', () {
      final m = page.messages.first;
      expect(m.id, 441);
      expect(m.url, 'https://t.me/telegram/441');
      expect(m.dateIso, isNotEmpty);
      expect(m.dateDisplay, isNotEmpty);
      expect(m.textHtml.trim(), isNotEmpty);
      expect(m.textMd.contains('\n') || m.textMd.isNotEmpty, isTrue);
    });

    test('pagination: next_before == min id, has_more', () {
      expect(page.nextBefore, 441);
      expect(page.hasMore, isTrue);
    });

    test('media, link previews and view counts', () {
      expect(page.messages.any((m) => m.media.isNotEmpty), isTrue);
      expect(
        page.messages.any((m) =>
            m.media.any((x) => x.type == 'video' && x.previewUrl != null)),
        isTrue,
      );
      expect(page.messages.any((m) =>
          m.media.any((x) => x.type == 'link_preview')), isTrue);
      final views =
          page.messages.where((m) => m.viewsApprox != null).toList();
      expect(views, isNotEmpty);
      expect(views.first.viewsApproximate, isTrue);
    });
  });

  group('durov.html (reactions + forwards)', () {
    final page = PreviewParser.parse(fixture('durov.html'), 'durov');

    test('parses 20 messages', () {
      expect(page.messages.length, 20);
    });

    test('reactions have emoji or emoji_id and a count', () {
      final reactions =
          page.messages.expand((m) => m.reactions).toList();
      expect(reactions, isNotEmpty);
      // Matches Python validate_fixtures.py: at least one reaction has
      // an emoji or emoji_id (paid Stars reactions carry neither).
      expect(reactions.any((r) => r.emoji != null || r.emojiId != null), isTrue);
      expect(reactions.any((r) => r.count != null), isTrue);
    });

    test('forwarded-from parsed', () {
      expect(page.messages.where((m) => m.forwardFrom != null).length, greaterThan(0));
    });
  });

  group('telegram_before.html (pagination)', () {
    final page = PreviewParser.parse(fixture('telegram_before.html'), 'telegram');

    test('older page: all ids < 441, next_before == 420', () {
      expect(page.messages.length, 20);
      expect(page.messages.every((m) => m.id < 441), isTrue);
      expect(page.nextBefore, 420);
      expect(page.hasMore, isTrue);
    });
  });

  group('telegram_search.html (?q=)', () {
    test('search page parses 20 messages', () {
      final page = PreviewParser.parse(fixture('telegram_search.html'), 'telegram');
      expect(page.messages.length, 20);
    });
  });

  group('durov_before.html (empty end-of-history)', () {
    test('empty feed parses to 0 messages, has_more false', () {
      final page = PreviewParser.parse(fixture('durov_before.html'), 'durov');
      expect(page.messages, isEmpty);
      expect(page.hasMore, isFalse);
    });
  });

  group('classifyResponse', () {
    test('redirect to telegram.org -> private_or_not_found', () {
      final err = classifyResponse(
          200, 'https://telegram.org/', fixture('notfound.html'));
      expect(err, isNotNull);
      expect(err!.kind, PreviewErrorKinds.privateOrNotFound);
    });

    test('429 -> rate_limited', () {
      final err = classifyResponse(429, 'https://t.me/s/telegram', '');
      expect(err?.kind, PreviewErrorKinds.rateLimited);
    });

    test('markup-free body -> no_preview', () {
      final err = classifyResponse(200, 'https://t.me/s/x', '<html></html>');
      expect(err?.kind, PreviewErrorKinds.noPreview);
    });
  });
}
