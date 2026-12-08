import 'package:studybible_code_health/dart_metrics.dart';
import 'package:studybible_code_health/model.dart';
import 'package:test/test.dart';

Measurement metric(List<Measurement> values, String symbol, String kind) =>
    values.singleWhere((v) => v.symbol == symbol && v.metric == kind);

void main() {
  test('comments and multiline strings do not add decisions', () {
    final values = measureDart('sample.dart', """
// if (a && b) { while (true) {} }
String words() {
  return '''if for while catch ?? && ||
  more words''';
}
""");
    expect(metric(values, '/function words', 'decision_complexity').value, 1);
    expect(metric(values, '/function words', 'nesting').value, 0);
    expect(metric(values, '<file>', 'file_lines').value, 5);
  });

  test('logical, conditional and null-coalescing branches are measured', () {
    final values = measureDart('sample.dart', '''
bool choose(bool a, bool b) => (a && b) || (a ? b : a);
int fallback(int? a) { a ??= 1; return a ?? 2; }
''');
    expect(metric(values, '/function choose', 'decision_complexity').value, 4);
    expect(
      metric(values, '/function fallback', 'decision_complexity').value,
      3,
    );
  });

  test('nested loops and collection controls contribute to depth', () {
    final values = measureDart('sample.dart', '''
List<int> collect(List<int> numbers) {
  for (final a in numbers) {
    if (a > 0) {
      while (a > 1) { break; }
    }
  }
  return [for (final a in numbers) if (a > 0) a];
}
''');
    expect(metric(values, '/function collect', 'decision_complexity').value, 6);
    expect(metric(values, '/function collect', 'nesting').value, 3);
  });

  test('switch cases, guards and catch clauses count as decisions', () {
    final values = measureDart('sample.dart', '''
int choice(int a) {
  try {
    return switch (a) { 1 => 1, _ when a > 2 => 2, _ => 0 };
  } catch (_) { return 0; }
}
''');
    expect(metric(values, '/function choice', 'decision_complexity').value, 6);
  });

  test('callbacks count independently and within their enclosing function', () {
    final values = measureDart('sample.dart', '''
void outer(List<int> a) {
  a.forEach((v) { if (v > 0) { print(v); } });
}
''');
    expect(metric(values, '/function outer', 'decision_complexity').value, 2);
    expect(
      metric(values, '/function outer/callback#1', 'decision_complexity').value,
      2,
    );
  });

  test(
    'types, constructors, accessors and local functions have unique IDs',
    () {
      final values = measureDart('sample.dart', '''
class Sample {
  Sample() { if (true) { print('ok'); } }
  int get value => 1;
  set value(int v) { print(v); }
  void work() { void local() {} local(); }
}
extension Tools on Sample { void extra() {} }
mixin Extra { void helper() {} }
enum Choice { yes; void run() {} }
''');
      final ids = values.map((v) => v.id);
      expect(ids.toSet().length, ids.length);
      expect(
        metric(
          values,
          '/class Sample/constructor new',
          'decision_complexity',
        ).value,
        2,
      );
      expect(
        metric(
          values,
          '/class Sample/method work/function local',
          'decision_complexity',
        ).value,
        1,
      );
      expect(values.where((v) => v.metric == 'type_lines').length, 4);
    },
  );

  test('malformed Dart fails instead of disappearing from the scan', () {
    expect(
      () => measureDart('broken.dart', 'void broken( {'),
      throwsArgumentError,
    );
  });
}
