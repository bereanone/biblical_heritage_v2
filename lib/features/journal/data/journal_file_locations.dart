import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

class JournalFileLocations {
  const JournalFileLocations({
    this.folders = const [],
    this.preferred,
    this.lastOpenedDirectory,
    this.lastSavedDirectory,
  });

  static const _key = 'journal_file_locations_v1';
  final List<String> folders;
  final String? preferred;
  final String? lastOpenedDirectory;

  /// The folder of the most recent save or export. It becomes the starting
  /// folder for the next save so a location never has to be found twice; it
  /// is cleared when a new default folder is chosen.
  final String? lastSavedDirectory;

  static bool get supportsFolderPresets =>
      Platform.isMacOS || Platform.isLinux || Platform.isWindows;

  static Future<JournalFileLocations> load() async {
    final preferences = await SharedPreferences.getInstance();
    final value = preferences.getString(_key);
    if (value == null) return const JournalFileLocations();
    try {
      final data = jsonDecode(value) as Map<String, dynamic>;
      final folders = (data['folders'] as List).whereType<String>().toList();
      final preferred = data['preferred'];
      return JournalFileLocations(
        folders: folders,
        preferred: folders.contains(preferred) ? preferred as String : null,
        lastOpenedDirectory: data['lastOpenedDirectory'] as String?,
        lastSavedDirectory: data['lastSavedDirectory'] as String?,
      );
    } on FormatException {
      return const JournalFileLocations();
    } on TypeError {
      return const JournalFileLocations();
    }
  }

  static Future<String?> pickerDirectory({bool opening = false}) async {
    if (!supportsFolderPresets) return null;
    final locations = await load();
    final candidates = opening
        ? [
            locations.lastOpenedDirectory,
            locations.lastSavedDirectory,
            locations.preferred,
          ]
        : [
            locations.lastSavedDirectory,
            locations.preferred,
            locations.lastOpenedDirectory,
          ];
    // The save panel opens a sensible folder itself if this one is gone.
    return candidates.nonNulls.firstOrNull;
  }

  static Future<void> rememberOpenedFile(String path) async {
    if (!supportsFolderPresets || !p.isAbsolute(path)) return;
    final current = await load();
    await JournalFileLocations(
      folders: current.folders,
      preferred: current.preferred,
      lastOpenedDirectory: p.dirname(path),
      lastSavedDirectory: current.lastSavedDirectory,
    ).save();
  }

  /// Remembers the folder a file was just saved into.
  static Future<void> rememberSavedFile(String path) async {
    if (!p.isAbsolute(path)) return;
    await rememberSavedDirectory(p.dirname(path));
  }

  static Future<void> rememberSavedDirectory(String directory) async {
    if (!supportsFolderPresets || !p.isAbsolute(directory)) return;
    final current = await load();
    await JournalFileLocations(
      folders: current.folders,
      preferred: current.preferred,
      lastOpenedDirectory: current.lastOpenedDirectory,
      lastSavedDirectory: directory,
    ).save();
  }

  Future<void> save() async {
    final preferences = await SharedPreferences.getInstance();
    final saved = await preferences.setString(
      _key,
      jsonEncode({
        'folders': folders,
        'preferred': preferred,
        'lastOpenedDirectory': lastOpenedDirectory,
        'lastSavedDirectory': lastSavedDirectory,
      }),
    );
    if (!saved) throw StateError('Could not save Journal locations.');
  }
}
