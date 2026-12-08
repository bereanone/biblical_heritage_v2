import 'dart:convert';
import 'dart:io';

import 'package:docx_creator/docx_creator.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html_to_pdf/flutter_native_html_to_pdf.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'journal_word_document.dart';
import 'journal_export.dart';
import 'journal_fonts.dart';
import 'journal_page_setup.dart';
import 'journal_pdf_html.dart';
import 'journal_rtf_writer.dart';
import 'journal_text_file.dart';

enum JournalSavePreference {
  lastUsed(null),
  html(JournalExportFormat.html),
  word(JournalExportFormat.word),
  pdf(JournalExportFormat.pdf),
  rtf(JournalExportFormat.rtf),
  text(JournalExportFormat.text);

  const JournalSavePreference(this.format);
  final JournalExportFormat? format;
  String get label => format?.label ?? 'Last used format';

  static const _key = 'journal_default_save_format_v1';

  static Future<JournalSavePreference> load() async {
    final preferences = await SharedPreferences.getInstance();
    final saved = preferences.getString(_key);
    return values.where((option) => option.name == saved).firstOrNull ??
        lastUsed;
  }

  Future<void> save() async {
    final preferences = await SharedPreferences.getInstance();
    if (!await preferences.setString(_key, name)) {
      throw StateError('Could not save the default format.');
    }
  }

  static Future<JournalExportFormat> defaultFormat() async {
    final preference = await load();
    return preference.format ?? await JournalExportFormat.lastUsed();
  }
}

enum JournalExportFormat {
  html('HTML (.html)', 'html'),
  pdf('PDF', 'pdf'),
  word('Word (.docx)', 'docx'),
  rtf('Rich Text (.rtf)', 'rtf'),
  text('Plain Text (.txt), words only', 'txt');

  const JournalExportFormat(this.label, this.extension);
  final String label;
  final String extension;

  /// The format a file name's extension names; Word for anything else.
  static JournalExportFormat fromName(String name) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.htm')) return html;
    return values
            .where((format) => lower.endsWith('.${format.extension}'))
            .firstOrNull ??
        word;
  }

  /// A short name for messages, such as "Replace original RTF file?".
  String get shortName => switch (this) {
    html => 'HTML',
    pdf => 'PDF',
    word => 'Word',
    rtf => 'RTF',
    text => 'text',
  };

  static const _preferenceKey = 'journal_export_format_v1';

  static Future<JournalExportFormat> lastUsed() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString(_preferenceKey);
    return values.where((format) => format.name == name).firstOrNull ?? pdf;
  }

  Future<void> remember() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_preferenceKey, name);
  }

  Future<Uint8List> render(
    String html, {
    required String title,
    JournalPageSetup pageSetup = const JournalPageSetup(),
  }) async {
    if (this == JournalExportFormat.html) {
      return Uint8List.fromList(utf8.encode(html));
    }
    if (this == word) {
      return _renderJournalWord(html, pageSetup);
    }
    if (this == rtf) return journalRtfBytes(html);
    if (this == text) {
      return journalTextBytes(html, windowsLineEndings: Platform.isWindows);
    }
    html = journalPdfHtml(html);
    if (Platform.isMacOS) {
      final data = await const MethodChannel('studybible/journal_print')
          .invokeMethod<Uint8List>('pdfBytes', {
            'html': await journalHtmlWithDecorativeFonts(html),
            'title': title,
            ...pageSetup.printArguments,
            if (html.contains('data-journal-pages="true"')) ...{
              'pageWidth': pageSetup.width,
              'pageHeight': pageSetup.height,
              'pageMargin': 0.0,
            },
            if (journalNeedsWebLayout(html)) 'webLayout': 'true',
          });
      if (data == null || data.isEmpty) {
        throw StateError('The PDF could not be generated.');
      }
      return data;
    }
    if (Platform.isIOS || Platform.isAndroid) {
      final margin = html.contains('data-journal-pages="true"')
          ? 0
          : pageSetup.margins.points;
      final css = margin == null
          ? ''
          : '<style>@page{margin:${margin}pt}'
                '@media print{body{margin:0;padding:0;max-width:none}}</style>';
      final printable = css.isEmpty
          ? html
          : html.replaceFirst('</head>', '$css</head>');
      return HtmlToPdfConverter().convertHtmlToPdfBytes(
        html: await journalHtmlWithDecorativeFonts(printable),
        pageSize: PdfPageSize.custom(
          width: pageSetup.width,
          height: pageSetup.height,
        ),
      );
    }
    final pdf = PdfExporter();
    await _registerJournalPdfFonts(pdf, html);
    return pdf.exportToBytes(
      journalWordDocument(html, forPdf: true, pageSetup: pageSetup),
    );
  }
}

Future<Uint8List> _renderJournalWord(
  String html,
  JournalPageSetup pageSetup,
) async {
  final document = journalWordDocument(
    html,
    pageSetup: pageSetup,
    explora: journalUsesExplora(html) ? await loadJournalExplora() : null,
    almendraDisplay: journalUsesAlmendraDisplay(html)
        ? await loadJournalAlmendraDisplay()
        : null,
  );
  return DocxExporter().exportToBytes(document);
}

Future<void> _registerJournalPdfFonts(PdfExporter pdf, String html) async {
  if (journalUsesExplora(html)) {
    pdf.registerFont(journalExploraFamily, await loadJournalExplora());
  }
  if (journalUsesAlmendraDisplay(html)) {
    pdf.registerFont(
      journalAlmendraDisplayFamily,
      await loadJournalAlmendraDisplay(),
    );
  }
}
