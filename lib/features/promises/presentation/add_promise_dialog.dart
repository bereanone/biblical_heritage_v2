import 'package:flutter/material.dart';
import '../data/promises_repository.dart';

class AddPromiseDialog extends StatefulWidget {
  const AddPromiseDialog({
    super.key,
    required this.text,
    required this.reference,
    required this.lookupReference,
    this.repository,
    this.editEntry,
  });
  final PromiseEntry? editEntry;
  final String text;
  final String reference;
  final String lookupReference;
  final PromisesRepository? repository;
  @override
  State<AddPromiseDialog> createState() => _AddPromiseDialogState();
}

class _AddPromiseDialogState extends State<AddPromiseDialog> {
  late final _repository = widget.repository ?? PromisesRepository();
  List<String> _topics = [];
  String _category = '';
  String? _error;
  bool _saving = false;
  @override
  void initState() {
    super.initState();
    _category = widget.editEntry?.topic ?? '';
    _loadTopics();
  }

  Future<void> _loadTopics() async {
    try {
      final entries = await _repository.loadAll();
      if (mounted) {
        setState(
          () => _topics = entries.map((e) => e.topic).toSet().toList()..sort(),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Existing categories could not be loaded. You can still enter a category.',
        );
      }
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_category.trim().isEmpty) {
      setState(() => _error = 'Choose a category before saving.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (widget.editEntry != null) {
        await _repository.changePersonalCategory(
          widget.editEntry!.number,
          _category,
        );
      } else {
        await _repository.addPersonal(
          text: widget.text,
          reference: widget.reference,
          lookupReference: widget.lookupReference,
          category: _category,
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'The promise could not be saved. Please try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: Text(
        widget.editEntry == null ? 'Add to promise lists' : 'Change category',
      ),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.reference,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              SelectableText(widget.text),
              const SizedBox(height: 20),
              Autocomplete<String>(
                initialValue: TextEditingValue(text: _category),
                optionsBuilder: (value) => _topics.where(
                  (topic) =>
                      topic.toLowerCase().contains(value.text.toLowerCase()),
                ),
                onSelected: (value) => _category = value,
                fieldViewBuilder: (context, controller, focusNode, submitted) =>
                    TextField(
                      controller: controller,
                      focusNode: focusNode,
                      enabled: !_saving,
                      decoration: const InputDecoration(
                        labelText: 'Category',
                        helperText:
                            'Choose an existing category or type a new one',
                      ),
                      onChanged: (value) => _category = value,
                      onSubmitted: (_) => submitted(),
                    ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(
            _saving
                ? 'Saving…'
                : widget.editEntry == null
                ? 'Add promise'
                : 'Save category',
          ),
        ),
      ],
    ),
  );
}
