import 'dart:io';

import 'package:path/path.dart' as p;

import 'baseline.dart';
import 'report.dart';
import 'scan.dart';

int run(List<String> arguments) {
  try {
    final options = _Options.parse(arguments);
    final root = Directory(p.absolute(options.root));
    final baselineFile = File(
      p.join(root.path, 'tool/code_health/baseline.json'),
    );
    var baseline = Baseline.read(baselineFile);
    if (options.reference != null) {
      final previous = Baseline.read(File(options.reference!));
      final increases = baseline.increasesOver(previous);
      if (increases.isNotEmpty) {
        stderr.writeln(increases.join('\n'));
        return 1;
      }
    }
    final scan = scanRepository(root);
    if (options.ratchet && scan.errors.isEmpty) {
      baseline = baseline.tighten(scan.measurements)..write(baselineFile);
    }
    writeReport(
      File(p.join(root.path, '.dart_tool/code_health/report.json')),
      scan,
      baseline,
    );
    printReport(scan, baseline, quiet: options.quiet);
    return scan.errors.isNotEmpty ||
            scan.measurements.any((value) => !baseline.allows(value))
        ? 1
        : 0;
  } on Object catch (error) {
    stderr.writeln('Code-health check could not complete: $error');
    return 2;
  }
}

class _Options {
  String root = '../..';
  String? reference;
  bool ratchet = false;
  bool quiet = false;

  static _Options parse(List<String> arguments) {
    final result = _Options();
    for (var i = 0; i < arguments.length; i++) {
      switch (arguments[i]) {
        case '--root':
          result.root = arguments[++i];
        case '--reference':
          result.reference = arguments[++i];
        case '--ratchet':
          result.ratchet = true;
        case '--quiet':
          result.quiet = true;
        default:
          throw FormatException('Unknown argument: ${arguments[i]}');
      }
    }
    return result;
  }
}
