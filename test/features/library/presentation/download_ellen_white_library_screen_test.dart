import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:studybible2/core/bootstrap/library_root_native.dart';
import 'package:studybible2/core/bootstrap/library_root_service.dart';
import 'package:studybible2/core/bootstrap/local_settings_store.dart';
import 'package:studybible2/core/bootstrap/sandbox_bootstrap.dart';
import 'package:studybible2/core/database/elibrary_database.dart';
import 'package:studybible2/core/database/user_database.dart';
import 'package:studybible2/features/library/presentation/download_ellen_white_library_screen.dart';
import 'package:studybible2/features/utilities/data/elibrary_setup_job.dart';
import 'package:studybible2/features/utilities/data/elibrary_storage_policy.dart';
import 'package:studybible2/features/utilities/presentation/elibrary_download_indicator.dart';
import 'package:studybible2/features/utilities/presentation/elibrary_setup_screen.dart';

Future<void> _installPathProviderMocks({
  required Directory supportDir,
  required Directory documentsDir,
}) async {
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'getApplicationSupportDirectory':
            return supportDir.path;
          case 'getApplicationDocumentsDirectory':
            return documentsDir.path;
          case 'getTemporaryDirectory':
            return supportDir.path;
          case 'getLibraryDirectory':
            return supportDir.path;
        }
        return supportDir.path;
      });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory supportDir;
  late Directory documentsDir;
  late Directory libraryRootDir;

  setUp(() async {
    supportDir = await Directory.systemTemp.createTemp('dl_egw_support_');
    documentsDir = await Directory.systemTemp.createTemp('dl_egw_docs_');
    libraryRootDir = await Directory.systemTemp.createTemp('dl_egw_root_');
    LibraryRootService.instance.invalidateCachedSelection();
    await _installPathProviderMocks(
      supportDir: supportDir,
      documentsDir: documentsDir,
    );
    await LibraryRootService.instance.setLibraryRoot(path: libraryRootDir.path);
  });

  tearDown(() async {
    LibraryRootService.instance.invalidateCachedSelection();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await UserDatabase.instance.close();
    await ELibraryDatabase.instance.close();
    for (final dir in [supportDir, documentsDir, libraryRootDir]) {
      if (dir.existsSync()) await dir.delete(recursive: true);
    }
  });

  testWidgets('opens the choices with Ellen White EPUBs preselected', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: DownloadEllenWhiteLibraryScreen()),
    );
    await tester.runAsync(() async {
      await LibraryRootService.instance.loadSelection();
    });
    await tester.pump();

    expect(find.text('Download Books'), findsOneWidget);
    final setup = tester.widget<ELibrarySetupScreen>(
      find.byType(ELibrarySetupScreen),
    );
    expect(setup.selectAllEpubsInitially, isTrue);
    expect(find.text('Manage Storage'), findsNothing);
    expect(find.text('Refresh Status'), findsNothing);
    expect(find.textContaining('Index Now'), findsNothing);
  });

  test(
    'automatically uses private storage and preserves the existing database',
    () async {
      await LocalSettingsStore.instance.clearLibraryRoot();
      LibraryRootService.instance.invalidateCachedSelection();
      final oldPath = await SandboxBootstrap.legacyV2UserDatabasePath();
      final existing = File(oldPath);
      await existing.parent.create(recursive: true);
      await existing.writeAsString('existing study data');
      final selection = await LibraryRootService.instance.loadSelection();

      expect(selection.isDefaultAppManaged, isTrue);
      expect(selection.exists, isTrue);
      expect(selection.needsReconnect, isFalse);
      expect(await SandboxBootstrap.userDatabasePath(), oldPath);
      expect(await existing.readAsString(), 'existing study data');
    },
  );

  testWidgets('leaving and reopening download progress keeps one active job', (
    tester,
  ) async {
    final job = ELibrarySetupJob.instance;
    final gate = Completer<Map<String, Object?>>();
    const channel = MethodChannel('studybible/library_root');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final navigator = GlobalKey<NavigatorState>();
    var validationCalls = 0;

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: const Scaffold(body: ELibraryDownloadIndicator()),
      ),
    );
    expect(find.text('Downloading books'), findsNothing);
    unawaited(
      navigator.currentState!.push<void>(
        PageRouteBuilder(
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (_, _, _) => const ELibrarySetupScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    LibraryRootNative.debugUsesAndroidDocumentTree = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'validateAndroidLibraryTree');
      validationCalls++;
      return gate.future;
    });
    addTearDown(() {
      LibraryRootNative.debugUsesAndroidDocumentTree = null;
      messenger.setMockMethodCallHandler(channel, null);
    });

    Future<void> start() => job.start(
      selection: (
        installBooks: true,
        installDevotionals: false,
        installCommentaries: false,
        installMiscCollections: false,
        installPamphlets: false,
        installPeriodicals: false,
        installManuscriptReleases: false,
        installEpub: true,
        installPdf: false,
      ),
      storagePolicy: ELibraryStoragePolicy.saveSpace,
      migrateLegacy: false,
      prepareEllenWhiteLibrary: false,
    );
    final active = start();
    await start();
    await tester.pump();
    expect(validationCalls, 1);
    expect(find.text('Keep using the app'), findsOneWidget);
    await tester.tap(find.text('Keep using the app'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    expect(find.byType(ELibrarySetupScreen), findsNothing);
    expect(job.running, isTrue);
    expect(job.cancelled, isFalse);
    await tester.tap(find.text('Downloading books'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Keep using the app'), findsOneWidget);

    gate.complete({
      'authorized': false,
      'authorizationState': 'privateStorageUnavailable',
    });
    await active;
    await tester.pump();
    expect(job.running, isFalse);
    expect(job.needsRetry, isTrue);
  });
}
