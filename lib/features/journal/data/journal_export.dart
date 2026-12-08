import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import 'journal_drop_cap.dart';
import 'journal_table_layout.dart';
import 'journal_fonts.dart';
import 'journal_repository.dart';
import 'journal_preserved_html.dart';

bool journalNeedsWebLayout(String html) =>
    journalUsesDecorativeFont(html) ||
    html.contains('data-journal-pages="true"') ||
    RegExp(r'<(?:img|table)\b', caseSensitive: false).hasMatch(html) ||
    RegExp(
      r'<(?:p|h[1-6]|span)\b[^>]*(?:data-journal-(?:drop-cap(?:-text)?|tab)\s*=|line-height\s*:)',
      caseSensitive: false,
    ).hasMatch(html);

String journalDocumentHtml(
  JournalDocument note,
  List<JournalContext> links, {
  List<JournalLessonAnnotation> annotations = const [],
}) {
  if (journalIsCompleteHtml(note.html)) return journalPreserveHtml(note.html);
  const escape = HtmlEscape();
  final title = escape.convert(note.title);
  final sources = [
    for (final link in links)
      '<li>${link.uri.isEmpty ? escape.convert(link.label) : '<a href="${escape.convert(link.uri)}">${escape.convert(link.label)}</a>'}</li>',
  ].join();
  final dates = <DateTime, List<JournalLessonAnnotation>>{};
  for (final annotation in annotations) {
    (dates[annotation.date] ??= []).add(annotation);
  }
  final responses = [
    for (final entry in dates.entries)
      '<h3>${entry.key.toIso8601String().substring(0, 10)}</h3>'
          '${entry.value.map((item) {
            final label = item.kind == JournalAnnotationKind.answer ? 'Answer' : 'Margin note';
            return '<p><strong>$label</strong> · <em>${escape.convert(item.anchor)}</em></p>'
                '<p class="lesson-entry">${escape.convert(item.text)}</p>';
          }).join()}',
  ].join();
  return '''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>$title</title>
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; font-src data:; img-src data:">
<style>
body{max-width:760px;margin:40px auto;font:18px Georgia;line-height:1.6;padding:20px}
img{max-width:100%;height:auto;max-height:65vh;object-fit:contain;vertical-align:baseline}
img[data-journal-wrap="left"]{float:left;margin:0 .65em .35em 0}
img[data-journal-wrap="right"]{float:right;margin:0 0 .35em .65em}
a{overflow-wrap:anywhere}table{border-collapse:collapse;width:100%}
td,th{border:1px solid #aaa;padding:7px}
$journalTableAppearanceCss
[data-journal-borders~="top"]{border-top-style:hidden}
[data-journal-borders~="right"]{border-right-style:hidden}
[data-journal-borders~="bottom"]{border-bottom-style:hidden}
[data-journal-borders~="left"]{border-left-style:hidden}
span[data-journal-tab]{white-space:pre;tab-size:.5in}
blockquote{border-left:3px solid #aaa;padding-left:18px}pre,.lesson-entry{white-space:pre-wrap}
p[data-journal-drop-cap="2"]{display:flow-root}
p[data-journal-drop-cap="2"]::first-letter{float:left;font-size:3em;line-height:.9;margin-inline-end:.14em}
@supports ((initial-letter:2) or (-webkit-initial-letter:2)){
  p[data-journal-drop-cap="2"]::first-letter{float:none;font-size:inherit;line-height:inherit;-webkit-initial-letter:2;initial-letter:2}
}
p[data-journal-drop-cap-font="Explora"]::first-letter{font-family:Explora,Georgia,serif;font-style:normal;font-weight:normal}
p[data-journal-drop-cap-font="Almendra Display"]::first-letter{font-family:"Almendra Display",Georgia,serif;font-style:normal;font-weight:normal}
p:has(> [data-journal-drop-cap-text="start"]){display:flow-root}
span[data-journal-drop-cap-text]{font-size:3em;line-height:.9}
span[data-journal-drop-cap-text="start"]{float:inline-start;max-width:100%;margin-inline-end:.14em}
/* Keep a sized cap run at the top of the float, rather than on its larger baseline. */
span[data-journal-drop-cap-text="start"]>span:only-child{vertical-align:top}
@supports (text-box:trim-start cap alphabetic){
  @property --journal-cap-top{syntax:"<length>";inherits:true;initial-value:0px}
  @property --journal-cap-depth{syntax:"<length>";inherits:true;initial-value:0px}
  p:has(> [data-journal-drop-cap-text="start"]){
    --journal-cap-top:calc((1lh - 1em)/2 + .1em);
    --journal-cap-depth:1.7lh;
  }
  span[data-journal-drop-cap-text="start"]{min-block-size:var(--journal-cap-depth)}
  span[data-journal-drop-cap-text="start"]:not(:has(>*)),
  span[data-journal-drop-cap-text="start"]>span:only-child{
    text-box:trim-start cap alphabetic;
    padding-block-start:var(--journal-cap-top);
  }
  span[data-journal-drop-cap-text="start"]>span:only-child{display:inline-block;max-inline-size:100%}
}
span[data-journal-drop-cap-text="inline"]{display:inline-block;vertical-align:text-top;max-width:100%}
span[data-journal-drop-cap-font="Explora"],span[data-journal-drop-cap-font="Explora"] *{font-family:Explora,Georgia,serif!important;font-style:normal;font-weight:normal}
span[data-journal-drop-cap-font="Almendra Display"],span[data-journal-drop-cap-font="Almendra Display"] *{font-family:"Almendra Display",Georgia,serif!important;font-style:normal;font-weight:normal}
@media print{body{margin:0${note.pageSetup.isDefault ? '' : ';padding:0;max-width:none'}}}
</style></head><body${note.pageSetup.edges != null || note.pageSetup.binderGutter > 0 ? ' data-journal-custom-margins="true"' : ''}${note.pageSetup.hasHeaderOrFooter ? ' data-journal-header-footer="true"' : ''}>${journalTableLayoutHtml(normalizeJournalDropCaps(note.html))}
${responses.isEmpty ? '' : '<hr><h2>Sabbath School entries</h2>$responses'}
${sources.isEmpty ? '' : '<hr><h2>Sources and contexts</h2><ul>$sources</ul>'}
</body></html>''';
}

String journalExportName(String value, {required String fallback}) {
  final clean = String.fromCharCodes(
    value
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_')
        .trim()
        .runes
        .take(56),
  ).replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
  if (clean.isEmpty) return fallback;
  if (RegExp(
    r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)',
    caseSensitive: false,
  ).hasMatch(clean)) {
    return '_$clean';
  }
  return clean;
}

class JournalFolderExport {
  JournalFolderExport._(this.name, this._entries);

  final String name;
  // Relative paths use forward slashes for ZIP. A null value is a directory.
  final Map<String, String?> _entries;

  static Future<JournalFolderExport> prepare(
    JournalRepository repository, {
    int? folderId,
  }) async {
    final folders = await repository.folders();
    final notes = await repository.list();
    final byId = {for (final folder in folders) folder.id: folder};
    final entries = <String, String?>{};
    final name = journalExportName(
      byId[folderId]?.name ?? 'Journal',
      fallback: 'Journal',
    );

    Future<void> addFolder(int? id, String prefix) async {
      final used = <String>{};
      String uniqueName(String stem, [String extension = '']) {
        var name = '$stem$extension';
        for (var copy = 2; !used.add(name.toLowerCase()); copy++) {
          name = '$stem ($copy)$extension';
        }
        return name;
      }

      for (final folder in folders.where((folder) => folder.parentId == id)) {
        final stem = journalExportName(folder.name, fallback: 'Folder');
        final path = '$prefix${uniqueName(stem)}/';
        entries[path] = null;
        await addFolder(folder.id, path);
      }
      for (final note in notes.where((note) => note.folderId == id)) {
        final stem = journalExportName(note.title, fallback: 'Untitled note');
        entries['$prefix${uniqueName(stem, '.html')}'] = journalDocumentHtml(
          note,
          await repository.contexts(note.id),
          annotations: await repository.lessonAnnotations(note.id),
        );
      }
    }

    await addFolder(folderId, '');
    return JournalFolderExport._(name, entries);
  }

  List<int> toZip() {
    final archive = Archive()..addFile(ArchiveFile.directory('$name/'));
    for (final MapEntry(:key, :value) in _entries.entries) {
      archive.addFile(
        value == null
            ? ArchiveFile.directory('$name/$key')
            : ArchiveFile.string('$name/$key', value),
      );
    }
    return ZipEncoder().encode(archive);
  }

  Future<Directory> writeTo(Directory destination) async {
    final output = await destination.createTemp('$name ');
    try {
      for (final MapEntry(:key, :value) in _entries.entries) {
        final path = p.joinAll([output.path, ...key.split('/')]);
        if (value == null) {
          await Directory(path).create();
        } else {
          await File(path).writeAsString(value, flush: true);
        }
      }
      return output;
    } catch (_) {
      await output.delete(recursive: true);
      rethrow;
    }
  }
}

String journalExportFileName(String value, {required String extension}) {
  final base = value.trim().replaceFirst(
    RegExp(r'\.(docx|pdf|html?|rtf|txt)$', caseSensitive: false),
    '',
  );
  return '${journalExportName(base, fallback: 'Journal')}.$extension';
}
