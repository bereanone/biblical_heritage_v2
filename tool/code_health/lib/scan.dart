import 'dart:io';

import 'package:path/path.dart' as p;

import 'dart_metrics.dart';
import 'model.dart';

const sourceRoots = ['lib', 'tool/code_health/lib', 'tool/code_health/bin'];
const generatedSuffixes = [
  '.g.dart',
  '.freezed.dart',
  '.mocks.dart',
  '.gr.dart',
];

ScanResult scanRepository(Directory root) {
  final result = ScanResult();
  for (final relative in sourceRoots) {
    final directory = Directory(p.join(root.path, relative));
    if (!directory.existsSync()) {
      result.errors.add('Missing required source directory: $relative');
      continue;
    }
    _scanDirectory(root, directory, result);
  }
  if (result.files == 0) {
    result.errors.add('No Dart sources scanned; refusing an empty success.');
  }
  return result;
}

void _scanDirectory(Directory root, Directory directory, ScanResult result) {
  final files =
      directory
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()
          .where((file) => file.path.endsWith('.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final name = p.relative(file.path, from: root.path).replaceAll(r'\', '/');
    if (generatedSuffixes.any(name.endsWith)) {
      continue;
    }
    result.files++;
    try {
      result.measurements.addAll(measureDart(name, file.readAsStringSync()));
    } on Object catch (error) {
      result.errors.add('$name: $error');
    }
  }
}
