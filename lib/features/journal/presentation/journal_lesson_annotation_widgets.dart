import 'package:flutter/material.dart';

import '../../../core/input/dictation_text_field.dart';

class JournalLessonAnswerField extends StatefulWidget {
  const JournalLessonAnswerField({
    super.key,
    required this.initialAnswer,
    required this.save,
  });

  final String initialAnswer;
  final Future<void> Function(String) save;

  @override
  State<JournalLessonAnswerField> createState() =>
      _JournalLessonAnswerFieldState();
}

class _JournalLessonAnswerFieldState extends State<JournalLessonAnswerField> {
  late final _controller = TextEditingController(text: widget.initialAnswer);
  late String _saved = widget.initialAnswer;
  bool _saving = false, _persisted = false;
  String? _error;

  Future<void> _save() async {
    final answer = _controller.text;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.save(answer);
      if (mounted) {
        setState(() {
          _saved = answer;
          _persisted = true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not save your answer.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DictationTextField(
          controller: _controller,
          dictationLabel: 'Dictate answer',
          minLines: 2,
          maxLines: 6,
          enabled: !_saving,
          decoration: InputDecoration(
            labelText: 'Your answer',
            errorText: _error,
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton(
              onPressed: _saving || _controller.text == _saved ? null : _save,
              child: const Text('Save answer'),
            ),
            if (_persisted && _controller.text == _saved)
              Semantics(liveRegion: true, child: const Text('Saved')),
          ],
        ),
      ],
    ),
  );
}

Future<String?> editJournalMarginNote(BuildContext context, String initial) {
  return showDialog<String>(
    context: context,
    builder: (context) => _MarginNoteDialog(initial: initial),
  );
}

class _MarginNoteDialog extends StatefulWidget {
  const _MarginNoteDialog({required this.initial});

  final String initial;

  @override
  State<_MarginNoteDialog> createState() => _MarginNoteDialogState();
}

class _MarginNoteDialogState extends State<_MarginNoteDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(
      widget.initial.isEmpty ? 'Add margin note' : 'Edit margin note',
    ),
    content: SizedBox(
      width: 420,
      child: DictationTextField(
        controller: _controller,
        dictationLabel: 'Dictate margin note',
        autofocus: true,
        minLines: 3,
        maxLines: 8,
        decoration: const InputDecoration(
          labelText: 'Margin note',
          border: OutlineInputBorder(),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _controller.text),
        child: const Text('Save note'),
      ),
    ],
  );
}
