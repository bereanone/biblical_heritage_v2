import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/features/reader/presentation/reader_toolbar_strip.dart';

void main() {
  testWidgets(
    'toolbar arrows respond to available pane width including the exact fit',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // Keep the window wide as it would be on a Mac or iPad with a split pane.
      // Three controls of 200 each plus 12-point insets fit exactly at 624.
      final width = ValueNotifier<double>(1200);
      addTearDown(width.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomLeft,
              child: ValueListenableBuilder<double>(
                valueListenable: width,
                builder: (context, paneWidth, child) =>
                    SizedBox(width: paneWidth, child: child),
                child: const ReaderToolbarStrip(
                  keyPrefix: 'elibrary-toolbar',
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    SizedBox(width: 200, height: 48, child: Text('First')),
                    SizedBox(width: 200, height: 48, child: Text('Middle')),
                    SizedBox(width: 200, height: 48, child: Text('Last')),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final left = find.byKey(const ValueKey('elibrary-toolbar-left'));
      final right = find.byKey(const ValueKey('elibrary-toolbar-right'));
      await tester.pumpAndSettle();
      expect(left, findsNothing);
      expect(right, findsNothing);
      expect(find.text('Last').hitTestable(), findsOneWidget);

      width.value = 320;
      await tester.pumpAndSettle();
      expect(right.hitTestable(), findsOneWidget);
      expect(find.text('Last').hitTestable(), findsNothing);
      await tester.tap(right);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(left.hitTestable(), findsOneWidget);
      expect(find.text('Last').hitTestable(), findsOneWidget);

      width.value = 624;
      await tester.pumpAndSettle();
      expect(left, findsNothing);
      expect(right, findsNothing);
      expect(find.text('First').hitTestable(), findsOneWidget);
      expect(find.text('Last').hitTestable(), findsOneWidget);

      width.value = 622;
      await tester.pumpAndSettle();
      expect(right.hitTestable(), findsOneWidget);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.macOS,
    }),
  );
}
