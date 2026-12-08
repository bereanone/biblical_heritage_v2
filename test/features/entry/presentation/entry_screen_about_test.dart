import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:studybible2/core/app_info/app_version_info.dart';
import 'package:studybible2/core/theme/app_theme_mode.dart';
import 'package:studybible2/features/entry/presentation/entry_screen.dart';

void main() {
  testWidgets(
    'Android About shows the release build for a processor-specific APK',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      const channel = MethodChannel('studybible/app_info');
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'getReleaseBuildNumber');
        return 158;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
      });
      PackageInfo.setMockInitialValues(
        appName: 'Biblical Heritage',
        packageName: 'com.example.studybible2',
        version: '2.0.8',
        buildNumber: '2158',
        buildSignature: '',
      );

      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: EntryScreen(
            themeMode: AppThemeMode.sepia,
            onThemeChanged: (_) {},
          ),
        ),
      );

      await tester.tap(find.text('About'));
      await tester.pumpAndSettle();

      expect(find.text('About'), findsWidgets);
      expect(
        find.textContaining('Biblical Heritage #StudyBible\nVersion 2.0.8+158'),
        findsOneWidget,
      );
      expect(find.textContaining('2158'), findsNothing);
      expect(find.textContaining('Version 2.0\n'), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'older Android hosts can use their installed build number',
    (tester) async {
      const channel = MethodChannel('studybible/app_info');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => throw MissingPluginException(),
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      PackageInfo.setMockInitialValues(
        appName: 'Biblical Heritage',
        packageName: 'com.example.studybible2',
        version: '2.0.8',
        buildNumber: '2158',
        buildSignature: '',
      );
      expect(await AppVersionInfo.buildNumber(), '2158');
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
