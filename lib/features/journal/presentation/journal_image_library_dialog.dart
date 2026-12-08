import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../data/journal_image_library.dart';

Future<Map<String, Object>?> showJournalImageLibrary(
  BuildContext context, {
  JournalImageLibrary? library,
}) => showDialog<Map<String, Object>>(
  context: context,
  builder: (_) =>
      JournalImageLibraryDialog(library: library ?? JournalImageLibrary()),
);

class JournalImageLibraryDialog extends StatefulWidget {
  const JournalImageLibraryDialog({super.key, required this.library});
  final JournalImageLibrary library;

  @override
  State<JournalImageLibraryDialog> createState() =>
      _JournalImageLibraryDialogState();
}

class _JournalImageLibraryDialogState extends State<JournalImageLibraryDialog> {
  List<JournalLibraryImage> included = [], personal = [];
  final search = TextEditingController();
  String query = '';

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  bool mine = false, loading = true, importing = false;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final builtIn = await widget.library.included();
      final imported = await widget.library.personal();
      if (!mounted) return;
      setState(() {
        included = builtIn;
        personal = imported;
        loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          error = 'Could not load the image library. Please try again.';
        });
      }
    }
  }

  Future<void> _preview(JournalLibraryImage item) async {
    final result = await showDialog<Map<String, Object>>(
      context: context,
      builder: (_) => _ImagePreview(library: widget.library, image: item),
    );
    if (!mounted) return;
    if (result != null) {
      Navigator.pop(context, result);
    } else {
      await _load();
    }
  }

  Future<void> _import() async {
    setState(() {
      importing = true;
      error = null;
    });
    try {
      final selection = await FilePicker.platform.pickFiles(
        dialogTitle: 'Add to My Images',
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png'],
        withData: false,
      );
      final selected = selection?.files.single;
      if (!mounted || selected == null) return;
      if (selected.path == null || selected.size > 25 * 1024 * 1024) {
        throw const FormatException('Choose a JPEG or PNG smaller than 25 MB.');
      }
      final file = File(selected.path!);
      if (await file.length() > 25 * 1024 * 1024) {
        throw const FormatException('Choose a JPEG or PNG smaller than 25 MB.');
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      var item = await widget.library.importImage(bytes, selected.name);
      if (!mounted) return;
      final edited = await _editDetails(context, item);
      if (edited != null) {
        await widget.library.updateDetails(edited);
        item = edited;
      }
      if (!mounted) return;
      search.clear();
      setState(() {
        mine = true;
        query = '';
      });
      await _load();
      if (mounted) await _preview(item);
    } catch (failure) {
      if (mounted) {
        setState(
          () => error = failure is FormatException
              ? failure.message
              : 'Could not add this image. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = (mine ? personal : included)
        .where((image) => image.matches(query))
        .toList();
    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      child: SizedBox(
        width: 900,
        height: math.min(720, MediaQuery.sizeOf(context).height - 48),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Image Library',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close image library',
                    onPressed: importing ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Included Images'),
                    selected: !mine,
                    onSelected: (_) => setState(() => mine = false),
                  ),
                  ChoiceChip(
                    label: const Text('My Images'),
                    selected: mine,
                    onSelected: (_) => setState(() => mine = true),
                  ),
                  FilledButton.icon(
                    onPressed: importing ? null : _import,
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    label: Text(importing ? 'Adding…' : 'Add Images'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: search,
                onChanged: (value) => setState(() => query = value),
                decoration: const InputDecoration(
                  labelText: 'Search images',
                  hintText: 'Title, Scripture, caption, or tags',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                mine
                    ? 'Your private copies are kept with Journal data and included in Journal backups.'
                    : 'Choose an image to preview, zoom, and insert at the cursor.',
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                      TextButton(onPressed: _load, child: const Text('Retry')),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              Expanded(
                child: loading
                    ? const Center(child: CircularProgressIndicator())
                    : entries.isEmpty
                    ? Center(
                        child: Text(
                          query.isNotEmpty
                              ? 'No matching images.'
                              : mine
                              ? 'No personal images yet. Choose Add Images to begin.'
                              : 'No included images.',
                        ),
                      )
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          if (constraints.maxWidth < 500) {
                            return ListView.builder(
                              itemCount: entries.length,
                              itemBuilder: (context, index) {
                                final item = entries[index];
                                return Card(
                                  child: ListTile(
                                    leading: Image.memory(
                                      item.thumbnail,
                                      width: 60,
                                      height: 72,
                                      cacheWidth: 180,
                                      fit: BoxFit.contain,
                                      excludeFromSemantics: true,
                                    ),
                                    title: Text(item.title),
                                    subtitle: Text(
                                      item.scripture.isEmpty
                                          ? item.source
                                          : item.scripture,
                                    ),
                                    trailing: const Icon(Icons.chevron_right),
                                    onTap: importing
                                        ? null
                                        : () => _preview(item),
                                  ),
                                );
                              },
                            );
                          }
                          return GridView.builder(
                            gridDelegate:
                                const SliverGridDelegateWithMaxCrossAxisExtent(
                                  maxCrossAxisExtent: 260,
                                  mainAxisExtent: 280,
                                  crossAxisSpacing: 8,
                                  mainAxisSpacing: 8,
                                ),
                            itemCount: entries.length,
                            itemBuilder: (context, index) {
                              final item = entries[index];
                              return Card(
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: importing
                                      ? null
                                      : () => _preview(item),
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Expanded(
                                          child: Image.memory(
                                            item.thumbnail,
                                            cacheWidth: 360,
                                            fit: BoxFit.contain,
                                            excludeFromSemantics: true,
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          item.title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        Text(
                                          item.scripture.isEmpty
                                              ? item.source
                                              : item.scripture,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ImagePreview extends StatefulWidget {
  const _ImagePreview({required this.library, required this.image});
  final JournalImageLibrary library;
  final JournalLibraryImage image;
  @override
  State<_ImagePreview> createState() => _ImagePreviewState();
}

class _ImagePreviewState extends State<_ImagePreview> {
  late JournalLibraryImage item = widget.image;
  late final bytes = widget.library.bytes(item);
  bool caption = true, busy = false;
  String? error;

  Future<void> _insert() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.library.insertion(item, caption: caption);
      if (mounted) Navigator.pop(context, result);
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'Could not insert the image. Please try again.';
        });
      }
    }
  }

  Future<void> _edit() async {
    final updated = await _editDetails(context, item);
    if (updated == null || !mounted) return;
    try {
      await widget.library.updateDetails(updated);
      if (mounted) setState(() => item = updated);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Could not save image details. Please try again.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.all(12),
    child: SizedBox(
      width: 960,
      height: math.min(780, MediaQuery.sizeOf(context).height - 48),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Preview Image',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  tooltip: 'Close image preview',
                  onPressed: busy ? null : () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Expanded(
              child: FutureBuilder(
                future: bytes,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return const Center(
                      child: Text('Could not load this image.'),
                    );
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  return InteractiveViewer(
                    minScale: .5,
                    maxScale: 6,
                    child: Center(
                      child: Image.memory(
                        snapshot.data!,
                        fit: BoxFit.contain,
                        semanticLabel: item.title,
                      ),
                    ),
                  );
                },
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .25,
              ),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                    if (item.scripture.isNotEmpty) Text(item.scripture),
                    if (item.caption.isNotEmpty) Text(item.caption),
                    if (item.tags.isNotEmpty) Text('Tags: ${item.tags}'),
                    Text(
                      item.source,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (!item.included)
                      TextButton(
                        onPressed: busy ? null : _edit,
                        child: const Text('Edit Details'),
                      ),
                  ],
                ),
              ),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Include title, Scripture, and caption'),
              value: caption,
              onChanged: busy
                  ? null
                  : (value) => setState(() => caption = value!),
            ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            FilledButton.icon(
              onPressed: busy ? null : _insert,
              icon: const Icon(Icons.note_add_outlined),
              label: Text(busy ? 'Inserting…' : 'Insert into Journal'),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<JournalLibraryImage?> _editDetails(
  BuildContext context,
  JournalLibraryImage item,
) async {
  final title = TextEditingController(text: item.title);
  final caption = TextEditingController(text: item.caption);
  final scripture = TextEditingController(text: item.scripture);
  final tags = TextEditingController(text: item.tags);
  final form = GlobalKey<FormState>();
  try {
    return await showDialog<JournalLibraryImage>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Image Details'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: title,
                    maxLength: 200,
                    decoration: const InputDecoration(labelText: 'Title'),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Enter an image title.'
                        : null,
                  ),
                  TextFormField(
                    controller: scripture,
                    maxLength: 500,
                    decoration: const InputDecoration(
                      labelText: 'Scripture references',
                    ),
                  ),
                  TextFormField(
                    controller: caption,
                    maxLength: 2000,
                    minLines: 2,
                    maxLines: 4,
                    decoration: const InputDecoration(labelText: 'Caption'),
                  ),
                  TextFormField(
                    controller: tags,
                    maxLength: 500,
                    decoration: const InputDecoration(
                      labelText: 'Tags',
                      hintText: 'Daniel, prophecy, kingdoms',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(
                  context,
                  item.withDetails(
                    title: title.text,
                    caption: caption.text,
                    scripture: scripture.text,
                    tags: tags.text,
                  ),
                );
              }
            },
            child: const Text('Save Details'),
          ),
        ],
      ),
    );
  } finally {
    // The closing route still uses its text fields during the exit animation.
    Future<void>.delayed(const Duration(seconds: 1), () {
      title.dispose();
      caption.dispose();
      scripture.dispose();
      tags.dispose();
    });
  }
}
