import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../features/library/data/bundled_audio_installer.dart';
import '../../features/library/data/library_reader_cover_profile.dart';
import '../../features/library/data/verified_audio_download.dart';
import '../bootstrap/publisher_content.dart';
import 'bundled_library_content.dart';

class StepsPublisherContent {
  static const itemId = 'library_item_research_epubs_egw_egw_books_en_sc_epub';

  static Future<bool> install(Database db, String libraryRoot) async {
    final transfer = VerifiedAudioDownload();
    try {
      final bundle = PublisherContent.instance;
      const prefix = 'assets/bundled_library/steps-correction';
      final spec =
          jsonDecode(await bundle.loadString('$prefix-audio.json'))
              as Map<String, dynamic>;
      if (!libraryUsesSourceBoundStepsRecording(
        spec['requires_source_sha256'] as String?,
      )) {
        throw const FormatException(
          'Steps to Christ recording edition mismatch',
        );
      }
      final docs = await getApplicationDocumentsDirectory();
      final installer = BundledAudioInstaller(
        Directory(p.join(docs.path, 'elibrary_audio')),
        transfer,
      );
      // Keep the old reading generation available if any new file is missing.
      if (!await installer.verifyInstalled(spec)) {
        await installer.installAssets(spec, bundle);
      }
      await BundledLibraryContent.ensure(
        destination: db,
        libraryRoot: libraryRoot,
        manifestKey: '$prefix.json',
        onlyItemIds: {itemId},
      );
      debugPrint('Steps to Christ recording selected: ${spec['sha256']}');
      return true;
    } catch (error) {
      debugPrint('Steps to Christ edition update deferred: $error');
      return false;
    } finally {
      transfer.close();
    }
  }
}
