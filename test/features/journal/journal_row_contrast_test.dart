import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/core/theme/app_theme.dart';
import 'package:studybible2/core/theme/app_theme_mode.dart';
import 'package:studybible2/features/journal/presentation/journal_document_rows.dart';

void main() {
  for (final mode in AppThemeMode.values) {
    test('documents rows are readable in the ${mode.name} theme', () {
      final theme = buildAppTheme(mode);
      final page =
          theme.dialogTheme.backgroundColor ??
          theme.colorScheme.surfaceContainerHigh;
      for (final selected in [false, true]) {
        final look = JournalRowColors.of(theme, selected: selected);
        final background = look.background ?? page;
        expect(
          journalContrast(look.text, background),
          greaterThanOrEqualTo(4.5),
          reason: 'name text, selected: $selected',
        );
        expect(
          journalContrast(look.faint, background),
          greaterThanOrEqualTo(4.5),
          reason: 'preview text, selected: $selected',
        );
        expect(
          journalContrast(look.accent, background),
          greaterThanOrEqualTo(3),
          reason: 'type label, selected: $selected',
        );
      }
    });
  }
}
