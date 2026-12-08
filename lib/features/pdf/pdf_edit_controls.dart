import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';
import 'pdf_object_edit.dart';
export 'pdf_object_keyboard_scope.dart';
export 'pdf_object_edit_overlay.dart';

class PdfEditToolbar extends StatelessWidget {
  const PdfEditToolbar({
    super.key,
    required this.busy,
    required this.canUndo,
    required this.canRedo,
    required this.onUndo,
    required this.onRedo,
    required this.onAddText,
    required this.onAddImage,
    required this.onText,
    required this.onGeometry,
    required this.onDelete,
    required this.onReplaceImage,
    this.selected,
    this.textSelected = false,
    this.instruction,
  });
  final bool busy, canUndo, canRedo, textSelected;
  final VoidCallback onUndo,
      onRedo,
      onAddText,
      onAddImage,
      onText,
      onGeometry,
      onDelete,
      onReplaceImage;
  final PdfEditableObject? selected;
  final String? instruction;
  Widget _deleteButton() => TextButton.icon(
    onPressed: busy || (selected == null && !textSelected) ? null : onDelete,
    icon: const Icon(Icons.delete_outline, size: 20),
    label: Text(textSelected ? 'Delete text' : 'Delete'),
  );

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surface,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Undo PDF edit',
                  onPressed: busy || !canUndo ? null : onUndo,
                  icon: const Icon(Icons.undo, size: 20),
                ),
                IconButton(
                  tooltip: 'Redo PDF edit',
                  onPressed: busy || !canRedo ? null : onRedo,
                  icon: const Icon(Icons.redo, size: 20),
                ),
                TextButton.icon(
                  onPressed: busy ? null : onAddText,
                  icon: const Icon(Icons.text_fields, size: 18),
                  label: const Text('Add text'),
                ),
                TextButton.icon(
                  onPressed: busy ? null : onAddImage,
                  icon: const Icon(
                    Icons.add_photo_alternate_outlined,
                    size: 18,
                  ),
                  label: const Text('Add image'),
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: busy || selected?.kind != PdfObjectKind.text
                      ? null
                      : onText,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Edit text'),
                ),
                TextButton(
                  onPressed: busy || selected == null ? null : onGeometry,
                  child: const Text('Position & size'),
                ),
                TextButton(
                  onPressed: busy || selected?.kind != PdfObjectKind.image
                      ? null
                      : onReplaceImage,
                  child: const Text('Replace image'),
                ),
                _deleteButton(),
              ],
            ),
          ),
        ),
        if (instruction != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 12, 7),
            child: Text(
              instruction!,
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    ),
  );
}

class PdfEditObjectsPanel extends StatelessWidget {
  const PdfEditObjectsPanel({
    super.key,
    required this.objects,
    required this.page,
    required this.navigation,
    required this.onSelected,
    this.selected,
    this.loading = false,
  });
  final List<PdfEditableObject> objects;
  final PdfEditableObject? selected;
  final int page;
  final bool loading;
  final Widget navigation;
  final ValueChanged<PdfEditableObject> onSelected;
  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Column(
      children: [
        const TabBar(
          labelStyle: TextStyle(fontSize: 12),
          tabs: [
            Tab(text: 'Objects'),
            Tab(text: 'Navigation'),
          ],
        ),
        Expanded(
          child: TabBarView(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      'PAGE $page · ${objects.length} OBJECTS',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        letterSpacing: .6,
                      ),
                    ),
                  ),
                  Expanded(
                    child: loading
                        ? const Center(child: CircularProgressIndicator())
                        : objects.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'No separate text or image objects were found on this page. You can still add new text or an image.',
                            ),
                          )
                        : ListView.builder(
                            itemCount: objects.length,
                            itemBuilder: (context, index) {
                              final object = objects[index];
                              return ListTile(
                                dense: true,
                                selected: selected?.index == object.index,
                                selectedTileColor: Theme.of(
                                  context,
                                ).colorScheme.primaryContainer,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 3,
                                ),
                                leading: Icon(switch (object.kind) {
                                  PdfObjectKind.text => Icons.text_fields,
                                  PdfObjectKind.image => Icons.image_outlined,
                                  PdfObjectKind.group => Icons.layers_outlined,
                                }, size: 17),
                                title: Text(
                                  object.label,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12),
                                ),
                                subtitle: object.kind == PdfObjectKind.text
                                    ? Text(
                                        '${object.font.replaceFirst(RegExp(r"^[A-Z]{6}\+"), "")} · ${object.fontSize.toStringAsFixed(1)} pt',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 10),
                                      )
                                    : null,
                                onTap: () => onSelected(object),
                              );
                            },
                          ),
                  ),
                ],
              ),
              navigation,
            ],
          ),
        ),
      ],
    ),
  );
}

Future<PdfTextEdit?> showPdfTextEditor(
  BuildContext context, {
  PdfEditableObject? object,
}) => showDialog<PdfTextEdit>(
  context: context,
  builder: (_) => _PdfTextDialog(object: object),
);

class _PdfTextDialog extends StatefulWidget {
  const _PdfTextDialog({this.object});
  final PdfEditableObject? object;
  @override
  State<_PdfTextDialog> createState() => _PdfTextDialogState();
}

class _PdfTextDialogState extends State<_PdfTextDialog> {
  late final _text = TextEditingController(text: widget.object?.text ?? '');
  late final _size = TextEditingController(
    text: (widget.object?.fontSize ?? 14).toStringAsFixed(1),
  );
  late String _font = widget.object == null ? 'Arial' : 'Original font';
  late int _color = widget.object?.color ?? 0xff000000;
  bool _bold = false, _italic = false;
  String? _error;
  @override
  void dispose() {
    _text.dispose();
    _size.dispose();
    super.dispose();
  }

  void _apply() {
    if (widget.object != null && _text.text.trim().isEmpty) {
      _deleteLine();
      return;
    }
    final size = double.tryParse(_size.text);
    if (_text.text.trim().isEmpty ||
        size == null ||
        !size.isFinite ||
        size < 1 ||
        size > 500) {
      setState(() => _error = 'Enter text and a size from 1 to 500 points.');
      return;
    }
    Navigator.pop(
      context,
      PdfTextEdit(
        text: _text.text,
        font: _font,
        size: size,
        bold: _bold,
        italic: _italic,
        color: _color,
      ),
    );
  }

  void _deleteLine() => Navigator.pop(context, const PdfTextEdit(text: ''));

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.object == null ? 'Add PDF text' : 'Edit PDF text'),
    content: SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _text,
              autofocus: true,
              minLines: widget.object == null ? 3 : 1,
              maxLines: widget.object == null ? 6 : 1,
              decoration: InputDecoration(
                labelText: 'Text',
                helperText: widget.object == null
                    ? 'Click a page after applying to place the text.'
                    : 'Edit or delete characters here. Clearing the text removes this PDF line.',
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _font,
                    decoration: const InputDecoration(labelText: 'Font'),
                    items: [
                      if (widget.object != null)
                        const DropdownMenuItem(
                          value: 'Original font',
                          child: Text('Original font'),
                        ),
                      for (final font in [
                        'Arial',
                        'Georgia',
                        'Times New Roman',
                        'Courier New',
                      ])
                        DropdownMenuItem(value: font, child: Text(font)),
                    ],
                    onChanged: (value) => setState(() => _font = value!),
                  ),
                ),
                const SizedBox(width: 16),
                SizedBox(
                  width: 92,
                  child: TextField(
                    controller: _size,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Size (pt)'),
                  ),
                ),
              ],
            ),
            if (widget.object != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Embedded font: ${widget.object!.font}',
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            Row(
              children: [
                Checkbox(
                  value: _bold,
                  onChanged: _font == 'Original font'
                      ? null
                      : (value) => setState(() => _bold = value!),
                ),
                const Text('Bold'),
                Checkbox(
                  value: _italic,
                  onChanged: _font == 'Original font'
                      ? null
                      : (value) => setState(() => _italic = value!),
                ),
                const Text('Italic'),
              ],
            ),
            DropdownButtonFormField<int>(
              initialValue: _color,
              decoration: const InputDecoration(labelText: 'Text color'),
              items: [
                if (!const [
                  0xff000000,
                  0xffffffff,
                  0xffc62828,
                  0xff1565c0,
                  0xff2e7d32,
                  0xffb8860b,
                ].contains(_color))
                  DropdownMenuItem(
                    value: _color,
                    child: const Text('Current color'),
                  ),
                for (final pair in [
                  (0xff000000, 'Black'),
                  (0xffffffff, 'White'),
                  (0xffc62828, 'Red'),
                  (0xff1565c0, 'Blue'),
                  (0xff2e7d32, 'Green'),
                  (0xffb8860b, 'Gold'),
                ])
                  DropdownMenuItem(
                    value: pair.$1,
                    child: Row(
                      children: [
                        Container(width: 14, height: 14, color: Color(pair.$1)),
                        const SizedBox(width: 8),
                        Text(pair.$2),
                      ],
                    ),
                  ),
              ],
              onChanged: (value) => setState(() => _color = value!),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      if (widget.object != null)
        TextButton.icon(
          onPressed: _deleteLine,
          icon: const Icon(Icons.delete_outline),
          label: const Text('Delete line'),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _apply, child: const Text('Apply')),
    ],
  );
}

Future<PdfRect?> showPdfObjectGeometry(
  BuildContext context,
  PdfEditableObject object,
  PdfPage page,
) => showDialog<PdfRect>(
  context: context,
  builder: (_) => _PdfGeometryDialog(object: object, page: page),
);

class _PdfGeometryDialog extends StatefulWidget {
  const _PdfGeometryDialog({required this.object, required this.page});
  final PdfEditableObject object;
  final PdfPage page;
  @override
  State<_PdfGeometryDialog> createState() => _PdfGeometryDialogState();
}

class _PdfGeometryDialogState extends State<_PdfGeometryDialog> {
  late final _rect = widget.object.bounds.toRect(page: widget.page);
  late final _fields = [
    for (final value in [_rect.left, _rect.top, _rect.width, _rect.height])
      TextEditingController(text: value.toStringAsFixed(2)),
  ];
  String? _error;
  @override
  void dispose() {
    for (final field in _fields) {
      field.dispose();
    }
    super.dispose();
  }

  void _apply() {
    final values = _fields.map((f) => double.tryParse(f.text)).toList();
    if (values.any((v) => v == null || !v.isFinite) ||
        values[2]! <= 0 ||
        values[3]! <= 0) {
      setState(
        () => _error = 'Enter a valid position and positive width and height.',
      );
      return;
    }
    Navigator.pop(
      context,
      Rect.fromLTWH(
        values[0]!,
        values[1]!,
        values[2]!,
        values[3]!,
      ).toPdfRect(page: widget.page),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Position & size'),
    content: SizedBox(
      width: 360,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Page coordinates in points (72 points = 1 inch).'),
          const SizedBox(height: 12),
          for (var row = 0; row < 2; row++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  for (var column = 0; column < 2; column++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: TextField(
                          controller: _fields[row * 2 + column],
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                            signed: true,
                          ),
                          decoration: InputDecoration(
                            labelText: [
                              'X',
                              'Y',
                              'Width',
                              'Height',
                            ][row * 2 + column],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _apply, child: const Text('Apply')),
    ],
  );
}
