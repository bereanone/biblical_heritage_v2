import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../data/journal_file_locations.dart';

class JournalLocationsDialog extends StatefulWidget {
  const JournalLocationsDialog({super.key, required this.onELibraryLocation});

  final Future<void> Function() onELibraryLocation;

  @override
  State<JournalLocationsDialog> createState() => _JournalLocationsDialogState();
}

class _JournalLocationsDialogState extends State<JournalLocationsDialog> {
  late Future<JournalFileLocations> _locations = JournalFileLocations.load();
  bool _busy = false;
  String? _error;
  String? _chosenOpeningFolder;

  Future<void> _chooseOpeningFolder() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final name = await const MethodChannel(
        'studybible/journal_files',
      ).invokeMethod<String>('chooseOpeningFolder');
      if (mounted && name != null) {
        setState(() => _chosenOpeningFolder = name);
      }
    } on PlatformException catch (error) {
      if (mounted) {
        setState(
          () => _error = error.message ?? 'Could not remember this folder.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _update(Future<JournalFileLocations?> Function() change) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final next = await change();
      if (next == null) return;
      await next.save();
      if (mounted) setState(() => _locations = Future.value(next));
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not update Journal folders.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addFolder(JournalFileLocations current) => _update(() async {
    final path = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Choose a Journal folder',
      initialDirectory: current.preferred,
    );
    if (path == null) return null;
    return JournalFileLocations(
      folders: {...current.folders, path}.toList(),
      preferred: path,
    );
  });

  /// A saved folder (or the system default, [path] null) to choose.
  Widget _location(JournalFileLocations current, String? path) {
    final selected = current.preferred == path;
    return ListTile(
      selected: selected,
      leading: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
      ),
      title: Text(path == null ? 'System default' : p.basename(path)),
      subtitle: path == null
          ? null
          : Text(path, maxLines: 2, overflow: TextOverflow.ellipsis),
      onTap: _busy
          ? null
          : () => _update(
              () async => JournalFileLocations(
                folders: current.folders,
                preferred: path,
              ),
            ),
      trailing: path == null
          ? null
          : IconButton(
              tooltip: 'Remove saved folder',
              onPressed: _busy
                  ? null
                  : () => _update(() async => _without(current, path)),
              icon: const Icon(Icons.close),
            ),
    );
  }

  /// [current] with the saved folder [path] removed, and forgotten as the
  /// preferred, last opened and last saved folder.
  static JournalFileLocations _without(
    JournalFileLocations current,
    String path,
  ) {
    final selected = current.preferred == path;
    String? unless(String? kept) => selected || path == kept ? null : kept;
    return JournalFileLocations(
      folders: current.folders.where((item) => item != path).toList(),
      preferred: selected ? null : current.preferred,
      lastOpenedDirectory: unless(current.lastOpenedDirectory),
      lastSavedDirectory: unless(current.lastSavedDirectory),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Repository locations'),
    content: SizedBox(
      width: 470,
      height: 340,
      child: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.local_library_outlined),
            title: const Text('eLibrary location'),
            trailing: const Icon(Icons.chevron_right),
            onTap: _busy ? null : widget.onELibraryLocation,
          ),
          const Divider(),
          Text(
            'Journal folders',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          if (Platform.isIOS)
            ListTile(
              leading: const Icon(Icons.folder_open),
              title: const Text('Choose starting folder…'),
              subtitle: Text(
                _error ??
                    _chosenOpeningFolder ??
                    'Journal starts in the last folder you opened a file from.',
              ),
              onTap: _busy ? null : _chooseOpeningFolder,
            )
          else if (!JournalFileLocations.supportsFolderPresets)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Choose a device or cloud folder in Files when opening or saving.',
              ),
            )
          else
            FutureBuilder(
              future: _locations,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Text('Could not open saved folders.');
                }
                final current = snapshot.data;
                if (current == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _location(current, null),
                    for (final path in current.folders)
                      _location(current, path),
                    TextButton.icon(
                      onPressed: _busy ? null : () => _addFolder(current),
                      icon: const Icon(Icons.create_new_folder_outlined),
                      label: const Text('Add Journal folder…'),
                    ),
                    if (_error case final message?)
                      Text(
                        message,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('Done'),
      ),
    ],
  );
}
