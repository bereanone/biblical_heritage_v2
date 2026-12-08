import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as image;

const journalFloatingStyles = {
  'square',
  'tight',
  'through',
  'top-bottom',
  'behind',
  'front',
};

const journalImageMaxBytes = 1024 * 1024;
const journalImageMaxDimension = 1600;

final _dataUrl = RegExp(
  r'^data:image/(png|jpe?g);base64,([A-Za-z0-9+/]+={0,2})$',
);

({Uint8List bytes, String extension, int width, int height})? readJournalImage(
  String? source,
) {
  if (source == null ||
      source.length > 4 * ((journalImageMaxBytes + 2) ~/ 3) + 32) {
    return null;
  }
  final match = _dataUrl.firstMatch(source);
  if (match == null) return null;
  try {
    final bytes = base64Decode(match[2]!);
    if (bytes.length > journalImageMaxBytes) return null;
    final extension = match[1] == 'png' ? 'png' : 'jpeg';
    final decoder = extension == 'png'
        ? image.PngDecoder()
        : image.JpegDecoder();
    final info = decoder.startDecode(bytes);
    if (info == null ||
        info.width <= 0 ||
        info.height <= 0 ||
        info.width > 6000 ||
        info.height > 6000) {
      return null;
    }
    return (
      bytes: bytes,
      extension: extension,
      width: info.width,
      height: info.height,
    );
  } catch (_) {
    return null;
  }
}

int journalImageDisplayWidth(
  String? width, {
  String? style,
  int fallback = 320,
}) {
  final cssWidth = RegExp(
    r'(?:^|;)\s*width\s*:\s*([\d.]+)\s*(px|pt)(?:\s*;|\s*$)',
    caseSensitive: false,
  ).firstMatch(style ?? '');
  final cssValue = double.tryParse(cssWidth?.group(1) ?? '');
  final pixels =
      int.tryParse(width ?? '') ??
      (cssValue == null
          ? fallback
          : (cssValue * (cssWidth![2]!.toLowerCase() == 'pt' ? 4 / 3 : 1))
                .clamp(1, 1200)
                .round());
  return pixels.clamp(1, 1200);
}

/// Run off the UI thread when opening large phone photos.
Map<String, Object> prepareJournalImage(Uint8List bytes) {
  final decoder = image.findDecoderForData(bytes);
  if (decoder is! image.PngDecoder && decoder is! image.JpegDecoder) {
    throw const FormatException('Choose a JPEG or PNG image.');
  }
  final info = decoder!.startDecode(bytes);
  if (info == null ||
      info.width <= 0 ||
      info.height <= 0 ||
      info.width * info.height > 30 * 1000 * 1000) {
    throw const FormatException(
      'Could not read the image. Choose a smaller JPEG or PNG.',
    );
  }
  final decoded = decoder.decodeFrame(0);
  if (decoded == null) throw const FormatException('Could not read the image.');
  var bitmap = image.bakeOrientation(decoded);
  final png = decoder is image.PngDecoder;
  final format = png ? 'png' : 'jpeg';
  if (bitmap.width > journalImageMaxDimension ||
      bitmap.height > journalImageMaxDimension) {
    bitmap = bitmap.width >= bitmap.height
        ? image.copyResize(bitmap, width: journalImageMaxDimension)
        : image.copyResize(bitmap, height: journalImageMaxDimension);
  }
  Uint8List encode() =>
      png ? image.encodePng(bitmap) : image.encodeJpg(bitmap, quality: 86);
  var encoded = encode();
  while (encoded.length > journalImageMaxBytes) {
    bitmap = image.copyResize(
      bitmap,
      width: (bitmap.width * .75).round().clamp(1, 1600),
      height: (bitmap.height * .75).round().clamp(1, 1600),
      maintainAspect: true,
    );
    encoded = encode();
  }
  return {
    'src': 'data:image/$format;base64,${base64Encode(encoded)}',
    'width': bitmap.width.clamp(1, 320),
  };
}
