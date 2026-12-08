import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/webster_dictionary.dart';

Future<void> showWebsterDictionary(
  BuildContext context,
  String selection,
) async {
  final term = websterLookupTerm(selection);
  if (term == null) return;
  final copied = await showDialog<bool>(
    context: context,
    builder: (context) => _WebsterDictionaryDialog(term: term),
  );
  if (copied == true && context.mounted) {
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(const SnackBar(content: Text('Entry copied')));
  }
}

class _WebsterDictionaryDialog extends StatefulWidget {
  const _WebsterDictionaryDialog({required this.term});

  final String term;

  @override
  State<_WebsterDictionaryDialog> createState() =>
      _WebsterDictionaryDialogState();
}

class _WebsterDictionaryDialogState extends State<_WebsterDictionaryDialog> {
  late final _lookup = WebsterDictionary.instance.lookup(widget.term);
  String _copyLabel = 'Copy With Citation';

  Future<void> _copyWithCitation(WebsterDefinition entry) async {
    final citation =
        '— Noah Webster, An American Dictionary of the English '
        'Language (1828), “${entry.headword}.”';
    try {
      await Clipboard.setData(
        ClipboardData(text: '${entry.headword}\n\n${entry.text}\n\n$citation'),
      );
    } on PlatformException {
      if (mounted) setState(() => _copyLabel = 'Copy failed. Retry');
      return;
    }
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FutureBuilder<WebsterDefinition?>(
      future: _lookup,
      builder: (context, snapshot) {
        final entry = snapshot.data;
        return AlertDialog(
          title: const Text('Webster’s 1828'),
          scrollable: true,
          content: SizedBox(
            width: 520,
            child: snapshot.connectionState != ConnectionState.done
                ? const Center(child: CircularProgressIndicator())
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry?.headword ?? widget.term,
                        style: theme.textTheme.titleLarge,
                      ),
                      const SizedBox(height: 10),
                      if (snapshot.hasError)
                        const Text('The dictionary could not be opened.')
                      else if (entry == null)
                        const Text('No entry found in this edition.')
                      else ...[
                        if (entry.headword != widget.term)
                          Text(
                            'Selected word: ${widget.term}',
                            style: theme.textTheme.bodySmall,
                          ),
                        SelectableText(
                          entry.text,
                          style: theme.textTheme.bodyLarge,
                        ),
                      ],
                    ],
                  ),
          ),
          actions: [
            if (entry != null)
              OutlinedButton.icon(
                onPressed: () => _copyWithCitation(entry),
                icon: const Icon(Icons.copy, size: 18),
                label: Semantics(liveRegion: true, child: Text(_copyLabel)),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }
}
