import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/bootstrap/publisher_content.dart';
import '../../../core/database/elibrary_database.dart';
import 'bundled_audio_installer.dart';
import 'verified_audio_download.dart';

/// Adds downloaded publisher books and missing recordings. Existing chosen
/// recordings and existing book editions remain the user's selected versions.
class OptionalLibraryInstaller {
  static Future<void> install() async {
    final curated = PublisherContent.instance.curatedTopShelf;
    if (!curated)
      await ELibraryDatabase.instance.installOptionalPublisherLibrary();
    final docs = await getApplicationDocumentsDirectory();
    final root = Directory(p.join(docs.path, 'elibrary_audio'));
    Map current = {};
    try {
      current =
          jsonDecode(
                await File(
                  p.join(root.path, 'bundled-current.json'),
                ).readAsString(),
              )
              as Map;
    } on FileSystemException {
      /* No selected recordings yet. */
    } on FormatException {
      throw const FormatException('Saved recording selection needs review');
    }
    final base =
        jsonDecode(
              await rootBundle.loadString('assets/bundled_library/audio.json'),
            )
            as Map;
    final packages = (base['packages'] as List).cast<Map>();
    final transport = VerifiedAudioDownload();
    final installer = BundledAudioInstaller(root, transport);
    try {
      for (final raw in packages) {
        final spec = Map<String, dynamic>.from(raw);
        if (spec['delivery'] != 'assets') continue;
        final chosen = current[spec['id']];
        // Never switch an already selected narrator/edition during migration.
        if (chosen is String &&
            p.basename(chosen) == chosen &&
            await Directory(p.join(root.path, chosen)).exists()) {
          if (!curated || !chosen.startsWith('bundled-${spec['id']}-')) {
            continue;
          }
        }
        await installer.installAssets(spec, PublisherContent.instance);
      }
      if (curated)
        await ELibraryDatabase.instance.installOptionalPublisherLibrary();
    } finally {
      transport.close();
    }
  }
}
