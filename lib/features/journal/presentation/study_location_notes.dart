import 'package:flutter/material.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

import '../../../core/theme/app_settings_service.dart';
import '../../library/data/library_study_tags.dart';
import '../../reader/data/bible_markup_repository.dart';
import '../../reader/presentation/tag_detail_screen_launcher.dart';
import '../../reader/presentation/tag_quick_apply_helper.dart';
import '../data/journal_repository.dart';
import 'journal_screen.dart';

class StudyNoteEditorScope extends InheritedWidget {
  const StudyNoteEditorScope({
    super.key,
    required this.openNote,
    required super.child,
  });
  final Future<void> Function(JournalDocument) openNote;

  static Future<void> Function(JournalDocument)? editorOf(
    BuildContext context,
  ) => context.getInheritedWidgetOfExactType<StudyNoteEditorScope>()?.openNote;

  @override
  bool updateShouldNotify(StudyNoteEditorScope oldWidget) => false;
}

class StudyLocationMarker extends StatelessWidget {
  const StudyLocationMarker({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final touch =
        theme.platform == TargetPlatform.iOS ||
        theme.platform == TargetPlatform.android;
    return IconButton(
      tooltip: 'Study notes and tags',
      icon: const Icon(Icons.edit_note),
      iconSize: 18,
      color: theme.colorScheme.primary,
      constraints: BoxConstraints.tightFor(width: 44, height: touch ? 44 : 28),
      padding: EdgeInsets.zero,
      onPressed: onPressed,
    );
  }
}

Widget withStudyLocationMarker(Widget passage, VoidCallback? onPressed) =>
    onPressed == null
    ? passage
    : Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StudyLocationMarker(onPressed: onPressed),
          Expanded(child: passage),
        ],
      );

class LibraryStudyLocations extends ChangeNotifier {
  LibraryStudyLocations(this.itemId, this.relativePath) {
    JournalRepository.instance.studyLocationsChanged.addListener(reload);
  }

  final String itemId;
  final String relativePath;
  Set<String> _noteLocations = const {};
  LibraryStudyTags _tags = const LibraryStudyTags.empty();
  int _request = 0;

  List<String> tagsAt(Iterable<String> locations) =>
      {for (final key in locations) ..._tags.namesAt(key)}.toList()..sort();

  bool hasNotes(String location) => _noteLocations.contains(
    '${JournalContext.libraryPrefix(itemId)}$location',
  );

  Future<void> reload() async {
    final request = ++_request;
    final (notes, tags) = await (
      JournalRepository.instance
          .activeStudyLocations(JournalContext.libraryPrefix(itemId))
          .catchError((Object error) {
            debugPrint('Could not load eLibrary note markers: $error');
            return _noteLocations;
          }),
      loadLibraryStudyTags(itemId, relativePath: relativePath).catchError((
        Object error,
      ) {
        debugPrint('Could not load eLibrary tag markers: $error');
        return _tags;
      }),
    ).wait;
    if (request != _request) return;
    _noteLocations = notes;
    _tags = tags;
    notifyListeners();
  }

  @override
  void dispose() {
    _request++;
    JournalRepository.instance.studyLocationsChanged.removeListener(reload);
    super.dispose();
  }
}

Future<List<String>> _tagsAt(JournalContext location) async {
  final parts = location.key.split(':');
  if (parts.first == 'verse' && parts.length == 4) {
    final book = int.tryParse(parts[1]);
    final chapter = int.tryParse(parts[2]);
    final verse = int.tryParse(parts[3]);
    if (book != null && chapter != null && verse != null) {
      return BibleMarkupRepository().loadStudyTagsForVerse(
        book,
        chapter,
        verse,
      );
    }
  } else if (parts.first == 'elibrary' && parts.length >= 3) {
    final tags = await loadLibraryStudyTags(Uri.decodeComponent(parts[1]));
    return tags.namesAt(parts.skip(2).join(':')).toSet().toList()..sort();
  }
  return const [];
}

Future<void> showStudyLocationNotes(
  BuildContext context,
  JournalContext location, {
  List<String>? tags,
  Future<List<String>> Function()? reloadTags,
  Future<void> Function(JournalDocument)? onEdit,
}) async {
  final open = onEdit ?? StudyNoteEditorScope.editorOf(context);
  final readTags = reloadTags ?? () => _tagsAt(location);
  try {
    final repository = JournalRepository.instance;
    final documentsFuture = repository.list(contextKey: location.key);
    final tagsFuture = tags == null ? readTags() : Future.value(tags);
    final (documents, names) = await (documentsFuture, tagsFuture).wait;
    if (!context.mounted) return;
    final edit = await showDialog<JournalDocument>(
      context: context,
      builder: (_) => _StudyLocationDialog(
        label: location.label,
        documents: documents,
        tags: names,
        readTags: readTags,
      ),
    );
    if (edit == null || !context.mounted) return;
    if (open != null) {
      await open(edit);
    } else {
      await JournalScreen.openStudyNote(context, edit.id);
    }
  } catch (_) {
    if (context.mounted) {
      _showStudyNoteError(context, 'Could not open notes and tags.');
    }
  }
}

class _StudyLocationDialog extends StatefulWidget {
  const _StudyLocationDialog({
    required this.label,
    required this.documents,
    required this.tags,
    required this.readTags,
  });

  final String label;
  final List<JournalDocument> documents;
  final List<String> tags;
  final Future<List<String>> Function() readTags;

  @override
  State<_StudyLocationDialog> createState() => _StudyLocationDialogState();
}

class _StudyLocationDialogState extends State<_StudyLocationDialog> {
  late List<String> _tags = widget.tags;
  bool _openingTag = false;
  String? _tagError;

  Future<void> _openTag(String name) async {
    if (_openingTag) return;
    setState(() {
      _openingTag = true;
      _tagError = null;
    });
    final repository = HashTagRepository();
    final tag = repository.normalizeTagName(name);
    try {
      final (category, fontScale) = await (
        repository.loadTagCategory(tag),
        AppSettingsService.instance.loadViewerFontScale(),
      ).wait;
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      await showHashTagDetailPopup(
        context,
        repository: repository,
        tag: tag,
        category: category,
        fontScale: fontScale,
        returnLabel: 'Back to notes and tags',
      );
      if (!mounted) return;
      final updated = await widget.readTags();
      if (mounted) setState(() => _tags = updated);
    } catch (_) {
      if (mounted) {
        setState(() => _tagError = 'Could not load the tag details.');
      }
    } finally {
      if (mounted) setState(() => _openingTag = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final headingStyle = Theme.of(context).textTheme.titleMedium;
    return AlertDialog(
      scrollable: true,
      title: Text(widget.label),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.documents.isEmpty && _tags.isEmpty)
              const Text('No saved notes or tags here.'),
            if (widget.documents.isNotEmpty) ...[
              Text('Study notes', style: headingStyle),
              for (final note in widget.documents)
                _StudyNotePreview(
                  document: note,
                  onEdit: () => Navigator.pop(context, note),
                ),
            ],
            if (_tags.isNotEmpty) ...[
              Text('# Tags', style: headingStyle),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final tag in _tags)
                    ActionChip(
                      label: Text('#$tag'),
                      onPressed: _openingTag ? null : () => _openTag(tag),
                    ),
                ],
              ),
            ],
            if (_tagError case final message?) Text(message),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

Future<void> addStudyLocationNote(
  BuildContext context,
  List<JournalContext> locations,
  String title, {
  Future<void> Function(JournalDocument)? onEdit,
}) async {
  if (locations.isEmpty) return;
  final open = onEdit ?? StudyNoteEditorScope.editorOf(context);
  try {
    final repository = JournalRepository.instance;
    JournalDocument? existing;
    if (locations.length == 1) {
      existing = (await repository.list(
        contextKey: locations.single.key,
      )).firstOrNull;
    }
    final note =
        existing ?? await repository.create(title: title, links: locations);
    if (!context.mounted) return;
    if (open != null) {
      await open(note);
    } else {
      await JournalScreen.openStudyNote(context, note.id);
    }
  } catch (_) {
    if (context.mounted) {
      _showStudyNoteError(context, 'Could not open the study note.');
    }
  }
}

void _showStudyNoteError(BuildContext context, String message) =>
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));

class _StudyNotePreview extends StatelessWidget {
  const _StudyNotePreview({required this.document, required this.onEdit});

  final JournalDocument document;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final fragment = html.parseFragment(document.html);
    for (final block in fragment.querySelectorAll(
      'p, div, h1, h2, h3, li, br',
    )) {
      block.append(dom.Text('\n'));
    }
    final text = fragment.nodes.map((node) => node.text ?? '').join().trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(document.title, style: Theme.of(context).textTheme.titleSmall),
          if (text.isNotEmpty) SelectableText(text),
          TextButton(onPressed: onEdit, child: const Text('Edit in Journal')),
        ],
      ),
    );
  }
}
