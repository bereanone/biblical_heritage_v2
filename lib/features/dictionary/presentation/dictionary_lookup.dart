import 'package:flutter/material.dart';

import '../../../core/database/study_bible_database.dart';
import '../../reader/presentation/bible_explorer_screen.dart';
import '../../reader/presentation/bible_visible_location_controller.dart';
import '../../reader/presentation/viewer_strongs_launcher.dart';
import '../../reader/presentation/viewer_strongs_repository.dart';
import '../data/webster_dictionary.dart';
import 'webster_dictionary_dialog.dart';

enum _DictionarySource { webster, strongs }

typedef _LookupResult = ({String key, String label, String? meaning});

class DictionaryLookupPanel extends StatefulWidget {
  const DictionaryLookupPanel({super.key});

  @override
  State<DictionaryLookupPanel> createState() => _DictionaryLookupPanelState();
}

class _DictionaryLookupPanelState extends State<DictionaryLookupPanel> {
  static final _prefixedNumber = RegExp(r'^\s*([GHgh])\s*(\d+)\s*$');
  static const _strongs = ViewerStrongsRepository();
  final _english = TextEditingController();
  final _number = TextEditingController();
  final _lookupFocus = FocusNode();
  var _source = _DictionarySource.webster;
  var _language = 'G';
  Future<List<_LookupResult>>? _results;

  bool get _isWebster => _source == _DictionarySource.webster;
  TextEditingController get _query => _isWebster ? _english : _number;

  @override
  void dispose() {
    _english.dispose();
    _number.dispose();
    _lookupFocus.dispose();
    super.dispose();
  }

  void _refresh() {
    final query = _query.text.trim();
    final request = query.isEmpty ? null : _search(query);
    setState(() {
      _results = request;
    });
  }

  void _selectSource(_DictionarySource source) {
    if (source == _source) return;
    final wasEditing = _lookupFocus.hasFocus;
    if (wasEditing) _lookupFocus.unfocus();

    _source = source;
    _refresh();
    if (wasEditing) {
      // Attach the new field before asking Android to open its keyboard.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _source == source) _lookupFocus.requestFocus();
      });
    }
  }

  Future<List<_LookupResult>> _search(String query) async {
    if (_isWebster) {
      final words = await WebsterDictionary.instance.searchHeadwords(query);
      return [
        for (final word in words) (key: word, label: word, meaning: null),
      ];
    }
    final entries = await _strongs.searchNumbers(
      language: _language,
      digits: query,
    );
    return [
      for (final entry in entries)
        (
          key: entry.strongsId,
          label:
              '${entry.strongsId[0]}${int.parse(entry.strongsId.substring(1))}  ${entry.lemma}',
          meaning: entry.shortDefinition,
        ),
    ];
  }

  void _queryChanged(String input) {
    final prefixed = _isWebster ? null : _prefixedNumber.firstMatch(input);
    if (prefixed != null) {
      _language = prefixed[1]!.toUpperCase();
      final digits = prefixed[2]!;
      _number.value = TextEditingValue(
        text: digits,
        selection: TextSelection.collapsed(offset: digits.length),
      );
    }
    _refresh();
  }

  Future<void> _openEntry(String key) async {
    FocusScope.of(context).unfocus();
    if (_isWebster) {
      await showWebsterDictionary(context, key);
    } else {
      await showViewerStrongsPageOne(
        context,
        strongsId: key,
        onSelectBlockId: _openVerse,
        onSelectCitation: (id, _) => _openVerse(id),
      );
    }
  }

  Future<void> _openVerse(int blockId) async {
    final verse = await StudyBibleDatabase.instance.loadReferenceForBlockId(
      blockId,
    );
    if (!mounted || verse == null) return;
    await BibleExplorerScreen.openCitedVerse(
      context,
      BibleVisibleLocation(
        blockId: blockId,
        bookNumber: verse.bookNumber,
        chapter: verse.chapter,
        verse: verse.verse,
      ),
      returnLabel: 'Back to Dictionary',
    );
  }

  Future<void> _submit() async {
    final request = _results;
    if (request == null) return;
    final List<_LookupResult> results;
    try {
      results = await request;
    } catch (_) {
      return; // The results area displays the load error.
    }
    if (!mounted || _results != request) return;
    final exact = _isWebster
        ? websterLookupTerm(_query.text)
        : normalizeStrongsCanonical('$_language${_query.text}');
    final match = results.where((result) => result.key == exact).firstOrNull;
    if (match != null || results.length == 1) {
      await _openEntry((match ?? results.single).key);
    }
  }

  Widget _queryField() => TextField(
    key: ValueKey(_source),
    controller: _query,
    focusNode: _lookupFocus,
    keyboardType: _isWebster ? TextInputType.text : TextInputType.number,
    textInputAction: TextInputAction.search,
    autocorrect: false,
    enableSuggestions: false,
    onChanged: _queryChanged,
    onSubmitted: (_) => _submit(),
    decoration: InputDecoration(
      labelText: _isWebster ? 'English word' : 'Strong’s number',
      prefixIcon: const Icon(Icons.search),
      suffixIcon: _query.text.isEmpty
          ? null
          : IconButton(
              tooltip: 'Clear lookup',
              onPressed: () {
                _query.clear();
                _refresh();
              },
              icon: const Icon(Icons.clear),
            ),
      border: const OutlineInputBorder(),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final selectedLabelStyle = theme.chipTheme.labelStyle?.copyWith(
      color: colors.onPrimary,
    );
    final filters = Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            children: [
              for (final source in _DictionarySource.values)
                ChoiceChip(
                  label: Text(
                    source == _DictionarySource.webster
                        ? 'Webster’s 1828'
                        : 'Strong’s',
                  ),
                  selected: source == _source,
                  selectedColor: colors.primary,
                  checkmarkColor: colors.onPrimary,
                  labelStyle: source == _source ? selectedLabelStyle : null,
                  onSelected: (selected) {
                    if (!selected) return;
                    _selectSource(source);
                  },
                ),
            ],
          ),
          if (!_isWebster)
            Wrap(
              spacing: 8,
              children: [
                for (final (language, label) in [
                  ('G', 'G · Greek'),
                  ('H', 'H · Hebrew'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: _language == language,
                    selectedColor: colors.primary,
                    checkmarkColor: colors.onPrimary,
                    labelStyle: _language == language
                        ? selectedLabelStyle
                        : null,
                    onSelected: (selected) {
                      if (!selected) return;
                      _language = language;
                      _refresh();
                    },
                  ),
              ],
            ),
          const SizedBox(height: 8),
          _queryField(),
        ],
      ),
    );
    return FutureBuilder<List<_LookupResult>>(
      future: _results,
      builder: (context, snapshot) {
        final results = snapshot.data;
        return ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            filters,
            if (_results != null)
              if (snapshot.connectionState != ConnectionState.done)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (results == null || results.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    snapshot.hasError
                        ? 'Could not load dictionary entries.'
                        : 'No matching entries.',
                    style: theme.textTheme.bodyMedium,
                  ),
                )
              else
                for (final result in results)
                  ListTile(
                    title: Text(result.label),
                    subtitle: result.meaning?.isNotEmpty == true
                        ? Text(
                            result.meaning!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          )
                        : null,
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openEntry(result.key),
                  ),
          ],
        );
      },
    );
  }
}
