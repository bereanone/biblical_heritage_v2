import 'dart:convert';

import 'package:image/image.dart' as raster;

/// WebKit's PDF shading output can drop alpha from CSS color gradients.
/// Use an ordinary transparent PNG for supported axis-aligned gradients in
/// the print copy. The editable HTML, artwork and lettering stay unchanged.
String journalPdfHtml(String html) {
  var result = html.replaceAllMapped(
    RegExp(r'(<style\b[^>]*>)([\s\S]*?)(</style\s*>)', caseSensitive: false),
    (match) => '${match[1]}${_rasterizeBackgrounds(match[2]!)}${match[3]}',
  );
  result = result.replaceAllMapped(
    RegExp(r'''\bstyle\s*=\s*(["'])([\s\S]*?)\1''', caseSensitive: false),
    (match) =>
        'style=${match[1]}${_rasterizeBackgrounds(match[2]!)}${match[1]}',
  );
  return _fitCoverForPrint(result);
}

String _rasterizeBackgrounds(String css) {
  final starts = RegExp(
    r'\bbackground(?:-image)?\s*:\s*linear-gradient\(',
    caseSensitive: false,
  );
  final result = StringBuffer();
  var copied = 0;
  for (final match in starts.allMatches(css)) {
    if (match.start < copied) continue;
    final open = css.indexOf('(', match.start);
    final end = _gradientEnd(css, open);
    if (end == null) continue;
    final suffix = RegExp(
      r'^\s*(!important\s*)?(?=[;}]|$)',
      caseSensitive: false,
    ).firstMatch(css.substring(end));
    if (suffix == null) continue; // Multiple background layers are untouched.
    final image = _gradient(css.substring(open + 1, end - 1));
    if (image == null) continue;
    final property = css
        .substring(match.start, css.indexOf(':', match.start))
        .toLowerCase()
        .trim();
    result.write(css.substring(copied, match.start));
    result.write(_backgroundImage(property, image, suffix[1] != null));
    copied = end + suffix.end;
  }
  if (copied == 0) return css;
  result.write(css.substring(copied));
  return result.toString();
}

int? _gradientEnd(String css, int open) {
  var depth = 1, end = open + 1;
  while (end < css.length && depth > 0) {
    if (css[end] == '(') depth++;
    if (css[end] == ')') depth--;
    end++;
  }
  return depth == 0 ? end : null;
}

String _backgroundImage(String property, String image, bool isImportant) {
  final important = isImportant ? ' !important' : '';
  if (property == 'background') {
    return 'background:url($image) 0 0 / 100% 100% no-repeat$important';
  }
  return 'background-image:url($image)$important;background-size:100% 100%$important;background-repeat:no-repeat$important';
}

String _fitCoverForPrint(String html) {
  // Keep this book-cover template at its authored aspect ratio. A fixed
  // inch height combined with native print scaling can spill a blank strip
  // onto an otherwise empty second page.
  if (!html.contains('original-cover') ||
      html.contains('journal-pdf-cover-fit')) {
    return html;
  }
  const fit =
      '<style id="journal-pdf-cover-fit">@media print{.original-cover{height:auto!important;aspect-ratio:8.5/11!important;break-inside:avoid}}</style>';
  final head = RegExp(r'</head\s*>', caseSensitive: false);
  return head.hasMatch(html)
      ? html.replaceFirst(head, '$fit</head>')
      : '$html$fit';
}

typedef _Color = ({double r, double g, double b, double a});

_Color? _color(String value) {
  value = value.toLowerCase();
  if (value == 'transparent') return (r: 0, g: 0, b: 0, a: 0);
  return value.startsWith('#') ? _hexColor(value) : _rgbColor(value);
}

_Color? _hexColor(String value) {
  var hex = value.substring(1);
  if (hex.length == 3 || hex.length == 4) {
    hex = hex.split('').map((c) => '$c$c').join();
  }
  if (hex.length == 6) hex += 'ff';
  if (hex.length != 8) return null;
  final number = int.tryParse(hex, radix: 16);
  if (number == null) return null;
  return (
    r: ((number >> 24) & 255).toDouble(),
    g: ((number >> 16) & 255).toDouble(),
    b: ((number >> 8) & 255).toDouble(),
    a: (number & 255) / 255,
  );
}

_Color? _rgbColor(String value) {
  final rgb = RegExp(r'^rgba?\((.*)\)$').firstMatch(value);
  if (rgb == null) return null;
  final parts = rgb[1]!
      .replaceAll('/', ' ')
      .split(RegExp(r'[,\s]+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.length < 3 || parts.length > 4) return null;
  final r = _channel(parts[0], 255),
      g = _channel(parts[1], 255),
      b = _channel(parts[2], 255),
      a = parts.length == 4 ? _channel(parts[3], 1) : 1.0;
  return r == null || g == null || b == null || a == null
      ? null
      : (r: r, g: g, b: b, a: a);
}

double? _channel(String text, double max) {
  final percent = text.endsWith('%');
  final n = double.tryParse(
    percent ? text.substring(0, text.length - 1) : text,
  );
  return n == null
      ? null
      : (percent ? n * max / 100 : n).clamp(0, max).toDouble();
}

String? _gradient(String source) {
  final parts = _gradientArguments(source);
  final direction = switch (parts.first.toLowerCase()) {
    'to bottom' || '180deg' => (horizontal: false, reverse: false),
    'to top' || '0deg' || '360deg' => (horizontal: false, reverse: true),
    'to right' || '90deg' => (horizontal: true, reverse: false),
    'to left' || '270deg' => (horizontal: true, reverse: true),
    _ => null,
  };
  if (direction != null) parts.removeAt(0);
  final parsed = _gradientStops(parts);
  if (parsed == null) return null;
  return _renderGradient(
    parsed.colors,
    _fillStops(parsed.stops),
    horizontal: direction?.horizontal ?? false,
    reverse: direction?.reverse ?? false,
  );
}

List<String> _gradientArguments(String source) {
  final parts = <String>[];
  var depth = 0, start = 0;
  for (var i = 0; i < source.length; i++) {
    if (source[i] == '(') depth++;
    if (source[i] == ')') depth--;
    if (source[i] == ',' && depth == 0) {
      parts.add(source.substring(start, i).trim());
      start = i + 1;
    }
  }
  parts.add(source.substring(start).trim());
  return parts;
}

({List<_Color> colors, List<double?> stops})? _gradientStops(
  List<String> parts,
) {
  if (parts.length < 2) return null;
  final colors = <_Color>[];
  final stops = <double?>[];
  for (final part in parts) {
    final match = RegExp(
      r'^(#[\da-fA-F]{3,8}|rgba?\([^)]*\)|transparent)(?:\s+([\d.]+)%)?$',
    ).firstMatch(part);
    if (match == null) return null;
    final color = _color(match[1]!);
    if (color == null) return null;
    colors.add(color);
    stops.add(match[2] == null ? null : double.tryParse(match[2]!)! / 100);
  }
  if (colors.every((color) => color.a == 1) ||
      stops.any((stop) => stop != null && (stop < 0 || stop > 1))) {
    return null;
  }
  return (colors: colors, stops: stops);
}

List<double> _fillStops(List<double?> stops) {
  stops[0] ??= 0;
  stops[stops.length - 1] ??= 1;
  for (var i = 1; i < stops.length; i++) {
    if (stops[i] != null) {
      stops[i] = stops[i]!.clamp(stops[i - 1] ?? 0, 1);
      continue;
    }
    var end = i + 1;
    while (stops[end] == null) {
      end++;
    }
    final left = stops[i - 1]!, right = stops[end]!.clamp(left, 1);
    for (var j = i; j < end; j++) {
      stops[j] = left + (right - left) * (j - i + 1) / (end - i + 1);
    }
    i = end - 1;
  }
  return stops.cast<double>();
}

String _renderGradient(
  List<_Color> colors,
  List<double> stops, {
  required bool horizontal,
  required bool reverse,
}) {
  const length = 2048;
  final image = raster.Image(
    width: horizontal ? length : 1,
    height: horizontal ? 1 : length,
    numChannels: 4,
  );
  var segment = 0;
  for (var i = 0; i < length; i++) {
    final t = i / (length - 1);
    while (segment < stops.length - 2 && t >= stops[segment + 1]) {
      segment++;
    }
    final span = stops[segment + 1] - stops[segment];
    final fraction = span <= 0
        ? 1.0
        : ((t - stops[segment]) / span).clamp(0, 1);
    final color = _interpolateColor(
      colors[segment],
      colors[segment + 1],
      fraction,
    );
    final offset = reverse ? length - i - 1 : i;
    image.setPixelRgba(
      horizontal ? offset : 0,
      horizontal ? 0 : offset,
      color.r,
      color.g,
      color.b,
      color.a,
    );
  }
  return 'data:image/png;base64,${base64Encode(raster.encodePng(image))}';
}

({int r, int g, int b, int a}) _interpolateColor(
  _Color first,
  _Color last,
  num fraction,
) {
  final alpha = first.a * (1 - fraction) + last.a * fraction;
  int mix(double a, double b) => alpha == 0
      ? 0
      : ((a * first.a * (1 - fraction) + b * last.a * fraction) / alpha)
            .round()
            .clamp(0, 255);
  return (
    r: mix(first.r, last.r),
    g: mix(first.g, last.g),
    b: mix(first.b, last.b),
    a: (alpha * 255).round(),
  );
}
