import 'dart:convert';

import 'package:flutter/material.dart';
import 'journal_webview.dart';

import '../../reader/presentation/tag_quick_apply_helper.dart';
import '../data/journal_tag_bridge.dart';
import '../data/journal_tag_list.dart';

/// "Send to #tag": adds a selection from a Journal document or a PDF to a
/// #tag list, as a note with its text and pictures. Used by the Journal and
/// by the PDF viewer.
Future<bool> sendToJournalTag(
  BuildContext context, {
  required String html,
  String? title,
  String what = 'the selection',
  String? tag,
}) async {
  final repository = HashTagRepository();
  tag ??= await showDialog<String>(
    context: context,
    builder: (_) => _SendToTagDialog(repository: repository, what: what),
  );
  if (tag == null || !context.mounted) return false;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final sent = await journalSendToTag(
      repository: repository,
      tag: tag,
      html: html,
      title: title,
    );
    final pictures = switch (sent.pictures) {
      0 => '',
      1 => ' with 1 picture',
      final count => ' with $count pictures',
    };
    messenger?.showSnackBar(
      SnackBar(content: Text('Added to ${_label(tag)}$pictures.')),
    );
    return true;
  } on FormatException catch (error) {
    messenger?.showSnackBar(SnackBar(content: Text(error.message)));
  } catch (_) {
    messenger?.showSnackBar(
      SnackBar(content: Text('Could not add it to ${_label(tag)}.')),
    );
  }
  return false;
}

/// The writing page's selected content (pictures included), or null when
/// nothing is selected.
Future<String?> journalSelectedHtml(WebViewController? editor) async {
  if (editor == null) return null;
  try {
    final raw = await editor.runJavaScriptReturningResult(
      'JSON.stringify(window.journalSelectionForTag())',
    );
    var value = jsonDecode(raw.toString());
    // Some platforms return the JSON text itself as a string.
    if (value is String && value.startsWith('"')) value = jsonDecode(value);
    if (value is String && value.trim().isNotEmpty && value != 'null') {
      final decoded = value.startsWith('<') ? value : jsonDecode(value);
      return decoded is String && decoded.trim().isNotEmpty ? decoded : null;
    }
  } catch (_) {
    // No selection could be read; the caller sends the whole document.
  }
  return null;
}

/// Embeds the pictures of a tag list about to be inserted into a page,
/// and says if any could not be included.
Future<String> journalTagListWithPictures(
  BuildContext context,
  String html,
) async {
  final embedded = await journalEmbedTagPictures(html);
  // Each arriving entry is fingerprinted, so it can be kept as it was if it
  // is sent back unchanged.
  final result = (
    html: embedded.html.contains('data-tag-entry')
        ? journalReadTagList(embedded.html).stamped()
        : embedded.html,
    missing: embedded.missing,
  );
  if (result.missing > 0 && context.mounted) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          result.missing == 1
              ? '1 picture could not be included and is marked [Image].'
              : '${result.missing} pictures could not be included and are '
                    'marked [Image].',
        ),
      ),
    );
  }
  return result.html;
}

String _label(String tag) => tag.startsWith('#') ? tag : '#$tag';

class _SendToTagDialog extends StatefulWidget {
  const _SendToTagDialog({required this.repository, required this.what});

  final HashTagRepository repository;
  final String what;

  @override
  State<_SendToTagDialog> createState() => _SendToTagDialogState();
}

class _SendToTagDialogState extends State<_SendToTagDialog> {
  late final Future<List<HashTagSummary>> _tags = widget.repository
      .loadSummaries();
  final _name = TextEditingController();
  String _filter = '';

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _useTyped() {
    final tag = widget.repository.normalizeTagName(_name.text);
    if (tag.isNotEmpty) Navigator.pop(context, tag);
  }

  /// The tags matching what is typed, with "New list" when none is it.
  Widget _tagList(AsyncSnapshot<List<HashTagSummary>> snapshot) {
    if (snapshot.connectionState != ConnectionState.done) {
      return const Center(child: CircularProgressIndicator());
    }
    final tags = (snapshot.data ?? const <HashTagSummary>[])
        .where(
          (tag) =>
              _filter.isEmpty ||
              tag.displayLabel.toLowerCase().contains(_filter),
        )
        .toList();
    final typed = widget.repository.normalizeTagName(_filter).toLowerCase();
    return ListView(
      children: [
        if (_filter.isNotEmpty &&
            !tags.any((tag) => tag.tag.toLowerCase() == typed))
          ListTile(
            leading: const Icon(Icons.add),
            title: Text('New list ${_label(_name.text.trim())}'),
            onTap: _useTyped,
          ),
        for (final tag in tags)
          ListTile(
            leading: const Icon(Icons.tag),
            title: Text(tag.displayLabel),
            subtitle: Text(
              '${tag.count} ${tag.count == 1 ? 'entry' : 'entries'}',
            ),
            onTap: () => Navigator.pop(context, tag.tag),
          ),
        if (tags.isEmpty && _filter.isEmpty)
          const ListTile(title: Text('No #tag lists yet.')),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final phone = MediaQuery.sizeOf(context).width < 600;
    return AlertDialog(
      title: const Text('Send to #tag'),
      content: SizedBox(
        width: 440,
        height: phone ? 380 : 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Adds ${widget.what} to a #tag list as a note, with its '
              'pictures.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              autofocus: !phone,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: 'Find or name a tag',
                hintText: 'Type a new tag name to start a list',
                prefixText: '#',
              ),
              onChanged: (value) =>
                  setState(() => _filter = value.trim().toLowerCase()),
              onSubmitted: (_) => _useTyped(),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: FutureBuilder<List<HashTagSummary>>(
                future: _tags,
                builder: (context, snapshot) => _tagList(snapshot),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}
