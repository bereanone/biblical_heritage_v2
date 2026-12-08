import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:studybible_code_health/baseline.dart';
import 'package:studybible_code_health/cli.dart' as cli;
import 'package:test/test.dart';

void main() {
  late Directory root;
  late File source;
  late File baseline;

  setUp(() {
    root = Directory.systemTemp.createTempSync('studybible-code-health-test-');
    for (final path in [
      'lib',
      'tool/code_health/lib',
      'tool/code_health/bin',
    ]) {
      Directory(p.join(root.path, path)).createSync(recursive: true);
    }
    source = File(p.join(root.path, 'lib/example.dart'));
    source.writeAsStringSync('void example() {}\n');
    baseline = File(p.join(root.path, 'tool/code_health/baseline.json'));
    Baseline({}).write(baseline);
  });

  tearDown(() => root.deleteSync(recursive: true));

  int check([List<String> flags = const []]) =>
      cli.run(['--root', root.path, '--quiet', ...flags]);

  test('scans real files, writes a report, rejects oversized new sources', () {
    expect(check(), 0);
    final report = jsonDecode(
      File(
        p.join(root.path, '.dart_tool/code_health/report.json'),
      ).readAsStringSync(),
    );
    expect(report['files_scanned'], 1);
    source.writeAsStringSync('${'// line\n' * 601}void example() {}\n');
    expect(check(), 1);
  });

  test('syntax errors and missing roots cannot produce a green check', () {
    source.writeAsStringSync('void broken( {');
    expect(check(), 1);
    Directory(p.join(root.path, 'lib')).deleteSync(recursive: true);
    expect(check(), 1);
  });

  test('only explicitly generated suffixes are excluded', () {
    File(p.join(root.path, 'lib/example.g.dart')).writeAsStringSync('invalid');
    expect(check(), 0);
    File(
      p.join(root.path, 'lib/hand_written.dart'),
    ).writeAsStringSync('invalid');
    expect(check(), 1);
  });

  test('missing or invalid baseline fails closed', () {
    baseline.deleteSync();
    expect(check(), 2);
    baseline.writeAsStringSync('{"schema": 99, "ceilings": {}}');
    expect(check(), 2);
  });

  test('ratchet retains the ceiling when source growth fails', () {
    source.writeAsStringSync('${'// line\n' * 699}void example() {}\n');
    const id = 'lib/example.dart::<file>::file_lines';
    Baseline({id: 650}).write(baseline);
    expect(check(['--ratchet']), 1);
    expect(Baseline.read(baseline).ceilings[id], 650);
    source.writeAsStringSync('${'// line\n' * 619}void example() {}\n');
    expect(check(['--ratchet']), 0);
    expect(Baseline.read(baseline).ceilings[id], 620);
  });

  test('CI reference refuses manual baseline inflation', () {
    final reference = File(p.join(root.path, 'previous.json'));
    Baseline({}).write(reference);
    Baseline({'lib/example.dart::<file>::file_lines': 900}).write(baseline);
    expect(check(['--reference', reference.path]), 1);
    expect(check(['--unknown']), 2);
  });
}
