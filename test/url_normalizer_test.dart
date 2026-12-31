import 'package:tg_viewer/core/urls/url_normalizer.dart';
import 'package:test/test.dart';

void main() {
  group('parseChannelInput', () {
    test('accepts bare username forms', () {
      expect(parseChannelInput('durov').username, 'durov');
      expect(parseChannelInput('@durov').username, 'durov');
      expect(parseChannelInput('durov/').username, 'durov');
    });

    test('accepts t.me link forms', () {
      expect(parseChannelInput('https://t.me/durov').username, 'durov');
      expect(parseChannelInput('http://t.me/durov').username, 'durov');
      expect(parseChannelInput('t.me/durov').username, 'durov');
      expect(parseChannelInput('https://www.t.me/durov').username, 'durov');
      expect(parseChannelInput('https://t.me/s/durov').username, 'durov');
      expect(parseChannelInput('https://t.me/s/durov/').username, 'durov');
    });

    test('extracts message id from single-post links', () {
      final p = parseChannelInput('https://t.me/durov/564');
      expect(p.username, 'durov');
      expect(p.messageId, 564);
    });

    test('ignores query strings', () {
      final p = parseChannelInput('https://t.me/s/durov?before=564');
      expect(p.username, 'durov');
      expect(p.messageId, isNull);
    });

    test('normalizes case and rejects invalid usernames', () {
      expect(parseChannelInput('DUROV').username, 'durov');
      expect(() => parseChannelInput('ab'), throwsA(isA<InvalidChannelInput>()));
      expect(() => parseChannelInput('https://t.me/12345'),
          throwsA(isA<InvalidChannelInput>()));
      expect(() => parseChannelInput(''), throwsA(isA<InvalidChannelInput>()));
      expect(() => parseChannelInput('https://t.me/s/-bad-'),
          throwsA(isA<InvalidChannelInput>()));
    });
  });
}
