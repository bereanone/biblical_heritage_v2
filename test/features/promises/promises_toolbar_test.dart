import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studybible2/core/theme/app_theme.dart';
import 'package:studybible2/core/theme/app_theme_mode.dart';
import 'package:studybible2/core/theme/reader_toolbar_badge.dart';
import 'package:studybible2/features/library/presentation/mac_reader_autoscroll_controller.dart';
import 'package:studybible2/features/library/presentation/reader_tilt_autoscroll_controller.dart';
import 'package:studybible2/features/library/presentation/reader_tilt_motion_source.dart';
import 'package:studybible2/features/promises/presentation/promises_button.dart';
import 'package:studybible2/features/reader/presentation/viewer_bottom_bar.dart';

void main() {
  for (final width in [360.0, 400.0, 560.0, 700.0, 888.0, 900.0, 1200.0]) {
    for (final mode in [AppThemeMode.sepia, AppThemeMode.night]) {
      testWidgets('Promises toolbar at $width in ${mode.name}', (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 300));
        final motion = FakeReaderTiltMotionSource(isSupported: false);
        final target = CallbackReaderAutoScrollTarget();
        final macScroll = MacReaderAutoScrollController(
          scrollTarget: target,
          driveFrames: false,
        );
        final tilt = ReaderTiltAutoScrollController(
          motionSource: motion,
          scrollTarget: target,
        );
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          macScroll.dispose();
          tilt.dispose();
          await motion.dispose();
        });
        var opens = 0;
        var historyOpens = 0;
        var commentaryOpens = 0;
        var settingsOpens = 0;
        var scrollToggles = 0;
        var lessonOpens = 0;
        var fontIncreases = 0;
        var fontDecreases = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(mode),
            home: Scaffold(
              bottomNavigationBar: ViewerBottomBar(
                themeMode: mode,
                onToggleThemeMode: () {},
                bookNumber: 1,
                interlinearEnabled: false,
                onToggleInterlinear: () {},
                onMode: () => settingsOpens++,
                onMemory: () {},
                onPromises: () => opens++,
                onAdultLesson: () => lessonOpens++,
                usePhoneShortcutLayout: width == 1200,
                onHistory: () => historyOpens++,
                onLibrary: () {},
                onDecreaseFont: () => fontDecreases++,
                onIncreaseFont: () => fontIncreases++,
                tiltAutoScrollController: tilt,
                macAutoScrollController: macScroll,
                onToggleMacAutoScroll: () => scrollToggles++,
                onOpenMacAutoScrollSettings: () {},
                onToggleTiltAutoScroll: () {},
                onOpenTiltAutoScrollSettings: () {},
                onCommentary: () => commentaryOpens++,
                canDecreaseFont: true,
                canIncreaseFont: true,
                backgroundColor: buildAppTheme(mode).colorScheme.surface,
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.byType(PromisesButton));
        await tester.tap(find.byType(PromisesButton));
        expect(opens, 1);
        final promise = tester.getRect(find.byType(PromisesButton));
        final commentaryButton = find.byTooltip('Commentary');
        final historyButton = find.byTooltip('History');
        final settingsButton = find.byTooltip('Mode');
        final commentary = tester.getRect(commentaryButton);
        final history = tester.getRect(historyButton);
        final settings = tester.getRect(settingsButton);
        final library = tester.getRect(find.byTooltip('eLibrary'));
        expect(commentary.center.dx, closeTo(width / 2, 0.01));
        expect(history.left, lessThan(30));
        expect(width - settings.right, lessThan(30));
        expect(history.top, settings.top);
        if (width <= 400) {
          final secondaryStrips = find.byType(SingleChildScrollView);
          expect(secondaryStrips, findsNWidgets(2));
          await tester.drag(secondaryStrips.first, const Offset(120, 0));
          await tester.drag(secondaryStrips.last, const Offset(-120, 0));
          await tester.pumpAndSettle();
          expect(tester.getRect(historyButton), history);
          expect(tester.getRect(commentaryButton), commentary);
          expect(tester.getRect(settingsButton), settings);
        }
        await tester.tap(historyButton);
        await tester.tap(commentaryButton);
        await tester.tap(settingsButton);
        expect([historyOpens, commentaryOpens, settingsOpens], [1, 1, 1]);
        expect(promise.right, lessThanOrEqualTo(commentary.left));
        expect(commentary.right, lessThanOrEqualTo(library.left));
        if (width == 1200) {
          final lesson = tester.getRect(
            find.byTooltip('Sabbath School Lesson'),
          );
          expect(lesson.left - promise.right, greaterThanOrEqualTo(12));
        }
        final autoscroll = find.byTooltip('Autoscroll');
        if (width >= 560) {
          expect(
            promise.left,
            greaterThanOrEqualTo(tester.getRect(autoscroll).right),
          );
        }
        await tester.ensureVisible(autoscroll);
        await tester.tap(autoscroll);
        expect(scrollToggles, 1);
        if (width == 888) {
          for (final (tooltip, icon) in [
            ('History', Icons.history_rounded),
            ('Commentary', Icons.menu_book_outlined),
            ('Mode', Icons.settings_rounded),
          ]) {
            final badge = find.descendant(
              of: find.byTooltip(tooltip),
              matching: find.byType(ReaderToolbarBadge),
            );
            expect(
              tester.widget<ReaderToolbarBadge>(badge).outlineOnly,
              isTrue,
            );
            expect(
              find.descendant(of: badge, matching: find.byIcon(icon)),
              findsOneWidget,
            );
          }
          for (final (tooltip, glyph) in [
            ('Bible Memory', 'M'),
            ('Toggle Interlinear Mode', 'א'),
          ]) {
            final badge = find.descendant(
              of: find.byTooltip(tooltip),
              matching: find.byType(ReaderToolbarBadge),
            );
            expect(
              tester.widget<ReaderToolbarBadge>(badge).outlineOnly,
              isTrue,
            );
            expect(
              find.descendant(of: badge, matching: find.text(glyph)),
              findsOneWidget,
            );
          }
          final toolbarSurface = buildAppTheme(mode).colorScheme.surface;
          final outline = ReaderToolbarBadge.outline(
            tester.element(historyButton),
            surface: toolbarSurface,
          );
          final contrast = [
            outline.side.color.computeLuminance() + .05,
            toolbarSurface.computeLuminance() + .05,
          ]..sort();
          expect(contrast.last / contrast.first, greaterThan(4.5));
          final themeButton = find.byTooltip(
            mode == AppThemeMode.night
                ? 'Switch to Sepia mode'
                : 'Switch to Night mode',
          );
          expect(
            find.descendant(
              of: themeButton,
              matching: find.byWidgetPredicate(
                (widget) => widget is Material && widget.shape == outline,
              ),
            ),
            findsOneWidget,
          );
          final lesson = find.byTooltip('Sabbath School Lesson');
          expect(
            tester.getRect(lesson).left,
            greaterThanOrEqualTo(promise.right),
          );
          expect(
            tester.getRect(lesson).right,
            lessThanOrEqualTo(commentary.left),
          );
          await tester.tap(lesson);
          expect(lessonOpens, 1);

          final libraryButton = find.byTooltip('eLibrary');
          final libraryLabel = find.descendant(
            of: libraryButton,
            matching: find.text('eLibrary'),
          );
          expect(libraryLabel, findsOneWidget);
          expect(
            tester.widget<Text>(libraryLabel).style?.color,
            const Color(0xFF2E6FD6),
          );
          final libraryIcon = find.descendant(
            of: libraryButton,
            matching: find.byIcon(Icons.local_library),
          );
          expect(
            tester.widget<Icon>(libraryIcon).color,
            const Color(0xFF2E6FD6),
          );
          expect(
            tester.getSize(libraryButton).width,
            greaterThan(tester.getSize(libraryButton).height),
          );
          expect(find.text('+/-'), findsOneWidget);
          await tester.tap(find.byTooltip('Font size'));
          await tester.pumpAndSettle();
          final minus = find.byTooltip('Decrease font size');
          final plus = find.byTooltip('Increase font size');
          expect(tester.getSize(minus), const Size(44, 44));
          expect(tester.getSize(plus), const Size(44, 44));
          final pair = find.text('A');
          expect(pair, findsNWidgets(2));
          expect(
            tester.getRect(pair.first).left - tester.getRect(minus).right,
            greaterThanOrEqualTo(8),
          );
          expect(
            tester.getRect(plus).left - tester.getRect(pair.last).right,
            greaterThanOrEqualTo(8),
          );
          expect(tester.getRect(commentaryButton), commentary);
          await tester.tap(minus);
          await tester.pump(const Duration(seconds: 5));
          await tester.tap(plus);
          await tester.pump(const Duration(seconds: 5));
          expect(plus, findsOneWidget);
          await tester.pump(const Duration(seconds: 1));
          await tester.pumpAndSettle();
          expect(find.text('+/-'), findsOneWidget);
          expect(find.byTooltip('Font size'), findsOneWidget);
          expect([fontDecreases, fontIncreases], [1, 1]);
          expect(tester.getRect(commentaryButton), commentary);
        }
      });
    }
  }

  for (final width in [320.0, 430.0]) {
    testWidgets('phone shortcuts share one swipeable row at $width', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 780);
      addTearDown(tester.view.reset);
      final motion = FakeReaderTiltMotionSource(isSupported: true);
      final controller = ReaderTiltAutoScrollController(
        motionSource: motion,
        scrollTarget: CallbackReaderAutoScrollTarget(),
      );
      addTearDown(() async {
        controller.dispose();
        await motion.dispose();
      });
      var historyOpens = 0;
      var modeOpens = 0;
      var promises = 0;
      var lessons = 0;
      var tilt = 0;
      var larger = 0;
      Widget app() => MaterialApp(
        theme: buildAppTheme(
          AppThemeMode.sepia,
        ).copyWith(platform: defaultTargetPlatform),
        home: Scaffold(
          bottomNavigationBar: ViewerBottomBar(
            themeMode: AppThemeMode.sepia,
            onToggleThemeMode: () {},
            bookNumber: 1,
            interlinearEnabled: false,
            onToggleInterlinear: () {},
            onMode: () => modeOpens++,
            onMemory: () {},
            onPromises: () => promises++,
            onAdultLesson: () => lessons++,
            usePhoneShortcutLayout: true,
            onHistory: () => historyOpens++,
            onLibrary: () {},
            onDecreaseFont: () {},
            onIncreaseFont: () => larger++,
            tiltAutoScrollController: controller,
            onToggleTiltAutoScroll: () => tilt++,
            onOpenTiltAutoScrollSettings: () {},
            onCommentary: () {},
            canDecreaseFont: true,
            canIncreaseFont: true,
            backgroundColor: buildAppTheme(
              AppThemeMode.sepia,
            ).bottomAppBarTheme.color!,
          ),
        ),
      );
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      final lesson = find.byTooltip('Sabbath School Lesson');
      final promise = find.byType(PromisesButton);
      final history = find.byTooltip('History');
      final commentary = find.byTooltip('Commentary');
      final mode = find.byTooltip('Mode');
      final strip = find.byType(SingleChildScrollView);
      final library = find.byTooltip('eLibrary');
      final tiltButton = find.byTooltip('Tilt Auto-scroll');
      expect(strip, findsOneWidget);
      expect(
        tester.widget<SingleChildScrollView>(strip).scrollDirection,
        Axis.horizontal,
      );
      expect(tester.getSize(strip).height, 56);
      for (final button in [
        promise,
        lesson,
        commentary,
        library,
        tiltButton,
        mode,
      ]) {
        expect(tester.getCenter(button).dy, tester.getCenter(history).dy);
      }
      final fontSize = find.byTooltip('Font size');
      final orderedButtons = [
        history,
        fontSize,
        tiltButton,
        promise,
        commentary,
        lesson,
        library,
        mode,
      ];
      final buttonPositions = orderedButtons
          .map((button) => tester.getCenter(button).dx)
          .toList();
      expect(buttonPositions, orderedEquals([...buttonPositions]..sort()));
      await tester.tap(promise);
      expect(mode.hitTestable(), findsNothing);
      final next = find.byTooltip('Show more toolbar controls');
      final back = find.byTooltip('Show first toolbar controls');
      expect(next.hitTestable(), findsOneWidget);
      expect(back, findsNothing);
      await tester.tap(next);
      await tester.pump();
      await tester.tapAt(tester.getCenter(mode));
      expect(modeOpens, 0);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(mode);
      expect(modeOpens, 1);
      expect(mode.hitTestable(), findsOneWidget);
      expect(back.hitTestable(), findsOneWidget);
      expect(next, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(mode.hitTestable(), findsOneWidget);
      expect(back.hitTestable(), findsOneWidget);
      await tester.tap(back);
      await tester.pump();
      await tester.tapAt(tester.getCenter(history));
      expect(historyOpens, 0);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(history);
      expect(historyOpens, 1);
      expect(history.hitTestable(), findsOneWidget);
      expect(next.hitTestable(), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(history.hitTestable(), findsOneWidget);
      expect(next.hitTestable(), findsOneWidget);
      await tester.drag(strip, const Offset(-400, 0));
      await tester.pumpAndSettle();
      expect(mode.hitTestable(), findsOneWidget);
      await tester.ensureVisible(lesson);
      await tester.tap(lesson);
      await tester.ensureVisible(tiltButton);
      await tester.tap(tiltButton);
      expect([promises, lessons, tilt], [1, 1, 1]);
      await tester.ensureVisible(find.byTooltip('Font size'));
      await tester.tap(find.byTooltip('Font size'));
      await tester.pumpAndSettle();
      final plus = find.byTooltip('Increase font size');
      expect(tester.getSize(plus), const Size(44, 44));
      await tester.tap(plus);
      expect(larger, 1);
      expect(tester.takeException(), isNull);
    }, variant: TargetPlatformVariant(<TargetPlatform>{
      TargetPlatform.iOS,
      TargetPlatform.android,
    }));
  }
}
