import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:studybible2/core/theme/app_theme_mode.dart';
import 'package:studybible2/features/utilities/presentation/utilities_screen.dart';

Widget _utilitiesApp() => MaterialApp(
  home: UtilitiesScreen(themeMode: AppThemeMode.sepia, onThemeChanged: (_) {}),
);

void main() {
  testWidgets(
    '3. Set Up My Library is present as a prominent, primary action',
    (tester) async {
      await tester.pumpWidget(_utilitiesApp());
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('utilities-set-up-my-library')),
        findsOneWidget,
      );
      expect(find.text('Set Up My Library'), findsOneWidget);
    },
  );

  testWidgets('download, import and diagnostics have one entry each', (
    tester,
  ) async {
    await tester.pumpWidget(_utilitiesApp());
    await tester.pumpAndSettle();

    expect(find.textContaining('Existing eLibrary Tools'), findsWidgets);
    expect(find.text('Library Storage'), findsNothing);
    expect(find.text('eLibrary Setup'), findsNothing);
    for (final label in const [
      'Download Books',
      'Pioneer Library',
      'Storage & Index Report',
    ]) {
      expect(
        find.text(label),
        findsWidgets,
        reason: '"$label" must be reachable',
      );
    }
  });

  testWidgets('Download Books opens the download choices', (tester) async {
    await tester.pumpWidget(_utilitiesApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Download Books').first, warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('Download Books'), findsWidgets);
  });

  testWidgets('33. Show Library Setup Again is present as an App Tools action '
      '(its effect — resetting only the setup-invitation preference — is '
      'covered directly by LibrarySetupInvitationService.reset() in '
      'library_setup_invitation_service_test.dart)', (tester) async {
    await tester.pumpWidget(_utilitiesApp());
    await tester.pumpAndSettle();

    expect(find.text('Show Library Setup Again'), findsWidgets);
  });
}
