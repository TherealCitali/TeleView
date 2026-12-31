/// Accepted channel-input forms and normalization to a username.
///
/// Supports:
/// - bare username: `durov`, `@durov`, `durov/`
/// - channel link: `https://t.me/durov`
/// - preview link: `https://t.me/s/durov`
/// - single post: `https://t.me/durov/564` (also carries a message id)
/// - preview page: `https://t.me/s/durov?before=564` / `?q=privacy`
/// - scheme-less variants and `t.me/s/durov/` trailing slash
///
/// Group links (`t.me/<group>`) and invite links are intentionally NOT
/// treated as channels: the anonymous preview only exists for public
/// broadcast channels. Anything that is not clearly a channel input throws
/// [InvalidChannelInput] so the UI can explain it.
class InvalidChannelInput implements Exception {
  final String input;
  final String message;
  InvalidChannelInput(this.input,
      [this.message = 'Not a valid public channel input']);
  @override
  String toString() => 'InvalidChannelInput: $input ($message)';
}

class ParsedChannelInput {
  final String username;
  final int? messageId; // present when the input is a single-post link
  const ParsedChannelInput({required this.username, this.messageId});
}

final _channelPathRe = RegExp(
  r'^(?:https?://)?(?:www\.)?t\.me/(?:s/)?(?P<name>[A-Za-z0-9_]+)(?:/(?P<msg>\d+))?/?(?:\?.*)?$',
);

/// Normalize any accepted input form to a channel username.
/// Throws [InvalidChannelInput] when the input is not a public-channel form.
ParsedChannelInput parseChannelInput(String raw) {
  final input = raw.trim();
  if (input.isEmpty) {
    throw InvalidChannelInput(input);
  }

  // Bare username forms: @name, name, name/
  if (!input.contains('://') && !input.startsWith('t.me')) {
    final bare = input.startsWith('@') ? input.substring(1) : input;
    final name = bare.split('/').first.trim();
    if (name.isEmpty || !_isValidUsername(name)) {
      throw InvalidChannelInput(input);
    }
    return ParsedChannelInput(username: name.toLowerCase());
  }

  final m = _channelPathRe.firstMatch(input);
  if (m == null) {
    throw InvalidChannelInput(input);
  }
  final name = m.group('name')!;
  if (!_isValidUsername(name)) {
    throw InvalidChannelInput(input);
  }
  final msg = m.group('msg');
  return ParsedChannelInput(
    username: name.toLowerCase(),
    messageId: msg != null ? int.tryParse(msg) : null,
  );
}

bool _isValidUsername(String name) {
  // Telegram usernames: 5-32 chars, letters/digits/underscore, must start
  // with a letter. Keep the check strict enough to reject group short
  // links and junk; the preview will still be the final arbiter.
  if (name.length < 5 || name.length > 32) return false;
  final first = name.codeUnitAt(0);
  if (!(first >= 65 && first <= 90) && !(first >= 97 && first <= 122)) {
    return false;
  }
  return RegExp(r'^[A-Za-z0-9_]+$').hasMatch(name);
}

/// Convenience: just the username.
String extractUsername(String raw) => parseChannelInput(raw).username;
