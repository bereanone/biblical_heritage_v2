import 'dart:convert';
import 'dart:io';

import 'model.dart';

/// Legacy debt is frozen per file, symbol and metric, never as a global maximum.
class Baseline {
  Baseline(this.ceilings);

  final Map<String, int> ceilings;

  factory Baseline.read(File file) {
    if (!file.existsSync()) {
      throw FormatException('Missing baseline: ${file.path}');
    }
    final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    if (data['schema'] != 1) {
      throw const FormatException('Unsupported code-health baseline schema.');
    }
    final entries = Map<String, int>.from(data['ceilings'] as Map);
    if (entries.values.any((value) => value < 1)) {
      throw const FormatException('Baseline values must be positive integers.');
    }
    return Baseline(entries);
  }

  bool allows(Measurement value) =>
      !value.overLimit || value.value <= (ceilings[value.id] ?? 0);

  List<String> increasesOver(Baseline previous) => [
    for (final entry in ceilings.entries)
      if (entry.value > (previous.ceilings[entry.key] ?? 0))
        'Baseline allowance increased: ${entry.key} = ${entry.value}',
  ];

  /// Only remove or lower existing allowances; never bless a new regression.
  Baseline tighten(Iterable<Measurement> measurements) {
    final updated = <String, int>{};
    for (final value in measurements.where((value) => value.overLimit)) {
      final ceiling = ceilings[value.id];
      if (ceiling != null) {
        updated[value.id] = value.value < ceiling ? value.value : ceiling;
      }
    }
    return Baseline(updated);
  }

  void write(File file) {
    final keys = ceilings.keys.toList()..sort();
    final content = const JsonEncoder.withIndent('  ').convert({
      'schema': 1,
      'description': 'Initial legacy debt. Allowances may only decrease.',
      'ceilings': {for (final key in keys) key: ceilings[key]},
    });
    final temporary = File('${file.path}.tmp');
    temporary.writeAsStringSync('$content\n', flush: true);
    temporary.renameSync(file.path);
  }
}
