part of 'pdf_object_edit.dart';

Future<Uint8List> _pdfEditFontData(PdfTextEdit edit) async {
  final family = edit.font == 'Original font' ? 'Arial' : edit.font;
  if (!const [
    'Arial',
    'Georgia',
    'Times New Roman',
    'Courier New',
  ].contains(family)) {
    throw const FormatException('Choose one of the available PDF fonts.');
  }
  final style =
      '${edit.bold ? ' Bold' : ''}${edit.italic ? (family == 'Arial' ? ' Italic' : ' Italic') : ''}';
  // The system supplies these fonts locally; they are embedded in the PDF.
  var filename = '$family$style.ttf';
  if (edit.bold && edit.italic) filename = '$family Bold Italic.ttf';
  final file = File('/System/Library/Fonts/Supplemental/$filename');
  if (!await file.exists()) {
    throw FormatException(
      '$family${style.isEmpty ? '' : style} is unavailable on this Mac.',
    );
  }
  return file.readAsBytes();
}
