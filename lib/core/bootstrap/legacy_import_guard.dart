import 'dart:io';

import '../database/user_database.dart';
import 'library_root_service.dart';
import 'sandbox_bootstrap.dart';
import 'startup_coordinator.dart';

/// Decides whether importing older-app data could replace current study data.
///
/// The import path rebuilds user.db from the older file, so it is only safe
/// when there is provably no current v2 database. This check opens no
/// database and writes nothing: it only looks for files. Callers must hold
/// [UserDatabase.withExclusiveAccess] so nothing can create user.db between
/// this check and the import.
class LegacyImportGuard {
  const LegacyImportGuard._();

  static const blockedMessage =
      'Older data was not imported. Your current study data is unchanged.';

  /// Returns null when importing is safe, otherwise why it is blocked.
  static Future<String?> blockReason() async {
    try {
      if (UserDatabase.instance.hasOpenConnection) {
        return 'Your current study data is open on this device.';
      }
      final selection = await LibraryRootService.instance.loadSelection();
      if (selection.path != null) {
        final root = await LibraryRootService.instance
            .accessibleLibraryRootPath();
        if (root == null || !await Directory(root).exists()) {
          return 'The selected library folder is not available, so current '
              'study data could not be checked.';
        }
      }
      for (final path in await _currentDatabasePaths()) {
        for (final suffix in const ['', '-wal', '-journal']) {
          if (await File('$path$suffix').exists()) {
            return 'This device already has current study data. Importing '
                'older data would replace it.';
          }
        }
      }
      return null;
    } catch (error) {
      return 'Current study data could not be checked ($error).';
    }
  }

  /// Defense in depth at the point where the import used to delete user.db:
  /// throws instead of ever removing a current database.
  static Future<void> ensureNoCurrentDatabase() async {
    final reason = await blockReason();
    if (reason != null) {
      throw StateError('Legacy import stopped before any change: $reason');
    }
  }

  /// The decision screen again, with the reason shown. Nothing was changed,
  /// so the migration state and build acknowledgement stay as they were.
  static StartupSnapshot blockedSnapshot(String reason) => StartupSnapshot(
    phase: StartupPhase.legacyFoundWaitingForUser,
    message: blockedMessage,
    errorMessage: reason,
    importBlocked: true,
  );

  /// The selected-root database and the Documents copy that opening a
  /// missing user.db would seed from (`UserDatabase._ensureWritableUserDb`).
  static Future<Set<String>> _currentDatabasePaths() async => {
    await SandboxBootstrap.userDatabasePath(),
    await SandboxBootstrap.legacyV2UserDatabasePath(),
  };
}
