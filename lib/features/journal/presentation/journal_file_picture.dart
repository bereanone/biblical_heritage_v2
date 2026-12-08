import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import '../data/journal_image.dart';

const _maxPictureBytes = 25 * 1024 * 1024;

/// Lets the writer choose a JPEG or PNG from Files (Finder on Mac, the Files
/// app on iPhone and iPad, the file manager on Android) and prepares it for
/// insertion straight into the open Journal document, without first adding
/// it to the Image Library. Returns null when nothing was chosen.
Future<Map<String, Object>?> pickJournalPictureFromFiles() async {
  final selection = await FilePicker.platform.pickFiles(
    dialogTitle: 'Insert Picture',
    type: FileType.custom,
    allowedExtensions: ['jpg', 'jpeg', 'png'],
    withData: false,
  );
  final selected = selection?.files.singleOrNull;
  if (selected == null) return null;
  if (selected.path == null || selected.size > _maxPictureBytes) {
    throw const FormatException('Choose a JPEG or PNG smaller than 25 MB.');
  }
  final file = File(selected.path!);
  if (await file.length() > _maxPictureBytes) {
    throw const FormatException('Choose a JPEG or PNG smaller than 25 MB.');
  }
  final image = await compute(prepareJournalImage, await file.readAsBytes());
  final name = selected.name.replaceFirst(RegExp(r'\.[^.]+$'), '').trim();
  return {...image, if (name.isNotEmpty) 'alt': name};
}
