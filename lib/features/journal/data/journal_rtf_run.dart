import 'dart:convert';

import 'package:html/dom.dart' as dom;

import 'journal_rtf_layout.dart';

/// The formatting of a run of text as the Journal's RTF writer writes it,
/// read from the page's tags and styles.
class JournalRtfRun {
  const JournalRtfRun({
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strike = false,
    this.halfPoints,
    this.color,
    this.highlight,
    this.superscript = false,
    this.subscript = false,
    this.monospace = false,
    this.font,
  });

  final bool bold, italic, underline, strike, superscript, subscript, monospace;
  final int? halfPoints;
  final String? color, highlight, font;

  JournalRtfRun copyWith({
    bool? bold,
    bool? italic,
    bool? underline,
    bool? strike,
    int? halfPoints,
    String? color,
    String? highlight,
    bool? superscript,
    bool? subscript,
    bool? monospace,
    String? font,
  }) => JournalRtfRun(
    bold: bold ?? this.bold,
    italic: italic ?? this.italic,
    underline: underline ?? this.underline,
    strike: strike ?? this.strike,
    halfPoints: halfPoints ?? this.halfPoints,
    color: color ?? this.color,
    highlight: highlight ?? this.highlight,
    superscript: superscript ?? this.superscript,
    subscript: subscript ?? this.subscript,
    monospace: monospace ?? this.monospace,
    font: font ?? this.font,
  );

  /// This formatting with [element]'s tag and styles added.
  JournalRtfRun styledBy(dom.Element element) {
    var next = _tagged(element);
    for (final rule in (element.attributes['style'] ?? '').split(';')) {
      final colon = rule.indexOf(':');
      if (colon < 0) continue;
      final name = rule.substring(0, colon).trim().toLowerCase();
      final raw = rule.substring(colon + 1).trim();
      next =
          next._colored(name, raw) ?? next._weighted(name, raw.toLowerCase());
    }
    return next;
  }

  JournalRtfRun _tagged(dom.Element element) => switch (element.localName) {
    'b' || 'strong' => copyWith(bold: true),
    'i' || 'em' => copyWith(italic: true),
    'u' => copyWith(underline: true),
    's' || 'strike' || 'del' => copyWith(strike: true),
    'sup' => copyWith(superscript: true),
    'sub' => copyWith(subscript: true),
    'code' => copyWith(monospace: true),
    'mark' => copyWith(
      highlight:
          journalRtfHex(element.attributes['data-color'] ?? '') ??
          highlight ??
          'FFF59D',
    ),
    _ => this,
  };

  /// Font, colour and size styles; null for any other style.
  JournalRtfRun? _colored(String name, String raw) {
    final value = raw.toLowerCase();
    return switch (name) {
      'font-family' => copyWith(font: journalRtfFontName(raw)),
      'color' => copyWith(color: journalRtfHex(value)),
      'background-color' ||
      'background' => copyWith(highlight: journalRtfHex(value)),
      'font-size' => copyWith(halfPoints: journalRtfHalfPoints(value)),
      _ => null,
    };
  }

  /// Weight, slant and line styles.
  JournalRtfRun _weighted(String name, String value) => switch (name) {
    'font-weight' when value == 'bold' || (int.tryParse(value) ?? 400) >= 600 =>
      copyWith(bold: true),
    'font-style' when value == 'italic' => copyWith(italic: true),
    'text-decoration' || 'text-decoration-line' => copyWith(
      underline: value.contains('underline') ? true : null,
      strike: value.contains('line-through') ? true : null,
    ),
    _ => this,
  };
}

/// A picture embedded in the page (a PNG or JPEG `data:` image) as an RTF
/// picture group; '' for anything else.
String journalRtfPicture(dom.Element image) {
  final match = RegExp(
    r'^data:image/(png|jpe?g);base64,(.+)$',
    dotAll: true,
  ).firstMatch(image.attributes['src'] ?? '');
  if (match == null) return '';
  final List<int> bytes;
  try {
    bytes = base64Decode(match.group(2)!.replaceAll(RegExp(r'\s'), ''));
  } on FormatException {
    return '';
  }
  final kind = match.group(1) == 'png' ? r'\pngblip' : r'\jpegblip';
  final width = _pixels(image, 'width');
  final height = _pixels(image, 'height');
  // Sizes are in twips: 15 to a pixel.
  final size = width != null && height != null
      ? '\\picwgoal${width * 15}\\pichgoal${height * 15}'
      : '';
  final hex = StringBuffer();
  for (var i = 0; i < bytes.length; i++) {
    hex.write(bytes[i].toRadixString(16).padLeft(2, '0'));
    if (i % 64 == 63) hex.write('\n');
  }
  return '{\\pict$kind$size\n$hex}';
}

int? _pixels(dom.Element image, String name) {
  final attribute = int.tryParse(image.attributes[name] ?? '');
  if (attribute != null) return attribute;
  final match = RegExp(
    '(?:^|;)\\s*$name\\s*:\\s*([\\d.]+)px',
  ).firstMatch(image.attributes['style'] ?? '');
  return match == null ? null : double.parse(match.group(1)!).round();
}

/// RTF text: special characters escaped and everything beyond plain ASCII
/// written as a Unicode code, so it opens the same in every app.
String journalRtfEscape(String text) {
  final out = StringBuffer();
  for (final rune in text.runes) {
    out.write(_escapedRune(rune));
  }
  return out.toString();
}

String _escapedRune(int rune) {
  if (rune == 0x5C || rune == 0x7B || rune == 0x7D) {
    return '\\${String.fromCharCode(rune)}';
  }
  if (rune == 0xA0) return r'\~';
  if (rune < 0x80) return String.fromCharCode(rune);
  if (rune <= 0xFFFF) return '\\u${rune > 32767 ? rune - 65536 : rune}?';
  // Beyond the first 65,536 characters: a surrogate pair.
  final value = rune - 0x10000;
  return [
    for (final unit in [0xD800 + (value >> 10), 0xDC00 + (value & 0x3FF)])
      '\\u${unit - 65536}?',
  ].join();
}

/// A CSS colour as six hex digits, or null when it cannot be read.
String? journalRtfHex(String value) {
  final text = value.trim().toLowerCase();
  final long = RegExp(r'^#([0-9a-f]{6})$').firstMatch(text);
  if (long != null) return long.group(1)!.toUpperCase();
  final short = RegExp(r'^#([0-9a-f])([0-9a-f])([0-9a-f])$').firstMatch(text);
  if (short != null) {
    return [1, 2, 3].map((i) => short.group(i)! * 2).join().toUpperCase();
  }
  final rgb = RegExp(
    r'^rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*(?:,\s*([\d.]+)\s*)?\)$',
  ).firstMatch(text);
  if (rgb != null) {
    if (rgb.group(4) case final alpha? when double.parse(alpha) == 0) {
      return null;
    }
    return [1, 2, 3]
        .map((i) => int.parse(rgb.group(i)!).clamp(0, 255))
        .map((v) => v.toRadixString(16).padLeft(2, '0'))
        .join()
        .toUpperCase();
  }
  return null;
}

/// A CSS font size as RTF half-points.
int? journalRtfHalfPoints(String value) {
  final match = RegExp(r'^([\d.]+)\s*(pt|px|em|rem)?$').firstMatch(value);
  if (match == null) return null;
  final number = double.parse(match.group(1)!);
  final points = switch (match.group(2)) {
    'px' => number * 0.75,
    'em' || 'rem' => number * 12,
    _ => number,
  };
  final half = (points * 2).round();
  return half <= 0 || half > 3200 ? null : half;
}
