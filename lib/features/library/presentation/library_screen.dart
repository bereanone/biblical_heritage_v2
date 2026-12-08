import '../data/library_reader_cover_profile.dart';
import 'watch_library_catalog.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../core/input/dictation_text_field.dart';
import '../../../core/bootstrap/library_root_service.dart';
import '../../../core/bootstrap/publisher_content.dart';
import '../../../core/bootstrap/development_runtime_overrides.dart';
import '../../../core/navigation/app_route_observer.dart';
import '../../../core/theme/app_settings_service.dart';
import '../../../core/theme/app_theme_mode.dart';
import '../data/library_catalog_service.dart';
import '../data/pioneer_cover_generator_service.dart';
import '../data/library_book_display_title.dart';
import '../data/library_item_availability.dart';
import '../data/library_item_retry_download_service.dart';
import '../data/library_recent_items.dart';
import '../data/top_shelf_downloads.dart';
import '../data/library_section_heuristics.dart';
import '../../utilities/data/pioneer_captured_html_import_availability_service.dart';
import '../../utilities/data/pioneer_captured_html_import_folder_service.dart';
import '../../journal/presentation/journal_screen.dart';
import '../../pdf/pdf_review.dart';
import 'library_book_reader_screen.dart';
import 'bundled_audio_status.dart';
import 'optional_library_download_card.dart';
import 'set_up_my_library_screen.dart';
import 'library_catalog_search_dialog.dart';
import 'library_item_open_guard.dart';
import 'library_navigation_tree.dart';
import 'library_font_scale.dart';
import 'library_media_filter.dart';
import 'library_unavailable_book_dialog.dart';
import '../../utilities/data/elibrary_setup_job.dart';
import '../../utilities/presentation/elibrary_download_indicator.dart';
import '../../utilities/presentation/elibrary_setup_screen.dart';
import '../../utilities/presentation/library_root_setup_screen.dart';

part 'library_screen_state.dart';
part 'library_screen_header.dart';
part 'library_screen_browser.dart';
part 'library_screen_toc.dart';
part 'library_screen_helpers.dart';

enum _LibraryTab { topShelf, books, recent }

enum _LibraryView { shelf, list }

enum _LibraryCoverSize {
  small('Small', 120),
  medium('Medium', 170),
  large('Large', 245);

  const _LibraryCoverSize(this.label, this.targetWidth);

  final String label;
  final double targetWidth;

  static _LibraryCoverSize fromSetting(String? value) =>
      values.where((size) => size.name == value).firstOrNull ?? medium;
}

typedef CapturedImportAvailabilityLoader =
    Future<PioneerCapturedHtmlAvailableImportReport> Function();

Future<PioneerCapturedHtmlAvailableImportReport>
_defaultCapturedImportAvailabilityLoader() {
  return PioneerCapturedHtmlImportAvailabilityService.instance.refresh();
}

Future<String?> _savedShelfFor(List<LibraryCatalogItem> items) =>
    AppSettingsService.instance.loadTopShelf(
      availableItemIds: items.map((item) => item.id).toSet(),
    );

List<String> _decodeShelfIds(String? raw) {
  try {
    return (jsonDecode(raw ?? '[]') as List)
        .whereType<String>()
        .toSet()
        .toList();
  } on Object {
    return [];
  }
}

Widget _buildDownloadBooks(BuildContext context) =>
    PublisherContent.instance.coreOnly
    ? const SetUpMyLibraryScreen()
    : const ELibrarySetupScreen();

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    super.key,
    this.onOpenBible,
    this.themeMode,
    this.onThemeChanged,
    this.capturedImportAvailabilityLoader,
    this.initialCapturedImportReport,
    this.compactSourcePane = false,
  });

  final bool compactSourcePane;
  final VoidCallback? onOpenBible;
  final AppThemeMode? themeMode;
  final ValueChanged<AppThemeMode>? onThemeChanged;
  final CapturedImportAvailabilityLoader? capturedImportAvailabilityLoader;
  final PioneerCapturedHtmlAvailableImportReport? initialCapturedImportReport;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}
