import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/bootstrap/library_root_service.dart';
import '../../reader/presentation/tag_quick_apply_helper.dart';
import 'journal_image.dart';
import 'journal_tag_list.dart';
import 'journal_text_file.dart';

/// Moves content between Journal documents (including Word and PDF text
/// brought into the Journal) and #tag lists, pictures included.
///
/// A tag list inserted into a page arrives with each picture as an
/// `<img data-tag-media="…">` naming its file; [journalEmbedTagPictures]
/// embeds those pictures in the page, so they are saved with the document
/// and appear in Word, PDF and the other formats it is saved as.
/// [journalSendToTag] does the reverse: it adds a note to a #tag list with
/// the page's text and its pictures attached.

/// The most picture data embedded from one tag list, so the page stays
/// under the editor's storage limit.
const _maxEmbeddedBytes = 4 * 1024 * 1024;
const _maxPictureFileBytes = 40 * 1024 * 1024;

/// Replaces each tag picture with the picture itself. A picture that cannot
/// be read, or that would make the page too large, stays as its
/// "[Image: …]" line so nothing disappears without notice.
Future<({String html, int embedded, int missing})> journalEmbedTagPictures(
  String html,
) async {
  if (!html.contains('data-tag-media')) {
    return (html: html, embedded: 0, missing: 0);
  }
  final fragment = html_parser.parseFragment(html);
  var total = 0, embedded = 0, missing = 0;
  for (final image in fragment.querySelectorAll('img[data-tag-media]')) {
    final path = image.attributes['data-tag-media'] ?? '';
    final label = image.attributes['alt'] ?? 'image';
    Map<String, Object>? prepared;
    try {
      final file = File(path);
      if (await file.exists() && await file.length() <= _maxPictureFileBytes) {
        final bytes = await file.readAsBytes();
        prepared = await Isolate.run(() => prepareJournalImage(bytes));
      }
    } catch (_) {
      prepared = null;
    }
    final source = prepared?['src'] as String?;
    if (source == null || total + source.length > _maxEmbeddedBytes) {
      missing++;
      image.replaceWith(
        dom.Text(
          source == null
              ? '[Image: $label]'
              : '[Image: $label — not included; the page is full]',
        ),
      );
      continue;
    }
    total += source.length;
    embedded++;
    image.replaceWith(
      dom.Element.tag('img')
        ..attributes['src'] = source
        ..attributes['alt'] = label
        ..attributes['width'] = '${prepared!['width']}',
    );
  }
  return (html: fragment.outerHtml, embedded: embedded, missing: missing);
}

/// The folder #tag pictures are kept in, as the tag screens use it.
Future<String> journalTagMediaRoot() async {
  final libraryRoot = await LibraryRootService.instance.libraryRootPath();
  if (libraryRoot != null && libraryRoot.trim().isNotEmpty) return libraryRoot;
  final support = await getApplicationSupportDirectory();
  final fallback = p.join(support.path, 'studybible_media');
  await Directory(p.join(fallback, 'Media')).create(recursive: true);
  return fallback;
}

/// A picture taken from a page, ready to attach to a tag note.
typedef JournalTagPicture = ({Uint8List bytes, String mimeType});

/// A picture embedded in a page (a `data:` image), ready to attach to a tag
/// entry; null for anything else.
JournalTagPicture? journalTagPicture(String source) {
  final match = RegExp(
    r'^data:(image/(?:png|jpe?g|gif|webp));base64,(.+)$',
    dotAll: true,
  ).firstMatch(source);
  if (match == null) return null;
  try {
    return (
      bytes: base64Decode(match.group(2)!.replaceAll(RegExp(r'\s'), '')),
      mimeType: match.group(1) == 'image/jpg' ? 'image/jpeg' : match.group(1)!,
    );
  } on FormatException {
    return null; // A damaged picture is left out; the text is still sent.
  }
}

/// The text and embedded pictures of page HTML.
({String text, List<JournalTagPicture> pictures}) journalTagContent(
  String html,
) {
  final document = html_parser.parse(html);
  return (
    text: journalPlainTextFile(html),
    pictures: [
      for (final image in document.querySelectorAll('img'))
        ?journalTagPicture(image.attributes['src'] ?? ''),
    ],
  );
}

/// Saves [pictures] in the tag picture folder and attaches them to
/// [entryId], in order. Returns the files written, so a failed send can
/// remove them.
Future<List<File>> journalAttachTagPictures({
  required HashTagRepository repository,
  required int entryId,
  required List<JournalTagPicture> pictures,
  required String root,
}) async {
  final created = <File>[];
  if (pictures.isEmpty) return created;
  final folder = Directory(p.join(root, 'Media', 'tag_content'));
  await folder.create(recursive: true);
  try {
    await _attach(repository, entryId, pictures, root, folder, created);
  } catch (_) {
    journalRemoveFiles(created);
    rethrow;
  }
  return created;
}

Future<void> _attach(
  HashTagRepository repository,
  int entryId,
  List<JournalTagPicture> pictures,
  String root,
  Directory folder,
  List<File> created,
) async {
  for (var index = 0; index < pictures.length; index++) {
    final picture = pictures[index];
    final hash = sha256.convert(picture.bytes).toString();
    final extension = switch (picture.mimeType) {
      'image/jpeg' => '.jpg',
      'image/gif' => '.gif',
      'image/webp' => '.webp',
      _ => '.png',
    };
    final file = File(
      p.join(
        folder.path,
        'content_${DateTime.now().millisecondsSinceEpoch}_${entryId}_$index'
        '_${hash.substring(0, 16)}$extension',
      ),
    );
    await file.writeAsBytes(picture.bytes, flush: true);
    created.add(file);
    await repository.addMediaAttachment(
      entryId: entryId,
      relativePath: p.relative(file.path, from: root),
      mimeType: picture.mimeType,
      fileSize: picture.bytes.length,
      fileHash: hash,
      sortOrder: index,
    );
  }
}

/// Removes files written for a send that did not finish.
void journalRemoveFiles(Iterable<File> files) {
  for (final file in files) {
    try {
      if (file.existsSync()) file.deleteSync();
    } catch (_) {
      // Best-effort cleanup.
    }
  }
}

/// Adds [html] to [tag] as one entry named [title], with its pictures.
/// Returns the new entry's id and how many pictures were attached.
Future<({int entryId, int pictures})> journalSendToTag({
  required HashTagRepository repository,
  required String tag,
  required String html,
  String? title,
  String? mediaRoot,
}) async {
  final content = journalTagContent(html);
  final text = content.text.trim();
  if (text.isEmpty && content.pictures.isEmpty) {
    throw const FormatException('There is nothing to send.');
  }
  if (text.length > journalTagEntryMaxCharacters) {
    throw FormatException(
      'This is ${text.length} characters; a #tag entry holds up to '
      '$journalTagEntryMaxCharacters. Select less, or send the page as a '
      'list of entries.',
    );
  }
  if (content.pictures.length > journalTagEntryMaxPictures) {
    throw FormatException(
      'This has ${content.pictures.length} pictures; a #tag entry holds up '
      'to $journalTagEntryMaxPictures.',
    );
  }
  final name = (title ?? '').trim();
  final entryId = await repository.insertNoteItem(
    tag: tag,
    noteText: text,
    noteFormatJson: name.isEmpty || name.length > journalTagEntryMaxTitle
        ? null
        : buildBibleItemOverlayJson(userTitle: name),
    allowBlank: content.pictures.isNotEmpty,
  );
  if (entryId <= 0) throw StateError('The tag note could not be added.');
  final created = <File>[];
  try {
    created.addAll(
      await journalAttachTagPictures(
        repository: repository,
        entryId: entryId,
        pictures: content.pictures,
        root: mediaRoot ?? await journalTagMediaRoot(),
      ),
    );
  } catch (_) {
    journalRemoveFiles(created);
    await repository.hardDeleteInsertedEntryForRollback(entryId);
    rethrow;
  }
  return (entryId: entryId, pictures: content.pictures.length);
}
