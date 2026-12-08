import 'package:studybible_code_health/baseline.dart';
import 'package:studybible_code_health/model.dart';
import 'package:test/test.dart';

const old = Measurement('lib/old.dart', '<file>', 1, 'file_lines', 900);
const smaller = Measurement('lib/old.dart', '<file>', 1, 'file_lines', 800);

void main() {
  test('new files hit the hard limit while warnings leave headroom', () {
    final baseline = Baseline({});
    const warning = Measurement('lib/new.dart', '<file>', 1, 'file_lines', 401);
    const boundary = Measurement(
      'lib/new.dart',
      '<file>',
      1,
      'file_lines',
      600,
    );
    const failure = Measurement('lib/new.dart', '<file>', 1, 'file_lines', 601);
    expect(warning.warning, isTrue);
    expect(baseline.allows(warning), isTrue);
    expect(baseline.allows(boundary), isTrue);
    expect(baseline.allows(failure), isFalse);
  });

  test('existing debt is frozen per symbol and per metric', () {
    final baseline = Baseline({old.id: old.value});
    expect(baseline.allows(old), isTrue);
    expect(baseline.allows(smaller), isTrue);
    expect(
      baseline.allows(
        const Measurement('lib/old.dart', '<file>', 1, 'file_lines', 901),
      ),
      isFalse,
    );
    expect(
      baseline.allows(
        const Measurement('lib/new.dart', '<file>', 1, 'file_lines', 900),
      ),
      isFalse,
    );
    expect(
      baseline.allows(
        const Measurement(
          'lib/old.dart',
          '/function run',
          2,
          'decision_complexity',
          16,
        ),
      ),
      isFalse,
    );
  });

  test('ratchet only lowers debt and cannot hide any regression', () {
    final baseline = Baseline({old.id: old.value, 'deleted': 1234});
    final tightened = baseline.tighten([smaller]);
    expect(tightened.ceilings, {old.id: 800});
    expect(tightened.allows(old), isFalse);
    expect(
      baseline.tighten([
        const Measurement('lib/old.dart', '<file>', 1, 'file_lines', 950),
      ]).ceilings,
      {old.id: 900},
    );
    expect(
      baseline.tighten([
        const Measurement('lib/new.dart', '<file>', 1, 'file_lines', 950),
      ]).ceilings,
      isEmpty,
    );
    expect(baseline.tighten([]).ceilings, isEmpty);
  });

  test('reference baseline rejects increased or newly added allowances', () {
    final baseline = Baseline({old.id: old.value});
    expect(Baseline({old.id: 901}).increasesOver(baseline), hasLength(1));
    expect(Baseline({old.id: 800}).increasesOver(baseline), isEmpty);
    expect(Baseline({'new': 900}).increasesOver(baseline), hasLength(1));
  });
}
