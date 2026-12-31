import 'dart:math';

/// Generates a deterministic, vivid color seed from a string (e.g. a
/// channel username or title). Used for per-channel dynamic Material 3
/// color schemes.
class DynamicColor {
  const DynamicColor._();

  // A set of vivid Material-3-ish base hues. We pick one based on the hash
  // and derive the color with a bit of saturation/lightness variation so
  // different channels get distinct but harmonious palettes.
  static const _hues = <double>[
    200.0, // blue
    215.0, // indigo
    250.0, // violet
    280.0, // purple
    320.0, // pink
    350.0, // red
    15.0, // orange
    45.0, // amber
    80.0, // green
    130.0, // teal
    170.0, // cyan
  ];

  /// Returns a hex color string (e.g. `#1A73E8`) derived deterministically
  /// from [seed].
  static String fromSeed(String seed) {
    final h = seed.hashCode;
    final hue = _hues[(h.abs() % _hues.length)];
    // vary saturation and lightness slightly for visual variety
    final sat = 60.0 + ((h.abs() >> 3) % 25);
    final light = 45.0 + ((h.abs() >> 7) % 12);
    return _hslToHex(hue, sat, light);
  }

  /// Convert HSL (h in [0,360), s/l in [0,100]) to a hex string.
  static String _hslToHex(double h, double s, double l) {
    h = h % 360.0;
    if (h < 0) h += 360.0;
    s = s / 100.0;
    l = l / 100.0;
    // c = (1 - |2l - 1|) * s
    final c = (1 - (2 * l - 1).abs()) * s;
    // x = c * (1 - |h/60 mod 2 - 1|)
    final x = c * (1 - (h / 60.0 % 2 - 1).abs());
    // m = l - c/2
    final m = l - c / 2;

    double r, g, b;
    if (h < 60) {
      r = c;
      g = x;
      b = 0;
    } else if (h < 120) {
      r = x;
      g = c;
      b = 0;
    } else if (h < 180) {
      r = 0;
      g = c;
      b = x;
    } else if (h < 240) {
      r = 0;
      g = x;
      b = c;
    } else if (h < 300) {
      r = x;
      g = 0;
      b = c;
    } else {
      r = c;
      g = 0;
      b = x;
    }

    final toByte = (double v) =>
        ((v + m) * 255).round().clamp(0, 255).toInt();
    return '#${toByte(r).toRadixString(16).padLeft(2, '0')}${toByte(g)
        .toRadixString(16)
        .padLeft(2, '0')}${toByte(b).toRadixString(16).padLeft(2, '0')}'
        .toUpperCase();
  }

  /// Parse a hex color string to a 0xAARRGGBB int.
  static int hexToColor(String hex) {
    String h = hex.replaceFirst('#', '');
    if (h.length == 3) {
      h = h
          .split('')
          .map((c) => c + c)
          .join();
    }
    final value = int.tryParse(h, radix: 16) ?? 0xFF0B57D0;
    return 0xFF000000 | value;
  }
}
