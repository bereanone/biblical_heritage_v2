import 'dart:convert';
import 'dart:io';

import 'baseline.dart';
import 'model.dart';

void writeReport(File file, ScanResult scan, Baseline baseline) {
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert({
      'schema': 1,
      'files_scanned': scan.files,
      'limits': {
        for (final entry in limits.entries) entry.key: {'warning': entry.value.warning, 'maximum': entry.value.maximum},
      },
      'errors': scan.errors,
      'measurements': [
        for (final value in scan.measurements) {...value.toJson(), 'allowed': baseline.allows(value)},
      ],
    })}\n',
  );
}

void printReport(ScanResult scan, Baseline baseline, {bool quiet = false}) {
  final failures = scan.measurements.where((v) => !baseline.allows(v)).toList();
  final warnings = scan.measurements.where((v) => v.warning && !v.overLimit);
  final legacy = scan.measurements.where(
    (v) => v.overLimit && baseline.allows(v),
  );
  stdout.writeln(
    'Code health: ${scan.files} Dart files; '
    '${failures.length} regressions; ${scan.errors.length} scan errors; '
    '${warnings.length} early warnings; ${legacy.length} legacy limits frozen.',
  );
  for (final error in scan.errors) {
    stderr.writeln('ERROR $error');
  }
  for (final value in failures) {
    final before = baseline.ceilings[value.id];
    stderr.writeln(
      'FAIL ${_label(value)} '
      '(maximum ${before ?? limits[value.metric]!.maximum})',
    );
  }
  if (!quiet) {
    final largest =
        scan.measurements.where((v) => v.metric == 'file_lines').toList()
          ..sort((a, b) => b.value.compareTo(a.value));
    for (final value in largest.take(6)) {
      stdout.writeln('LARGEST ${value.file}: ${value.value} lines');
    }
    for (final value in warnings.take(20)) {
      stdout.writeln('WARN ${_label(value)}');
    }
    stdout.writeln('Full report: .dart_tool/code_health/report.json');
  }
}

String _label(Measurement value) =>
    '${value.file}:${value.line} '
    '${value.symbol} ${value.metric}=${value.value}';
