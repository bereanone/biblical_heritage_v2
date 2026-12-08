import 'compact_library_reader_header.dart';
import 'library_selection_clipboard.dart';
import 'library_book_cover_page.dart';
import '../data/library_reader_cover_profile.dart';
import 'canonical_spoken_line.dart';
import 'canonical_contents_dialog.dart';
import 'library_reader_help.dart';
import '../../reader/presentation/reader_toolbar_strip.dart';
import '../../reader/presentation/highlight_render.dart';
import 'reader_paragraph_indent.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:path/path.dart' as p;
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../../core/database/elibrary_database.dart';
import '../../../core/database/study_bible_database.dart';
import '../../../core/bootstrap/local_settings_store.dart';
import '../../../core/bootstrap/library_root_service.dart';
import '../../../core/theme/app_theme_mode.dart';
import '../../../core/theme/app_settings_service.dart';
import '../data/canonical_activation.dart';
import '../data/library_catalog_service.dart';
import '../data/library_document_canonicalizer.dart';
import '../data/library_source_type.dart';
import '../data/library_document_models.dart';
import '../data/library_citation_links.dart';
import '../data/library_source_presentation.dart';
import '../data/library_document_assets.dart';
import '../data/library_document_repository.dart';
import '../data/elibrary_markup_repository.dart';
import '../data/library_reader_state_writer.dart';
import '../data/library_search_navigation_target.dart';
import '../../search/search_highlight_helper.dart';
import '../../journal/presentation/journal_screen.dart';
import 'canonical_local_image.dart';
import '../data/library_numbered_sections.dart';
import 'library_section_divider.dart';
import 'canonical_reader_image.dart';
import 'canonical_scroll_diagnostics.dart';
import 'elibrary_highlight_color_picker.dart';
import 'library_document_controller.dart';
import 'reader_tilt_autoscroll_controller.dart';
import 'reader_tilt_autoscroll_controls.dart';
import 'reader_tilt_motion_source.dart';
import 'reader_tilt_preferences.dart';
import 'speech_tilt_binding.dart';
import 'mac_reader_autoscroll_controller.dart';
import 'mac_reader_autoscroll_controls.dart';
import 'library_narration_media_controls.dart';
import 'library_speech_controls.dart';
import 'library_speech_scroll_follower.dart';
import 'library_navigation_tree.dart';
import 'library_verse_popup.dart';
import 'library_book_reader_selection_menu.dart';
import 'canonical_selection_tools.dart';
import '../../reader/presentation/tag_quick_apply_helper.dart';
import '../../journal/data/journal_repository.dart';
import '../../journal/presentation/study_location_notes.dart';
import '../../../core/navigation/app_route_observer.dart';
import '../../reader/presentation/tag_screen_launcher.dart';
import '../../reader/presentation/viewer_passage_models.dart';
import '../../reader/presentation/viewer_range_selection.dart';

/// Legacy developer override retained for proof-harness compatibility.
///
/// Production routing no longer depends on this value. Supported readable
/// documents always attempt canonical preparation and safely fall back when
/// preparation is unavailable.
const bool useCanonicalCaptureClipperReader = bool.fromEnvironment(
  'USE_CANONICAL_CAPTURECLIPPER_READER',
  defaultValue: false,
);

// Retained for proof-harness compatibility only.
const bool useCanonicalLibraryReader = useCanonicalCaptureClipperReader;

enum LibraryReaderImplementation { legacy, canonical }

LibraryReaderImplementation selectLibraryReaderImplementation({
  required bool featureEnabled,
  required bool canonicalComplete,
}) => featureEnabled && canonicalComplete
    ? LibraryReaderImplementation.canonical
    : LibraryReaderImplementation.legacy;

bool supportsCanonicalCaptureClipperReader(LibraryCatalogItem item) {
  if ((item.fileFormat ?? '').trim().toLowerCase() != 'html') return false;
  final sourceType = (item.sourceType ?? '').trim().toLowerCase();
  return sourceType.contains('captured_html') ||
      sourceType.contains('html_capture') ||
      sourceType.contains('pioneer_captured_html');
}

/// Whether normal production routing should attempt the canonical pipeline.
///
/// This is capability-based and deliberately independent of compile-time
/// rollout flags. The gate still falls back to the established reader when
/// preparation cannot produce a current, complete canonical generation.
bool supportsCanonicalDocumentReader(LibraryCatalogItem item) =>
    supportsCanonicalCaptureClipperReader(item) ||
    supportsCanonicalEpubReader(item);

bool shouldAttemptCanonicalDocumentReader({
  required LibraryCatalogItem item,
  bool routingEnabled = true,
}) => routingEnabled && supportsCanonicalDocumentReader(item);

bool shouldUseMacReaderAutoscroll({
  required bool isMacOS,
  required bool isProofHarness,
  bool? override,
}) => shouldUseSteadyReaderAutoscroll(
  isIOS: !isMacOS,
  isProofHarness: isProofHarness,
  override: override,
);

bool shouldUseSteadyReaderAutoscroll({
  required bool isIOS,
  bool isAndroid = false,
  required bool isProofHarness,
  bool? override,
}) => override ?? (!isIOS && !isAndroid && !isProofHarness);

bool canonicalReaderNeedsNarrationController({
  required bool steadyScrolling,
  required bool isIOS,
  required bool isAndroid,
}) => steadyScrolling || isIOS || isAndroid;

bool canonicalReaderSupportsLink(String sourceHref, String href) =>
    href.startsWith('studybible-citation:') ||
    resolveLibrarySourceLinkPath(sourceHref, href) != null;

String? canonicalVisibleReaderSubtitle(LibraryDocumentLocation? location) {
  final heading =
      location?.navigationLabel ?? location?.heading?.plainText.trim() ?? '';
  if (heading.isNotEmpty) return heading;
  final sectionTitle = location?.sectionTitle?.trim() ?? '';
  if (sectionTitle.isEmpty) return null;
  final normalized = sectionTitle.toLowerCase().replaceAll(
    RegExp(r'[^a-z]'),
    '',
  );
  const hiddenProvenance = <String>{
    'capture',
    'capturedhtml',
    'captureclipper',
    'importedhtml',
    'html',
  };
  return hiddenProvenance.contains(normalized) ? null : sectionTitle;
}

@visibleForTesting
bool canonicalSavedOrderIsSubstantive({
  required int savedOrder,
  required int? openingOrder,
}) => openingOrder == null || savedOrder >= openingOrder;

({Color background, Color foreground}) canonicalReaderPalette(
  ThemeData theme,
  AppThemeMode mode,
) => mode == AppThemeMode.night
    ? (background: const Color(0xFF0B0D11), foreground: const Color(0xFFF7F1E5))
    : (
        background: theme.scaffoldBackgroundColor,
        foreground: theme.colorScheme.onSurface,
      );

String? canonicalInlineReferenceCode(
  LibraryDocumentBlock block, {
  required bool visible,
}) {
  final continuation = libraryContinuationDisplayCode(
    metadata: block.formatted.metadata,
    visible: visible,
  );
  if (continuation != null) return continuation;
  if (!visible ||
      block.isHeading ||
      block.blockType == LibraryDocumentBlockType.image ||
      block.blockType == LibraryDocumentBlockType.horizontalRule) {
    return null;
  }
  final code = block.sourceRefcode?.trim() ?? '';
  if (code.isEmpty || block.plainText.contains(code)) return null;
  return code;
}

// Search emphasis creates child spans; attach the link to every text leaf so
// taps keep working across search and annotation formatting boundaries.
TextSpan _linkedCanonicalSpan(
  TextSpan span,
  GestureRecognizer recognizer,
) => TextSpan(
  text: span.text,
  style: span.style,
  recognizer: recognizer,
  mouseCursor: SystemMouseCursors.click,
  semanticsLabel: span.semanticsLabel,
  locale: span.locale,
  spellOut: span.spellOut,
  children: span.children
      ?.map(
        (child) =>
            child is TextSpan ? _linkedCanonicalSpan(child, recognizer) : child,
      )
      .toList(),
);

@visibleForTesting
List<InlineSpan> canonicalMarginNoteTextSpans({
  required String text,
  required TextStyle bodyStyle,
  required TextStyle linkStyle,
  GestureRecognizer? Function(String href)? linkRecognizer,
  bool Function(String book, String locator)? citationResolves,
}) {
  return [
    for (final node in linkLibraryCitations([
      <String, Object?>{'type': 'text', 'text': text},
    ], resolves: citationResolves))
      if ((node['text']?.toString() ?? '').isNotEmpty)
        TextSpan(
          text: node['text']?.toString() ?? '',
          style: node['link'] == null ? bodyStyle : linkStyle,
          recognizer: node['link'] == null
              ? null
              : linkRecognizer?.call(node['link']!.toString()),
          mouseCursor: node['link'] == null ? null : SystemMouseCursors.click,
        ),
  ];
}

// Verified pairs in the managed Cross and Its Shadow EPUB. The second
// number is an editorial chapter counter, kept in the source text so stored
// selection, annotation and recorded-audio offsets continue to line up.
const _cisChapterNoteCounters = {
  '78': '23',
  '86': '5',
  '154': '20',
  '280': '8',
  '542': '29',
  '548': '2',
  '570': '1',
  '615': '4',
  '633': '22',
  '702': '22',
  '752': '11',
  '753': '12',
  '773': '12',
  '774': '13',
  '805': '15',
  '898': '4',
  '905': '11',
};

const _greatControversy1911ItemId =
    'library_item_research_epubs_egw_egw_books_en_gc_epub';
final _greatControversyEndnoteLink = RegExp(r'#note_(\d+)$');

final _cisNoteLink = RegExp(
  r'^(?:footnotes\.xhtml#footnote|chapter-\d+\.xhtml#footnote-ref)(\d+)$',
);

List<InlineSpan> canonicalInlineTextSpans({
  required LibraryDocumentBlock block,
  required LibraryFormattedContent formatted,
  required TextStyle bodyStyle,
  required TextStyle referenceStyle,
  required bool showReferenceCode,
  List<String> highlightTerms = const <String>[],
  List<ElibraryMarkupRecord> markups = const [],
  GestureRecognizer? Function(String href)? linkRecognizer,
  bool Function(String book, String locator)? citationResolves,
  bool isNightMode = false,
  Color? readerBackground,
}) {
  final spans = <InlineSpan>[];
  final isCrossAndItsShadow =
      block.libraryItemId ==
      'library_item_research_pioneer_stephen_nelson_haskell_CIS';
  String? nextNoteCounter;
  var offset = 0;
  final validMarkups = markups
      .where(
        (m) =>
            m.deletedAt == null &&
            m.startBlockIndex == 0 &&
            m.endBlockIndex == 0 &&
            m.startCharOffset >= 0 &&
            m.endCharOffset <= block.plainText.length &&
            m.endCharOffset > m.startCharOffset &&
            block.plainText.substring(m.startCharOffset, m.endCharOffset) ==
                m.selectedTextSnapshot,
      )
      .toList();
  // Older accepted generations can gain new citation support without a
  // content migration. Existing authored links and all text stay intact.
  for (final node in linkLibraryCitations(
    restoreLibraryInlineBoundaryWhitespace(
      plainText: block.plainText,
      nodes: formatted.nodes,
    ),
    resolves: citationResolves,
  )) {
    final text = node['type'] == 'line_break'
        ? '\n'
        : node['text']?.toString() ?? '';
    final marks = (node['marks'] as List<Object?>? ?? const <Object?>[])
        .map((value) => value.toString())
        .toSet();
    final href = node['link']?.toString();
    final noteNumber = isCrossAndItsShadow && href != null
        ? _cisNoteLink.firstMatch(href)?.group(1)
        : null;
    final isNoteMarker = noteNumber != null && text.trim() == noteNumber;
    final gcNoteNumber =
        block.libraryItemId == _greatControversy1911ItemId && href != null
        ? _greatControversyEndnoteLink.firstMatch(href)?.group(1)
        : null;
    final isGcNote = gcNoteNumber != null && text.trim() == gcNoteNumber;
    final counter = nextNoteCounter;
    final hiddenCounter = counter == null || href != null
        ? null
        : RegExp(
            '$counter(?![\\w:])',
          ).matchAsPrefix(text, text.length - text.trimLeft().length);
    nextNoteCounter = isNoteMarker && href!.startsWith('footnotes.xhtml#')
        ? _cisChapterNoteCounters[noteNumber]
        : null;
    final recognizer = href == null ? null : linkRecognizer?.call(href);
    final inlineScale = node['relative_font_scale'];
    final nodeStyle = bodyStyle.copyWith(
      fontSize:
          inlineScale is num &&
              inlineScale.isFinite &&
              bodyStyle.fontSize != null
          ? bodyStyle.fontSize! * inlineScale.clamp(0.7, 2.0)
          : null,
      fontWeight: marks.contains('bold') ? FontWeight.w700 : null,
      fontStyle: marks.contains('italic') ? FontStyle.italic : null,
      decoration: marks.contains('underline') || recognizer != null
          ? TextDecoration.underline
          : null,
      letterSpacing: isGcNote ? 1.2 : null,
      fontFeatures: isGcNote || (!isNoteMarker && marks.contains('superscript'))
          ? const <FontFeature>[FontFeature.superscripts()]
          : marks.contains('subscript')
          ? const <FontFeature>[FontFeature.subscripts()]
          : null,
    );
    final boundaries = <int>{
      0,
      text.length,
      if (hiddenCounter != null) ...[hiddenCounter.start, hiddenCounter.end],
    };
    for (final markup in validMarkups) {
      boundaries.add((markup.startCharOffset - offset).clamp(0, text.length));
      boundaries.add((markup.endCharOffset - offset).clamp(0, text.length));
    }
    final sorted = boundaries.toList()..sort();
    for (var i = 1; i < sorted.length; i++) {
      final first = sorted[i - 1], last = sorted[i];
      if (first == last) continue;
      if (hiddenCounter != null &&
          first >= hiddenCounter.start &&
          last <= hiddenCounter.end) {
        spans.add(
          TextSpan(
            text: text.substring(first, last),
            semanticsLabel: '',
            style: const TextStyle(
              fontSize: 0,
              letterSpacing: 0,
              wordSpacing: 0,
              color: Colors.transparent,
            ),
          ),
        );
        continue;
      }
      var style = nodeStyle;
      for (final markup in validMarkups) {
        if (markup.startCharOffset >= offset + last ||
            markup.endCharOffset <= offset + first) {
          continue;
        }
        if (markup.markupType == ElibraryMarkupRepository.underlineType) {
          style = style.copyWith(
            decoration: TextDecoration.combine([
              if (style.decoration != null) style.decoration!,
              TextDecoration.underline,
            ]),
          );
        } else if (markup.isHighlight) {
          final hex = markup.color.replaceFirst('#', '');
          final value = int.tryParse(
            hex.length == 6 ? 'FF$hex' : hex,
            radix: 16,
          );
          if (value != null) {
            final renderSpec = resolveHighlightRender(
              Color(value),
              isNightMode,
              layerType: HighlightLayerType.savedRange,
              readerBackground: readerBackground,
            );
            style = style.copyWith(
              backgroundColor: renderSpec.backgroundColor,
              color: renderSpec.textColor,
            );
          }
        }
      }
      final slice = text.substring(first, last);
      final part = highlightTerms.isEmpty
          ? TextSpan(text: slice, style: style)
          : TextSpan(
              children: buildHighlightedSearchSpans(
                slice,
                highlightTerms,
                baseStyle: style,
              ),
            );
      spans.add(
        recognizer == null ? part : _linkedCanonicalSpan(part, recognizer),
      );
    }
    offset += text.length;
  }
  final code = canonicalInlineReferenceCode(block, visible: showReferenceCode);
  if (code != null) spans.add(TextSpan(text: ' $code', style: referenceStyle));
  return spans;
}

/// The heading the reader is currently inside of: the last heading in
/// document order at or before [currentOrder]. Returns `null` if
/// [currentOrder] falls before every heading (e.g. still in front matter).
@visibleForTesting
LibraryDocumentBlock? canonicalContentsCurrentHeading({
  required List<LibraryDocumentBlock> headings,
  required int currentOrder,
}) {
  LibraryDocumentBlock? currentHeading;
  for (final heading in headings) {
    if (heading.displayOrder > currentOrder) break;
    currentHeading = heading;
  }
  return currentHeading;
}

@visibleForTesting
Map<String, int> canonicalContentsHeadingDepths({
  required List<LibraryDocumentBlock> headings,
  required List<LibraryCatalogNavigationItem> navigationItems,
}) {
  int localDepth(LibraryDocumentBlock heading) => switch (heading.headingRole) {
    'section' => 1,
    'minor' => 2,
    _ => 0,
  };

  if (navigationItems.isEmpty) {
    return <String, int>{
      for (final heading in headings) heading.id: localDepth(heading),
    };
  }

  bool isSupportEntry(LibraryCatalogNavigationItem item) =>
      switch (item.contentKind?.trim().toLowerCase()) {
        'cover' ||
        'title_page' ||
        'about' ||
        'copyright' ||
        'foreword' ||
        'introduction' => true,
        _ => false,
      };

  final tree = buildLibraryNavigationTree(navigationItems);
  final navigationDepths = <String, int>{};
  void visit(List<LibraryCatalogNavigationItem> items, int depth) {
    for (final item in items) {
      final supportEntry = isSupportEntry(item);
      if (!supportEntry) navigationDepths[item.id] = depth;
      visit(
        tree.childrenByParent[item.id] ?? const [],
        supportEntry ? depth : depth + 1,
      );
    }
  }

  visit(tree.childrenByParent[null] ?? const [], 0);

  final usableItems = tree.items
      .where((item) => navigationDepths.containsKey(item.id))
      .toList(growable: false);
  final itemsByHref = <String, List<LibraryCatalogNavigationItem>>{};
  final itemsByLabel = <String, List<LibraryCatalogNavigationItem>>{};
  for (final item in usableItems) {
    final href = item.href?.trim() ?? '';
    if (href.isNotEmpty) {
      itemsByHref
          .putIfAbsent(normalizeLibrarySourceHref(href), () => [])
          .add(item);
    }
    final label = _normalizeCanonicalContentsLabel(item.label);
    if (label.isNotEmpty) itemsByLabel.putIfAbsent(label, () => []).add(item);
  }

  final result = <String, int>{};
  for (final heading in headings) {
    LibraryCatalogNavigationItem? match;
    final sourceHref = heading.sourceHref?.trim() ?? '';
    if (sourceHref.isNotEmpty) {
      final hrefMatches = itemsByHref[normalizeLibrarySourceHref(sourceHref)];
      if (hrefMatches != null && hrefMatches.isNotEmpty) {
        final headingLabel = _normalizeCanonicalContentsLabel(
          heading.plainText,
        );
        match = hrefMatches.firstWhere(
          (item) =>
              _normalizeCanonicalContentsLabel(item.label) == headingLabel,
          orElse: () => hrefMatches.first,
        );
      }
    }
    if (match == null) {
      final labelMatches =
          itemsByLabel[_normalizeCanonicalContentsLabel(heading.plainText)];
      if (labelMatches != null && labelMatches.isNotEmpty) {
        match = labelMatches.first;
      }
    }
    result[heading.id] =
        (match == null ? 0 : navigationDepths[match.id] ?? 0) +
        localDepth(heading);
  }
  return result;
}

String _normalizeCanonicalContentsLabel(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

class CanonicalReaderPreparation {
  const CanonicalReaderPreparation({
    required this.repository,
    required this.sourceRoot,
    this.loadEmbeddedImage,
  });

  final LibraryDocumentRepository repository;
  final Directory sourceRoot;
  final Future<File?> Function(String)? loadEmbeddedImage;
}

typedef CanonicalReaderPrepare =
    Future<CanonicalReaderPreparation?> Function(LibraryCatalogItem item);

/// Repairs only the proven legacy ZIP-as-text failure, not accepted prose.
Future<bool> _hasLegacyZipText(
  LibraryDocumentRepository repository,
  String itemId,
  File source,
) async {
  final rows = await repository.db.query(
    'library_document_blocks',
    columns: ['plain_text'],
    where: 'library_item_id = ?',
    whereArgs: [itemId],
    orderBy: 'display_order',
    limit: 3,
  );
  final zipText = rows.any((row) {
    final text = (row['plain_text']?.toString() ?? '').trimLeft();
    return text.startsWith('PK\u0003\u0004') ||
        (text.startsWith('PK') &&
            (text.contains('mimetype') || text.contains('META-INF/')));
  });
  return zipText &&
      await source.exists() &&
      librarySourceIsEpub(await source.readAsBytes(), path: source.path);
}

Future<CanonicalReaderPreparation?> prepareCanonicalCaptureClipperReader(
  LibraryCatalogItem item,
) async {
  if (!supportsCanonicalCaptureClipperReader(item)) return null;
  final relativePath = item.relativePath.trim();
  if (relativePath.isEmpty) return null;
  final rootPath =
      (await LibraryRootService.instance.accessibleLibraryRootPath())?.trim();
  if (rootPath == null || rootPath.isEmpty) return null;
  final resolvedPath = await LibraryRootService.instance.resolveRelativePath(
    relativePath: relativePath,
    rootPath: rootPath,
  );
  final source = File(resolvedPath);
  final db = await ELibraryDatabase.instance.database;
  final repository = LibraryDocumentRepository(db);
  final repairZipText = await _hasLegacyZipText(repository, item.id, source);
  if (await repository.isComplete(item.id) && !repairZipText) {
    return CanonicalReaderPreparation(
      repository: repository,
      sourceRoot: source.parent,
      loadEmbeddedImage: await LibraryDocumentAssets.openReaderImages(
        db: db,
        itemId: item.id,
        libraryRoot: Directory(rootPath),
      ),
    );
  }
  if (!await source.exists()) return null;
  final outcome = await CanonicalActivation.activate(
    db: db,
    libraryItemId: item.id,
    source: source,
    force: repairZipText,
  );
  if (!outcome.isReady) return null;
  return CanonicalReaderPreparation(
    repository: LibraryDocumentRepository(db),
    sourceRoot: source.parent,
    loadEmbeddedImage: await LibraryDocumentAssets.openReaderImages(
      db: db,
      itemId: item.id,
      libraryRoot: Directory(rootPath),
    ),
  );
}

/// Legacy developer override retained for proof-harness compatibility.
///
/// Production routing is capability-based and does not consult this value.
const bool useCanonicalEpubReader = bool.fromEnvironment(
  'USE_CANONICAL_EPUB_READER',
  defaultValue: false,
);

/// General capability/provenance eligibility for routing a real downloaded
/// EPUB through the canonical database-backed reader. Deliberately not a
/// hardcoded per-title allowlist: any EPUB that is (a) actually an EPUB, (b)
/// downloaded via the official managed pipeline, and (c) physically stored
/// under one of the app's recognized managed EGW folders is *eligible* to
/// attempt canonical routing. Eligibility alone does not mean the book opens
/// canonically — [prepareCanonicalEpubReader] still requires a validated,
/// activated canonical generation (see [LibraryDocumentRepository.isCurrentComplete])
/// before it ever routes away from the legacy reader, so a failed or
/// not-yet-indexed EPUB always keeps its existing fallback behavior.
bool supportsCanonicalEpubReader(LibraryCatalogItem item) {
  if ((item.fileFormat ?? '').trim().toLowerCase() != 'epub') return false;
  // The canonical reader is the EPUB reader. Provenance must not choose a
  // second rendering/navigation model. Failed EPUB preparation is reported
  // explicitly, while the source and prior accepted content remain intact.
  return item.relativePath.trim().isNotEmpty;
}

/// Canonicalizes (if needed) and prepares a real downloaded EPUB for the
/// canonical reader. If the canonical generation is already complete, the
/// EPUB archive is never even checked for existence — the book must open
/// independently of it, since the storage policy may have already removed
/// it. Only reaches for the EPUB file when a (re)canonicalization is
/// actually required, and only applies the storage policy immediately after
/// a freshly validated + activated import.
Future<CanonicalReaderPreparation?> prepareCanonicalEpubReader(
  LibraryCatalogItem item,
) async {
  if (!supportsCanonicalEpubReader(item)) return null;
  final relativePath = item.relativePath.trim();
  if (relativePath.isEmpty) return null;
  final rootPath =
      (await LibraryRootService.instance.accessibleLibraryRootPath())?.trim();
  if (rootPath == null || rootPath.isEmpty) return null;
  final resolvedPath = await LibraryRootService.instance.resolveRelativePath(
    relativePath: relativePath,
    rootPath: rootPath,
  );
  final source = File(resolvedPath);

  final db = await ELibraryDatabase.instance.database;
  final repository = LibraryDocumentRepository(db);
  // Version upgrades are explicit maintenance. A read must not replace
  // accepted content or move saved selections simply because code changed.
  final alreadyComplete = await repository.isComplete(item.id);
  final repairZipText = await _hasLegacyZipText(repository, item.id, source);
  if (!alreadyComplete || repairZipText) {
    if (!await source.exists()) return null;
    final outcome = await CanonicalActivation.activate(
      db: db,
      libraryItemId: item.id,
      source: source,
      force: repairZipText,
      applyStoragePolicy: true,
      rootPath: rootPath,
    );
    if (!outcome.isReady) return null;
  }

  final assetDirectory = Directory(
    p.join(source.parent.path, '_canonical_assets', item.id),
  );
  return CanonicalReaderPreparation(
    repository: repository,
    sourceRoot: await assetDirectory.exists() ? assetDirectory : source.parent,
    loadEmbeddedImage: await LibraryDocumentAssets.openReaderImages(
      db: db,
      itemId: item.id,
      libraryRoot: Directory(rootPath),
    ),
  );
}

/// Dispatcher used as the default `prepare` for [CanonicalLibraryReaderGate]:
/// tries CaptureClipper first, then managed EPUB preparation.
Future<CanonicalReaderPreparation?> prepareCanonicalDocumentReader(
  LibraryCatalogItem item,
) async {
  final captureClipper = await prepareCanonicalCaptureClipperReader(item);
  if (captureClipper != null) return captureClipper;
  return prepareCanonicalEpubReader(item);
}

class CanonicalLibraryReaderGate extends StatefulWidget {
  const CanonicalLibraryReaderGate({
    super.key,
    required this.item,
    required this.legacyBuilder,
    this.themeMode,
    this.prepare = prepareCanonicalDocumentReader,
    this.onThemeChanged,
    this.actionsBuilder,
    this.macosAutoscroll,
    this.onBack,
    this.backLabel,
    this.onSearch,
    this.onLibrary,
    this.searchTarget,
    this.highlightTerms = const <String>[],
    this.embeddedInJournal = false,
  });

  final LibraryCatalogItem item;
  final WidgetBuilder legacyBuilder;
  final AppThemeMode? themeMode;
  final CanonicalReaderPrepare prepare;
  final ValueChanged<AppThemeMode>? onThemeChanged;
  final List<Widget> Function(BuildContext context)? actionsBuilder;
  final bool? macosAutoscroll;
  final VoidCallback? onBack;
  final String? backLabel;
  final VoidCallback? onSearch;
  final VoidCallback? onLibrary;
  final LibrarySearchNavigationTarget? searchTarget;
  final List<String> highlightTerms;
  final bool embeddedInJournal;

  @override
  State<CanonicalLibraryReaderGate> createState() =>
      _CanonicalLibraryReaderGateState();
}

class _CanonicalLibraryReaderGateState
    extends State<CanonicalLibraryReaderGate> {
  late final Future<CanonicalReaderPreparation?> _preparation;

  @override
  void initState() {
    super.initState();
    _preparation = widget.prepare(widget.item).catchError((
      Object error,
      StackTrace stackTrace,
    ) {
      debugPrint('Canonical reader preparation failed; using legacy: $error');
      return null;
    });
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<CanonicalReaderPreparation?>(
        future: _preparation,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return Scaffold(
              appBar: AppBar(
                leading: BackButton(
                  onPressed: widget.onLibrary ?? widget.onBack,
                ),
                title: Text(widget.item.displayTitle),
              ),
              body: const Center(child: CircularProgressIndicator()),
            );
          }
          final preparation = snapshot.data;
          if (preparation == null) {
            // EPUB Contents and rendering must never fall back to the legacy
            // reader: it builds both from separate models and can silently
            // open a valid-looking but wrong section. Capture/html retains
            // its historical fallback while EPUB reports preparation failure
            // explicitly, preserving correctness over a misleading route.
            if (supportsCanonicalEpubReader(widget.item)) {
              final goBack = widget.onBack ?? () => Navigator.of(context).pop();
              return Scaffold(
                appBar: AppBar(
                  leading: BackButton(onPressed: goBack),
                  title: const Text('Unable to Open Book'),
                ),
                body: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'This book could not be prepared for reading. Its '
                          'source file may need to be re-downloaded.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 20),
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          alignment: WrapAlignment.center,
                          children: [
                            if (widget.onLibrary != null)
                              OutlinedButton(
                                onPressed: widget.onLibrary,
                                child: const Text('Back to Library'),
                              ),
                            FilledButton(
                              onPressed: goBack,
                              child: const Text('Go Back'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }
            return widget.legacyBuilder(context);
          }
          return CanonicalLibraryReaderScreen(
            item: widget.item,
            repository: preparation.repository,
            themeMode: widget.themeMode,
            sourceRoot: preparation.sourceRoot,
            loadEmbeddedImage: preparation.loadEmbeddedImage,
            onThemeChanged: widget.onThemeChanged,
            actionsBuilder: widget.actionsBuilder,
            macosAutoscroll: widget.macosAutoscroll,
            onBack: widget.onBack,
            backLabel: widget.backLabel,
            onSearch: widget.onSearch,
            onLibrary: widget.onLibrary,
            searchTarget: widget.searchTarget,
            highlightTerms: widget.highlightTerms,
            embeddedInJournal: widget.embeddedInJournal,
          );
        },
      );
}

class CanonicalLibraryReaderScreen extends StatefulWidget {
  const CanonicalLibraryReaderScreen({
    super.key,
    required this.item,
    required this.repository,
    this.themeMode,
    this.motionSource,
    this.sourceRoot,
    this.loadEmbeddedImage,
    this.proofLabel,
    this.diagnostics,
    this.onThemeChanged,
    this.actionsBuilder,
    this.macosAutoscroll,
    this.onBack,
    this.backLabel,
    this.onSearch,
    this.onLibrary,
    this.searchTarget,
    this.highlightTerms = const <String>[],
    this.embeddedInJournal = false,
  });
  final LibraryCatalogItem item;
  final LibraryDocumentRepository repository;
  final AppThemeMode? themeMode;
  final ReaderTiltMotionSource? motionSource;
  final Directory? sourceRoot;
  final Future<File?> Function(String)? loadEmbeddedImage;
  final String? proofLabel;
  final CanonicalScrollDiagnostics? diagnostics;
  final ValueChanged<AppThemeMode>? onThemeChanged;
  final List<Widget> Function(BuildContext context)? actionsBuilder;
  final bool? macosAutoscroll;
  final VoidCallback? onBack;
  final String? backLabel;
  final VoidCallback? onSearch;
  final VoidCallback? onLibrary;
  final LibrarySearchNavigationTarget? searchTarget;
  final List<String> highlightTerms;
  final bool embeddedInJournal;

  @override
  State<CanonicalLibraryReaderScreen> createState() =>
      _CanonicalLibraryReaderScreenState();
}

/// Development/test-only entry point. Its repository and source root must be
/// injected, so it cannot accidentally open the installed library database.
class CanonicalSspProofHarness extends StatelessWidget {
  const CanonicalSspProofHarness({
    super.key,
    required this.item,
    required this.repository,
    required this.sourceRoot,
    this.motionSource,
    this.diagnostics,
  });

  final LibraryCatalogItem item;
  final LibraryDocumentRepository repository;
  final Directory sourceRoot;
  final ReaderTiltMotionSource? motionSource;
  final CanonicalScrollDiagnostics? diagnostics;

  @override
  Widget build(BuildContext context) => CanonicalLibraryReaderScreen(
    item: item,
    repository: repository,
    sourceRoot: sourceRoot,
    proofLabel: 'CANONICAL SSP PROOF',
    motionSource: motionSource,
    diagnostics: diagnostics,
  );
}

class _CanonicalLibraryReaderScreenState
    extends State<CanonicalLibraryReaderScreen>
    with WidgetsBindingObserver, RouteAware {
  late final LibraryDocumentController _controller;
  late final Future<void> _documentReady;
  final CallbackReaderAutoScrollTarget _scrollTarget =
      CallbackReaderAutoScrollTarget();
  late final ReaderTiltAutoScrollController _autoScroll;
  final ReaderTiltPreferencesStore _tiltPreferencesStore =
      const ReaderTiltPreferencesStore();
  MacReaderAutoScrollController? _macAutoScroll;
  late final bool _usesMacAutoscroll;
  final FocusNode _readerFocusNode = FocusNode(
    debugLabel: 'canonical-reader-keyboard-focus',
  );
  bool _readerShortcutsSuspended = false;
  int _lastMacStatusRevision = 0;
  LibraryDocumentLocation? _location;
  Timer? _visibleThrottle;
  Timer? _positionSaveTimer;
  Future<void> _positionSave = Future<void>.value();
  int _latestVisibleOrder = 0;
  int? _pendingNavigationOrder;
  int _navigationRequestRevision = 0;
  final _paragraphPlaybackKey = GlobalKey<LibrarySpeechControlsState>();
  String? _selectedRecordedCursor;
  String? _sourceLinkTargetBlockId;
  String? _spokenBlockId;
  String? _spokenMarginNotesBlockId;
  double _fontScale = 1;
  bool _showRefCodes = false;
  bool Function(String book, String locator)? _citationResolves;
  int? _initialSearchOrder;
  int? _contentsJumpOrder;
  bool _searchTargetPositioned = false;
  int _explicitTargetMountRevision = 0;
  LibraryDocumentBlock? _selectedMarkupBlock;
  TextSelection? _selectedMarkupRange;
  Map<String, List<ElibraryMarkupRecord>> _canonicalHighlights =
      const <String, List<ElibraryMarkupRecord>>{};
  late final _studyLocations = LibraryStudyLocations(
    widget.item.id,
    widget.item.relativePath,
  );
  PageRoute<dynamic>? _studyRoute;

  void _studyMarkersChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && route != _studyRoute) {
      appRouteObserver.unsubscribe(this);
      _studyRoute = route;
      appRouteObserver.subscribe(this, route);
    }
  }

  @override
  void didPopNext() => unawaited(_studyLocations.reload());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = LibraryDocumentController(
      libraryItemId: widget.item.id,
      repository: widget.repository,
      // ScrollablePositionedList lays unloaded rows out at zero height. If a
      // previously measured variable-height row is evicted while the reader
      // remains mounted, the sliver geometry collapses behind the viewport
      // and the page visibly jumps/flashes. Keep blocks once measured for
      // this reader session; disposal still releases the complete cache.
      preserveLoadedGeometry: true,
    );
    _autoScroll = ReaderTiltAutoScrollController(
      motionSource: widget.motionSource ?? PlatformReaderTiltMotionSource(),
      scrollTarget: _scrollTarget,
    );
    _tiltPreferencesStore.load().then((value) {
      if (mounted) _autoScroll.updatePreferences(value, showBanner: false);
    });
    _usesMacAutoscroll = shouldUseSteadyReaderAutoscroll(
      isIOS: Platform.isIOS,
      isAndroid: Platform.isAndroid,
      isProofHarness: widget.proofLabel != null,
      override: widget.macosAutoscroll,
    );
    // Mobile narration needs its controller even when pixel scrolling is off.
    final needsNarrationController = canonicalReaderNeedsNarrationController(
      steadyScrolling: _usesMacAutoscroll,
      isIOS: Platform.isIOS,
      isAndroid: Platform.isAndroid,
    );
    final usesNarrationOnly = !_usesMacAutoscroll && needsNarrationController;
    if (needsNarrationController) {
      _macAutoScroll = MacReaderAutoScrollController(
        scrollTarget: _scrollTarget,
        narrationControlsPacing:
            Platform.isMacOS || Platform.isAndroid || usesNarrationOnly,
      )..addListener(_macAutoscrollChanged);
      AppSettingsService.instance.loadMacAutoscrollPreferences().then((value) {
        if (mounted) _macAutoScroll?.updatePreferences(value);
      });
    }
    _documentReady = _initializeAtSearchTarget();
    LocalSettingsStore.instance
        .loadLibraryReaderShowRefCodes()
        .then((value) {
          if (mounted) setState(() => _showRefCodes = value);
        })
        .catchError((Object _) {});
    _loadCanonicalHighlights();
    _studyLocations.addListener(_studyMarkersChanged);
    unawaited(_studyLocations.reload());
    AppSettingsService.instance.loadViewerFontScale().then((value) {
      if (mounted) setState(() => _fontScale = value.clamp(.75, 2.0));
    });
    unawaited(_loadCitationResolver());
  }

  // Loaded once per reader session, app-wide: every detected reference is
  // checked against this before it is ever underlined, so a reference that
  // cannot resolve in the popup is never shown as if it could.
  Future<void> _loadCitationResolver() async {
    try {
      final db = StudyBibleDatabase.instance;
      final books = await db.loadBooks();
      final verseCounts = await db.loadVerseCounts();
      if (!mounted) return;
      setState(() {
        _citationResolves = (book, locator) =>
            libraryCitationResolves(book, locator, books, verseCounts);
      });
    } catch (error) {
      // Fail closed: keep the book readable without underlining citations
      // that cannot be proven resolvable in the installed Bible.
      debugPrint('Canonical citation resolver unavailable: $error');
      if (mounted) setState(() => _citationResolves = (_, _) => false);
    }
  }

  // The list only reports `_latestVisibleOrder` reactively, once its scroll
  // position listener fires after layout. Setting it here too, as soon as
  // the reader's opening/saved/search-target position is decided, means a
  // toolbar action (Contents, jump-to-heading) taken before that first
  // listener callback still reflects where the reader is actually about to
  // land, rather than the field's stale `0` default.
  void _setInitialSearchOrder(int order) {
    _initialSearchOrder = order;
    _latestVisibleOrder = order;
  }

  Future<void> _initializeAtSearchTarget() async {
    final target = widget.searchTarget;
    if (target == null) {
      debugPrint(
        'default_open_resolution_started workId=${widget.item.id} '
        'sourceEditionId=${widget.item.sourceWorkId ?? widget.item.id}',
      );
      final savedAnchor = widget.item.anchorId ?? '';
      final savedOrder = widget.item.lastOpened == null
          ? null
          : savedAnchor.startsWith('canonical:')
          ? await widget.repository.displayOrderForBlockId(
              widget.item.id,
              savedAnchor.substring('canonical:'.length),
            )
          : widget.item.paragraphIndex;
      final openingOrder = await widget.repository.openingDisplayOrder(
        widget.item.id,
        bookTitle: widget.item.displayTitle,
      );
      if (savedOrder != null &&
          await widget.repository.containsDisplayOrder(
            widget.item.id,
            savedOrder,
          )) {
        debugPrint(
          'default_open_saved_position_used workId=${widget.item.id} '
          'selectedSectionId=${widget.item.epubHref ?? "(canonical)"} '
          'selectedSectionTitle=(saved) reason=valid_saved_position',
        );
        _setInitialSearchOrder(savedOrder);
        await _controller.initialize(centerOrder: savedOrder);
        // `_controller.initialize` only settles once the window around
        // `savedOrder` is loaded, so the placeholder-free mount trick below
        // (see the opening-order branch) is safe to apply here too.
        if (!mounted) return;
        setState(() => _contentsJumpOrder = savedOrder);
        return;
      }
      // Leave `_initialSearchOrder` null when there's no substantive
      // section (the list keeps its natural top-of-book resting position),
      // but `_latestVisibleOrder` should still reflect that resting
      // position rather than an unrelated leftover value.
      _initialSearchOrder = openingOrder;
      _latestVisibleOrder = openingOrder ?? 0;
      if (savedOrder != null) {
        debugPrint(
          'default_open_saved_position_repaired workId=${widget.item.id} '
          'selectedSectionId=(canonical) selectedSectionTitle=(resolved) '
          'reason=saved_display_order_missing',
        );
      }
      debugPrint(
        openingOrder == null
            ? 'default_open_fallback_used workId=${widget.item.id} '
                  'selectedSectionId=(first) selectedSectionTitle=(first) '
                  'reason=no_substantive_section'
            : 'default_open_front_matter_skipped workId=${widget.item.id} '
                  'skippedSectionIds=(canonical-front-matter) '
                  'selectedSectionId=(canonical-order-$openingOrder) '
                  'selectedSectionTitle=(resolved) '
                  'reason=first_substantive_section',
      );
      if (openingOrder != null) {
        debugPrint(
          'default_open_substantive_section_selected '
          'workId=${widget.item.id} sourceEditionId='
          '${widget.item.sourceWorkId ?? widget.item.id} '
          'selectedSectionId=(canonical-order-$openingOrder) '
          'selectedSectionTitle=(resolved) '
          'reason=first_substantive_section',
        );
      }
      await _controller.initialize(centerOrder: openingOrder ?? 0);
      // The list's very first build happens before this async resolution
      // completes, so it mounts at index 0 with itemCount 0. By the time
      // `openingOrder` is known and its window is loaded, that same
      // `ScrollablePositionedList` instance is already live with every
      // front-matter block between index 0 and `openingOrder` still an
      // unmeasured zero-height placeholder — a live `jumpTo()` through that
      // long placeholder run cannot derive a stable absolute offset and
      // lands short, inside Chapter 1 rather than at its heading (the same
      // failure `_jumpToBlock`'s Contents-navigation fix addresses below).
      // Forcing a fresh mount via a new key, with the target window already
      // loaded, lets `ScrollablePositionedList`'s own `initialScrollIndex`
      // position it directly instead.
      if (openingOrder != null && mounted) {
        setState(() => _contentsJumpOrder = openingOrder);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _commands.jumpToOrder(openingOrder);
        });
      }
      return;
    }
    debugPrint('search_target_received ${target.diagnosticSummary}');
    final order = await widget.repository.displayOrderForSearchTarget(target);
    if (order == null) {
      debugPrint(
        'search_target_resolution_failed ${target.diagnosticSummary} '
        'reason=canonical source map did not resolve',
      );
      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('The exact search location could not be positioned.'),
          ),
        );
      });
      return;
    }
    debugPrint(
      'search_target_section_loaded ${target.diagnosticSummary} order=$order',
    );
    await _controller.initialize(centerOrder: order);
    if (!mounted) return;
    // The body initially mounts while the async source-map lookup/controller
    // load is still empty. Recreate that list once, after the exact target
    // window exists, so its initialScrollIndex is applied to measured rows.
    // This mirrors the proven default-open remount without converting an
    // explicit target into a cover/first-chapter/saved-position fallback.
    setState(() {
      _setInitialSearchOrder(order);
      _explicitTargetMountRevision += 1;
    });
  }

  void _visible(int order) {
    if (_macAutoScroll?.isNarrationMode == true &&
        _macAutoScroll!.isScrolling) {
      return;
    }
    final pendingNavigationOrder = _pendingNavigationOrder;
    if (pendingNavigationOrder != null) {
      // The old list can report one last visible row while an authored
      // Contents destination is being loaded and remounted. Do not let that
      // stale callback replace the destination used by the section arrows.
      if (order != pendingNavigationOrder) return;
      _pendingNavigationOrder = null;
    }
    _latestVisibleOrder = order;
    _controller.ensureWindow(order);
    // Desktop termination does not guarantee widget disposal. Save progress
    // during reading as well as on exit, using the stable canonical block ID.
    _positionSaveTimer ??= Timer(const Duration(seconds: 1), () {
      _positionSaveTimer = null;
      unawaited(_saveCurrentLocation());
    });
    if (_visibleThrottle != null) return;
    _visibleThrottle = Timer(const Duration(milliseconds: 400), () async {
      _visibleThrottle = null;
      final location = await widget.repository.resolveLocation(
        widget.item.id,
        _latestVisibleOrder,
      );
      if (!mounted || location == null) return;
      final oldSubtitle = canonicalVisibleReaderSubtitle(_location);
      final newSubtitle = canonicalVisibleReaderSubtitle(location);
      _location = location;
      if (oldSubtitle != newSubtitle) setState(() {});
    });
  }

  @override
  void dispose() {
    appRouteObserver.unsubscribe(this);
    _studyLocations.dispose();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_saveCurrentLocation());
    _visibleThrottle?.cancel();
    _positionSaveTimer?.cancel();
    _macAutoScroll
      ?..removeListener(_macAutoscrollChanged)
      ..dispose();
    _autoScroll.dispose();
    _readerFocusNode.dispose();
    _scrollTarget.detach();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _saveCurrentLocation() async {
    if (widget.searchTarget != null && !_searchTargetPositioned) return;
    // Prefer the synchronously-tracked scroll position over `_location`,
    // which is debounced by 400ms and can lag behind on quick exits.
    final selectedOrder = int.tryParse(_selectedRecordedCursor ?? '');
    final block =
        (selectedOrder == null ? null : _controller.blockAt(selectedOrder)) ??
        _controller.blockAt(_latestVisibleOrder) ??
        _location?.block;
    if (block == null) return;
    _positionSave = _positionSave.then(
      (_) => LibraryReaderStateWriter.instance.saveCurrentLocation(
        libraryItemId: widget.item.id,
        currentSectionEntryName: block.sourceHref ?? block.sectionId,
        currentSectionSpineIndex: null,
        savedHref: block.sourceHref,
        savedAnchorId: 'canonical:${block.id}',
        savedParagraphIndex: block.displayOrder,
      ),
    );
    await _positionSave;
  }

  @override
  Widget build(BuildContext context) {
    final isNight = widget.themeMode == AppThemeMode.night;
    final theme = Theme.of(context);
    final palette = canonicalReaderPalette(
      theme,
      isNight ? AppThemeMode.night : AppThemeMode.sepia,
    );
    final background = palette.background;
    final foreground = palette.foreground;
    final subtitle = canonicalVisibleReaderSubtitle(_location);
    final scaffold = Scaffold(
      backgroundColor: background,
      appBar: widget.proofLabel == null
          ? null
          : AppBar(
              title: Text(widget.proofLabel ?? widget.item.displayTitle),
              backgroundColor: background,
              foregroundColor: foreground,
              actions: null,
            ),
      body: Stack(
        children: <Widget>[
          Column(
            children: <Widget>[
              if (widget.proofLabel == null)
                _CanonicalProductionHeader(
                  item: widget.item,
                  foreground: foreground,
                  background: background,
                  onBack: widget.onBack ?? () => Navigator.of(context).pop(),
                  backLabel:
                      widget.backLabel ??
                      (widget.embeddedInJournal
                          ? 'Back to shelf'
                          : 'Back to Bible'),
                  onSearch: widget.onSearch,
                  onLibrary: widget.onLibrary,
                  onJournal: widget.embeddedInJournal ? null : _openJournal,
                  menu: widget.actionsBuilder?.call(context).firstOrNull,
                ),
              if (subtitle != null)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    22,
                    usesCompactLibraryReader(context) ? 2 : 8,
                    22,
                    usesCompactLibraryReader(context) ? 2 : 8,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      subtitle,
                      key: const ValueKey('canonical-visible-heading'),
                      style: TextStyle(
                        color: foreground.withValues(alpha: .72),
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: ListenableBuilder(
                  listenable: _controller,
                  builder: (context, child) => CanonicalLibraryDocumentBody(
                    key: ValueKey<String>(
                      'canonical-body-$_explicitTargetMountRevision-'
                      '${_contentsJumpOrder ?? 'initial'}',
                    ),
                    controller: _controller,
                    sourceHash: widget.item.fileHash,
                    coverPath: libraryFullSizeCoverPath(widget.item.coverPath),
                    coverTitle: widget.item.displayTitle,
                    autoScrollTarget: _scrollTarget,
                    onVisibleOrderChanged: _visible,
                    textColor: foreground,
                    isNightMode: isNight,
                    readerBackground: background,
                    onManualScroll: () {
                      if (_selectedRecordedCursor != null) {
                        setState(() => _selectedRecordedCursor = null);
                      }
                      _macAutoScroll?.stopForManualInteraction();
                      _autoScroll.stopForManualInteraction();
                    },
                    onReaderInteraction: () {
                      _readerFocusNode.requestFocus();
                      _macAutoScroll?.pauseNarrationForInteraction();
                    },
                    narrationBlockId: _spokenBlockId,
                    narrationMarginNotesBlockId: _spokenMarginNotesBlockId,
                    onParagraphTap: _selectCurrentParagraph,
                    currentParagraphOrder: int.tryParse(
                      _selectedRecordedCursor ?? '',
                    ),
                    onPlayMarginNotes: (block) =>
                        unawaited(_playCanonicalMarginNotes(block)),
                    onPlayMarginNote: (block, noteOrder, lineIndex) =>
                        unawaited(
                          _playCanonicalMarginNotes(
                            block,
                            noteOrder: noteOrder,
                            lineIndex: lineIndex,
                          ),
                        ),
                    sourceRoot: widget.sourceRoot,
                    loadEmbeddedImage: widget.loadEmbeddedImage,
                    diagnostics: widget.diagnostics,
                    proofCommands: _commands,
                    speechFollow: _speechFollow,
                    fontScale: _fontScale,
                    showRefCodes: _showRefCodes,
                    referenceLinkingEnabled: _citationResolves != null,
                    citationResolves: _citationResolves,
                    highlightTerms: widget.highlightTerms,
                    initialScrollOrder:
                        _contentsJumpOrder ?? _initialSearchOrder,
                    alignFlush: _contentsJumpOrder != null,
                    onInitialScrollCompleted: () {
                      _searchTargetPositioned = true;
                      final target = widget.searchTarget;
                      if (target != null) {
                        debugPrint(
                          'search_target_scroll_completed '
                          '${target.diagnosticSummary}',
                        );
                      }
                    },
                    markupsByBlockId: {
                      for (final entry in _canonicalHighlights.entries)
                        entry.key.substring('canonical:'.length): entry.value,
                    },
                    studyMarkerForBlock: _studyMarkerForBlock,
                    onSelectionChanged: (block, selection) {
                      if (!selection.isCollapsed) {
                        _selectedMarkupBlock = block;
                        _selectedMarkupRange = selection;
                      }
                    },
                    onOpenSelectionMenu: _openCanonicalSelectionMenu,
                    sourceLinkTargetBlockId: _sourceLinkTargetBlockId,
                    onFollowLink: (block, href) =>
                        unawaited(_followSourceLink(block, href)),
                  ),
                ),
              ),
              if ((Platform.isMacOS || Platform.isIOS || Platform.isAndroid) &&
                  _macAutoScroll != null)
                MediaQuery.removePadding(
                  context: context,
                  removeBottom:
                      usesCompactLibraryReader(context) &&
                      widget.proofLabel == null,
                  child: LibrarySpeechControls(
                    key: _paragraphPlaybackKey,
                    tiltController: _autoScroll,
                    controller: _macAutoScroll!,
                    bookId: widget.item.id,
                    bookSourceHash: widget.item.fileHash,
                    title: widget.item.title,
                    author: widget.item.author,
                    initialCursor: () => '$_latestVisibleOrder',
                    load: _loadSpeechItem,
                    reveal: _revealSpeechItem,
                    revealRecorded: (item) =>
                        _revealSpeechItem(item, recorded: true),
                    onRecordedPlay: () {
                      if (_selectedRecordedCursor != null) {
                        setState(() => _selectedRecordedCursor = null);
                      }
                    },
                    recordedStartCursor: '0',
                    selectedRecordedCursor: () => _selectedRecordedCursor,
                    onPaused: () {
                      if (mounted) setState(() => _spokenBlockId = null);
                    },
                  ),
                ),
              if (widget.proofLabel == null)
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                    child: ReaderToolbarStrip(
                      keyPrefix: 'elibrary-toolbar',
                      scrollViewKey: const ValueKey(
                        'elibrary-secondary-toolbar-scroll',
                      ),
                      children: [
                        const LibraryReaderHelpButton(),
                        _CanonicalToolbarButton(
                          icon: Icons.list_alt_outlined,
                          label: 'Contents',
                          onPressed: _openContents,
                        ),
                        const SizedBox(width: 12),
                        _buildReaderAutoScroll(),
                        const SizedBox(width: 12),
                        _CanonicalToolbarButton(
                          icon: Icons.library_books_outlined,
                          label: 'Library',
                          onPressed: widget.onLibrary,
                        ),
                        const SizedBox(width: 12),
                        _CanonicalToolbarButton(
                          key: const ValueKey('canonical-theme-toggle'),
                          icon: isNight
                              ? Icons.wb_sunny_outlined
                              : Icons.nightlight_round,
                          label: isNight ? 'Day' : 'Night',
                          onPressed: widget.onThemeChanged == null
                              ? null
                              : () => widget.onThemeChanged!(
                                  isNight
                                      ? AppThemeMode.sepia
                                      : AppThemeMode.night,
                                ),
                        ),
                        const SizedBox(width: 12),
                        _CanonicalToolbarButton(
                          icon: _showRefCodes
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          label: _showRefCodes
                              ? 'Hide Ref Codes'
                              : 'Show Ref Codes',
                          onPressed: _toggleRefCodes,
                        ),
                        const SizedBox(width: 12),
                        _CanonicalZoomCluster(
                          valueLabel: '${(_fontScale * 100).round()}%',
                          onZoomOut: () => _setFontScale(_fontScale - .1),
                          onZoomIn: () => _setFontScale(_fontScale + .1),
                        ),
                        const SizedBox(width: 12),
                        _CanonicalNavCluster(
                          onPreviousHeading: () => _jumpHeading(false),
                          onPageUp: () => _scrollTarget.scrollBy(-500),
                          onPageDown: () => _scrollTarget.scrollBy(500),
                          onNextHeading: () => _jumpHeading(true),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
    final guardedScaffold = Stack(
      fit: StackFit.expand,
      children: <Widget>[
        scaffold,
        ReaderAutoscrollTapShield(
          listenables: <Listenable>[_autoScroll, ?_macAutoScroll],
          isScrolling: () =>
              _autoScroll.isActive ||
              (_macAutoScroll?.isPixelScrolling ?? false),
          onStop: () {
            _macAutoScroll?.stopForManualInteraction();
            _autoScroll.stopSynchronously(
              diagnosticCause: 'pointer-interaction',
            );
          },
        ),
      ],
    );
    if (!_usesMacAutoscroll || (!Platform.isMacOS && !Platform.isWindows)) {
      return guardedScaffold;
    }
    return Focus(
      focusNode: _readerFocusNode,
      autofocus: true,
      onKeyEvent: (node, event) => handleMacReaderAutoscrollKeyEvent(
        event: event,
        readerFocusNode: node,
        controller: _macAutoScroll!,
        suspended: _readerShortcutsSuspended,
      ),
      child: guardedScaffold,
    );
  }

  Widget _buildReaderAutoScroll() =>
      _usesMacAutoscroll &&
          !Platform.isMacOS &&
          _autoScroll.motionSource.isSupported
      ? Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ReaderTiltAutoScrollIconButton(
              controller: _autoScroll,
              onPressed: _toggleTiltAutoscroll,
              onLongPress: _openTiltAutoscrollSettings,
            ),
            ReaderAutoScrollButton(
              controller: _macAutoScroll!,
              onPressed: _toggleSteadyAutoscroll,
              onLongPress: _openMacAutoscrollSettings,
            ),
          ],
        )
      : _usesMacAutoscroll
      ? Platform.isMacOS
            ? MacReaderAutoScrollButton(
                controller: _macAutoScroll!,
                onPressed: _toggleSteadyAutoscroll,
                onLongPress: _openMacAutoscrollSettings,
              )
            : ReaderAutoScrollButton(
                controller: _macAutoScroll!,
                onPressed: () {
                  _macAutoScroll!.toggle();
                  _readerFocusNode.requestFocus();
                },
                onLongPress: _openMacAutoscrollSettings,
              )
      : ReaderTiltAutoScrollIconButton(
          controller: _autoScroll,
          onPressed: _toggleTiltAutoscroll,
          onLongPress: _openTiltAutoscrollSettings,
        );

  Future<LibrarySpeechItem?> _loadSpeechItem(String cursor) async {
    // Recorded audio indexes the whole book as soon as its controls mount.
    // An uninitialized block count is not an empty/end-of-book result.
    await _documentReady;
    if (!mounted) return null;
    for (
      var order = int.parse(cursor);
      order < _controller.blockCount;
      order++
    ) {
      // Speech indexing must not depend on the viewport's coalesced window
      // requests: scrolling can replace the pending audio destination.
      var block = _controller.blockAt(order);
      if (block == null) {
        final rows = await widget.repository.loadWindow(
          widget.item.id,
          centerOrder: order,
          radius: 0,
        );
        if (!mounted) return null;
        block = rows.isEmpty ? null : rows.first;
      }
      if (block == null) {
        throw StateError('A book text block could not be loaded.');
      }
      if (block.blockType == LibraryDocumentBlockType.image ||
          block.blockType == LibraryDocumentBlockType.horizontalRule ||
          block.blockType == LibraryDocumentBlockType.unsupported ||
          block.plainText.trim().isEmpty) {
        continue;
      }
      return LibrarySpeechItem(
        cursor: '$order',
        nextCursor: '${order + 1}',
        isHeading: block.isHeading,
        text:
            block.formatted.metadata['publisher_original_text'] as String? ??
            block.plainText,
      );
    }
    return null;
  }

  Future<void> _revealSpeechItem(
    LibrarySpeechItem item, {
    bool recorded = false,
  }) async {
    if (!mounted) return;
    final order = int.parse(item.sourceCursor);
    if (recorded) {
      await _controller.ensureNavigationWindow(order);
      if (!mounted) return;
      final sourceBlock = _controller.blockAt(order);
      final joinedOrder =
          (sourceBlock?.formatted.metadata['publisher_joined_head_order']
                  as num?)
              ?.toInt();
      final displayOrder = joinedOrder ?? order;
      final block = _controller.blockAt(displayOrder);
      final joinedOffset =
          (sourceBlock?.formatted.metadata['publisher_joined_offset'] as num?)
              ?.toInt() ??
          0;
      final originalLength =
          sourceBlock?.plainText.length ?? item.sourceLength ?? 0;
      final sourceProgress = librarySpeechProgress(
        item.startOffset,
        item.sourceLength,
      );
      final displayProgress = block == null
          ? sourceProgress
          : (joinedOffset +
                    sourceProgress *
                        (sourceBlock
                                    ?.formatted
                                    .metadata['publisher_original_text']
                                is String
                            ? (sourceBlock!
                                          .formatted
                                          .metadata['publisher_original_text']
                                      as String)
                                  .length
                            : originalLength)) /
                block.plainText.length;
      final marginNotesBlockId = item.showMarginNotes ? block?.id : null;
      final marginNotesChanged =
          _spokenMarginNotesBlockId != marginNotesBlockId;
      if (_spokenBlockId != block?.id ||
          _spokenMarginNotesBlockId != marginNotesBlockId) {
        setState(() {
          _spokenBlockId = block?.id;
          _spokenMarginNotesBlockId = marginNotesBlockId;
          _latestVisibleOrder = order;
        });
        unawaited(_saveCurrentLocation());
      }
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      if (item.showMarginNotes) {
        // ExpansionTile animates after the narration state changes. Follow the
        // bottom of the owning block after that expansion so the spoken note,
        // rather than the paragraph start, is kept in view.
        if (marginNotesChanged) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
          if (!mounted) return;
          await WidgetsBinding.instance.endOfFrame;
          if (!mounted) return;
        }
        final formatted = block == null
            ? null
            : LibraryFormattedContent.fromJson(block.formattedContent);
        final notes = formatted?.metadata['margin_notes'];
        final noteLengths = notes is List
            ? [
                for (final note in notes)
                  if (note is Map && note['text'] is String)
                    (note['text'] as String).length,
              ]
            : const <int>[];
        await _speechFollow.follow(
          order,
          canonicalMarginNoteFollowProgress(
            bodyLength: block?.plainText.length ?? 0,
            noteLengths: noteLengths,
            noteIndex: item.marginNoteIndex ?? 0,
            noteProgress: item.marginNoteProgress ?? 0,
          ),
        );
        return;
      }
      final heading = item.showSectionStart
          ? _controller.headingAtOrBefore(order)
          : null;
      await _speechFollow.follow(
        heading?.displayOrder ?? displayOrder,
        displayProgress,
      );
      return;
    }
    if (!mounted) return;
    if (item.startOffset > 0) {
      // Later slices of a long paragraph: keep the spoken part on screen.
      if (recorded || _macAutoScroll?.isScrolling == true) {
        unawaited(
          _speechFollow.follow(
            order,
            librarySpeechProgress(item.startOffset, item.sourceLength),
          ),
        );
      }
      return;
    }
    final block = _controller.blockAt(order);
    setState(() {
      _spokenBlockId = block?.id;
      _latestVisibleOrder = order;
    });
    unawaited(_saveCurrentLocation());
    await WidgetsBinding.instance.endOfFrame;
    if (mounted && (recorded || _macAutoScroll?.isScrolling == true)) {
      _commands.jumpToOrder(order);
    }
  }

  void _macAutoscrollChanged() {
    final controller = _macAutoScroll;
    if (!mounted || controller == null) return;
    if (controller.statusRevision == _lastMacStatusRevision) return;
    _lastMacStatusRevision = controller.statusRevision;
    unawaited(
      AppSettingsService.instance.saveMacAutoscrollPreferences(
        MacAutoscrollPreferences(
          baseSpeed: controller.baseSpeed,
          lastNonzeroStep: controller.lastNonzeroStep,
          maximumStep: controller.maximumStep,
          statusBannerMode: controller.statusBannerMode,
          audioEnabled: controller.audioEnabled,
          speechRate: controller.speechRate,
          announceChapter: controller.announceChapter,
          announceVerseNumbers: controller.announceVerseNumbers,
        ),
      ),
    );
  }

  Future<void> _openMacAutoscrollSettings() async {
    if (!Platform.isMacOS && _autoScroll.motionSource.isSupported) {
      await _openTiltAutoscrollSettings();
      return;
    }
    final controller = _macAutoScroll!;
    _readerShortcutsSuspended = true;
    final initial = MacAutoscrollPreferences(
      baseSpeed: controller.baseSpeed,
      lastNonzeroStep: controller.lastNonzeroStep,
      maximumStep: controller.maximumStep,
      statusBannerMode: controller.statusBannerMode,
      audioEnabled: controller.audioEnabled,
      speechRate: controller.speechRate,
      announceChapter: controller.announceChapter,
      announceVerseNumbers: controller.announceVerseNumbers,
    );
    final dialog = Platform.isMacOS
        ? showMacAutoscrollSettingsDialog(context: context, initial: initial)
        : showReaderAutoscrollSettingsDialog(
            context: context,
            initial: initial,
          );
    final result = await dialog;
    if (!mounted) return;
    _readerShortcutsSuspended = false;
    if (result != null) {
      controller.updatePreferences(result);
      await AppSettingsService.instance.saveMacAutoscrollPreferences(result);
    }
    _readerFocusNode.requestFocus();
  }

  void _toggleSteadyAutoscroll() {
    if (!_macAutoScroll!.isActive) _autoScroll.stop(notify: false);
    _macAutoScroll!.toggle(silent: true);
    _readerFocusNode.requestFocus();
  }

  void _toggleTiltAutoscroll() {
    unawaited(
      toggleSilentReaderTilt(tilt: _autoScroll, speech: _macAutoScroll),
    );
  }

  Future<void> _openTiltAutoscrollSettings() async {
    _macAutoScroll?.stopForManualInteraction();
    await _autoScroll.stop();
    if (!mounted) return;
    await showReaderTiltSettingsSheet(
      context,
      speechController: _macAutoScroll,
      preferences: _autoScroll.preferences,
      includeChapterTilt: false,
      onChanged: (preferences) async {
        _autoScroll.updatePreferences(preferences);
        await _tiltPreferencesStore.save(preferences);
      },
      onRecalibrate: () {
        Navigator.of(context).pop();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _autoScroll.activate();
        });
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) return;
    unawaited(_saveCurrentLocation());
    _autoScroll.stop(notify: false);
    final narration = _macAutoScroll;
    // iOS keeps narrating behind a locked screen; stopping here would end it.
    if (narration != null && librarySpeechSurvivesBackground(narration)) return;
    narration?.stopForManualInteraction();
  }

  void _setFontScale(double value) {
    final next = value.clamp(.75, 2.0);
    setState(() => _fontScale = next);
    unawaited(AppSettingsService.instance.saveViewerFontScale(next));
  }

  Future<void> _toggleRefCodes() async {
    final next = !_showRefCodes;
    setState(() => _showRefCodes = next);
    await LocalSettingsStore.instance.saveLibraryReaderShowRefCodes(next);
  }

  Future<List<LibraryCanonicalNavigationDestination>>
  _loadNavigationDestinations() async {
    final destinations = await widget.repository
        .loadCanonicalNavigationDestinations(widget.item.id);
    // EPUBs with no usable nav document still expose their semantic headings;
    // those headings are canonical blocks, not a second parser or fallback.
    final entries = destinations.isNotEmpty
        ? destinations
        : (await widget.repository.loadHeadings(widget.item.id))
              .map(
                (block) => LibraryCanonicalNavigationDestination(
                  id: block.id,
                  parentId: null,
                  label: block.plainText,
                  depth: switch (block.headingRole) {
                    'section' => 1,
                    'minor' => 2,
                    _ => 0,
                  },
                  block: block,
                ),
              )
              .toList(growable: false);
    return entries;
  }

  Future<void> _showInlineCover() async {
    await _autoScroll.stop();
    await _paragraphPlaybackKey.currentState?.pauseForInteraction();
    await _controller.ensureNavigationWindow(0);
    if (!mounted) return;
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) _commands.jumpToOrder(-1);
  }

  Future<void> _openJournal() async {
    await _autoScroll.stop();
    _macAutoScroll?.stopForManualInteraction();
    await _paragraphPlaybackKey.currentState?.pauseForInteraction();
    if (mounted) await JournalScreen.open(context);
  }

  Future<void> _openContents() async {
    await _autoScroll.stop();
    await _paragraphPlaybackKey.currentState?.pauseForInteraction();
    if (!mounted) return;
    final entries = await _loadNavigationDestinations();
    if (!mounted) return;
    final sequence = canonicalReadingSequence(entries);
    final current = sequence
        .where((entry) => entry.block.displayOrder <= _latestVisibleOrder)
        .lastOrNull;
    await showDialog<void>(
      context: context,
      builder: (context) => CanonicalContentsDialog(
        entries: entries,
        currentId: current?.id,
        openChaptersFirst: widget.item.id == _greatControversy1911ItemId,
        onCoverSelected: libraryFullSizeCoverPath(widget.item.coverPath) == null
            ? null
            : () {
                Navigator.of(context).pop();
                unawaited(_showInlineCover());
              },
        onSelected: (entry) {
          Navigator.of(context).pop();
          final next = sequence
              .where(
                (candidate) =>
                    candidate.block.displayOrder > entry.block.displayOrder,
              )
              .firstOrNull;
          unawaited(
            _jumpToBlock(
              entry.block,
              endCursor: next == null ? null : '${next.block.displayOrder}',
            ),
          );
        },
      ),
    );
  }

  final CanonicalLibraryProofCommands _commands =
      CanonicalLibraryProofCommands();
  final LibrarySpeechFollowHandle _speechFollow = LibrarySpeechFollowHandle();

  Future<void> _jumpToBlock(
    LibraryDocumentBlock block, {
    String? endCursor,
    bool emphasizeSourceLinkTarget = false,
  }) async {
    final requestRevision = ++_navigationRequestRevision;
    await _autoScroll.stop();
    await _paragraphPlaybackKey.currentState?.pauseForInteraction();
    if (!mounted || requestRevision != _navigationRequestRevision) return;
    setState(() {
      _selectedRecordedCursor = null;
      _sourceLinkTargetBlockId = emphasizeSourceLinkTarget ? block.id : null;
      _latestVisibleOrder = block.displayOrder;
      _pendingNavigationOrder = block.displayOrder;
    });
    unawaited(
      _paragraphPlaybackKey.currentState?.selectForPlayback(
        '${block.displayOrder}',
        endCursor: endCursor,
      ),
    );
    await _controller.ensureNavigationWindow(block.displayOrder);
    // `ensureWindow` settles only after any coalesced pending request has
    // loaded, so this check prevents a virtualized-list jump into a
    // zero-height placeholder while its real row is still arriving.
    if (!mounted || requestRevision != _navigationRequestRevision) return;
    if (_controller.blockAt(block.displayOrder) == null) {
      _pendingNavigationOrder = null;
      return;
    }
    // Decode an image destination before positioning its virtualized row.
    // Otherwise its initial zero-height layout can move the saved reading
    // location to the following paragraph before the illustration arrives.
    if (block.blockType == LibraryDocumentBlockType.image &&
        widget.sourceRoot != null) {
      final formatted = LibraryFormattedContent.fromJson(
        block.formattedContent,
      );
      for (final node in formatted.nodes) {
        if (node['type'] != 'image') continue;
        final source = node['source']?.toString() ?? '';
        try {
          final loader = widget.loadEmbeddedImage;
          final file = loader == null
              ? resolveCanonicalLocalImage(
                  sourceRoot: widget.sourceRoot!,
                  source: source,
                ).file
              : await loader(source);
          if (file != null && mounted) {
            final image = await loadCanonicalReaderImage(file);
            if (!mounted) return;
            await precacheImage(image.provider, context, onError: (_, _) {});
          }
        } on FormatException {
          // Let the image widget show its fallback at the requested position.
        } on FileSystemException {
          // Let the image widget show its fallback at the requested position.
        } on StateError {
          // Let the image widget show its fallback at the requested position.
        }
        break;
      }
      if (!mounted) return;
    }
    // Recreate the virtualized list with the loaded target as its initial
    // index. `ScrollablePositionedList` cannot derive a stable absolute
    // offset through a long run of zero-height cache placeholders, even once
    // a later imperative jump is issued.
    if (requestRevision != _navigationRequestRevision) return;
    setState(() {
      _contentsJumpOrder = block.displayOrder;
      _explicitTargetMountRevision++;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && requestRevision == _navigationRequestRevision)
        _commands.jumpToOrder(block.displayOrder);
    });
  }

  bool _sourceAnchorRepairAttempted = false;

  Future<void> _repairMissingSourceAnchors() async {
    if (_sourceAnchorRepairAttempted) return;
    _sourceAnchorRepairAttempted = true;
    try {
      final root = await LibraryRootService.instance
          .accessibleLibraryRootPath();
      if (root == null ||
          root.trim().isEmpty ||
          widget.item.relativePath.trim().isEmpty)
        return;
      final path = await LibraryRootService.instance.resolveRelativePath(
        relativePath: widget.item.relativePath,
        rootPath: root,
      );
      await const LibraryDocumentCanonicalizer().repairSourceAnchorAliases(
        db: widget.repository.db,
        libraryItemId: widget.item.id,
        source: File(path),
      );
    } catch (error) {
      // An unavailable source or unsafe match leaves the accepted book intact.
      debugPrint('Source destination repair retained existing content: $error');
    }
  }

  Future<void> _followSourceLink(
    LibraryDocumentBlock origin,
    String href,
  ) async {
    if (href.startsWith('studybible-citation:')) {
      final citation = Uri.tryParse(href);
      if (citation == null) return;
      _autoScroll.stopForManualInteraction();
      _macAutoScroll?.stopForManualInteraction();
      await showBookBibleCitation(
        context,
        Uri.decodeComponent(citation.path),
        _fontScale,
      );
      return;
    }
    var target = await widget.repository.resolveSourceLink(
      widget.item.id,
      fromHref: origin.sourceHref ?? '',
      href: href,
    );
    if (target == null &&
        resolveLibrarySourceLinkPath(origin.sourceHref ?? '', href) != null) {
      await _repairMissingSourceAnchors();
      target = await widget.repository.resolveSourceLink(
        widget.item.id,
        fromHref: origin.sourceHref ?? '',
        href: href,
      );
    }
    if (!mounted) return;
    if (target == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "This link’s destination isn’t available in this copy.",
          ),
        ),
      );
      return;
    }
    _selectedMarkupBlock = null;
    _selectedMarkupRange = null;
    await _jumpToBlock(target, emphasizeSourceLinkTarget: true);
  }

  Future<void> _jumpHeading(bool forward) async {
    final current = _latestVisibleOrder;
    final entries = canonicalReadingSequence(
      await _loadNavigationDestinations(),
    );
    if (!mounted) return;
    final candidates = entries
        .where(
          (entry) => forward
              ? entry.block.displayOrder > current
              : entry.block.displayOrder < current,
        )
        .toList(growable: false);
    if (candidates.isEmpty) return;
    final destination = forward ? candidates.first : candidates.last;
    final next = entries
        .where(
          (entry) => entry.block.displayOrder > destination.block.displayOrder,
        )
        .firstOrNull;
    await _jumpToBlock(
      destination.block,
      endCursor: next == null ? null : '${next.block.displayOrder}',
    );
  }

  Future<void> _playCanonicalMarginNotes(
    LibraryDocumentBlock block, {
    int? noteOrder,
    int? lineIndex,
  }) async {
    final cursor = '${block.displayOrder}';
    setState(() => _selectedRecordedCursor = cursor);
    if (noteOrder != null && lineIndex != null) {
      await _paragraphPlaybackKey.currentState?.playMarginNoteFromParagraph(
        cursor,
        noteOrder: noteOrder,
        lineIndex: lineIndex,
      );
      return;
    }
    await _paragraphPlaybackKey.currentState?.playMarginNotesFromParagraph(
      cursor,
    );
  }

  Future<void> _loadCanonicalHighlights() async {
    Map<String, List<ElibraryMarkupRecord>> byLocation;
    try {
      byLocation = await ElibraryMarkupRepository().loadMarkupsBySectionForItem(
        widget.item.id,
      );
    } catch (_) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _canonicalHighlights = <String, List<ElibraryMarkupRecord>>{
        for (final entry in byLocation.entries)
          if (entry.key.startsWith('canonical:')) entry.key: entry.value,
      };
    });
  }

  Future<void> _highlightCanonicalSelection({bool underline = false}) async {
    final block = _selectedMarkupBlock;
    final range = _selectedMarkupRange;
    if (block == null || range == null || range.isCollapsed) return;
    final start = range.start.clamp(0, block.plainText.length);
    final end = range.end.clamp(start, block.plainText.length);
    if (end <= start) return;
    Future<void> save(String color) async {
      final saved = await ElibraryMarkupRepository().saveHighlight(
        libraryItemId: widget.item.id,
        epubHref: 'canonical:${block.id}',
        startBlockIndex: 0,
        startCharOffset: start,
        endBlockIndex: 0,
        endCharOffset: end,
        refStart: block.sourceRefcode ?? widget.item.displayTitle,
        refEnd: block.sourceRefcode ?? widget.item.displayTitle,
        compactRef: block.sourceRefcode ?? widget.item.displayTitle,
        selectedTextSnapshot: block.plainText.substring(start, end),
        color: color,
        markupType: underline
            ? ElibraryMarkupRepository.underlineType
            : ElibraryMarkupRepository.highlightType,
      );
      if (saved == null) throw StateError('Unable to save eLibrary highlight.');
      await _loadCanonicalHighlights();
    }

    if (underline) {
      await save(ElibraryMarkupRepository.defaultHighlightColor);
      return;
    }

    final removable =
        _canonicalHighlights['canonical:${block.id}']?.any(
          (m) =>
              m.isHighlight &&
              m.startCharOffset < end &&
              m.endCharOffset > start,
        ) ??
        false;
    await showElibraryHighlightGroupPicker(
      context,
      referenceLabel: canonicalSelectionReference(widget.item, block),
      onApply: save,
      onRemove: removable
          ? () async {
              await ElibraryMarkupRepository()
                  .clearHighlightsOverlappingSelection(
                    libraryItemId: widget.item.id,
                    epubHref: 'canonical:${block.id}',
                    startBlockIndex: 0,
                    startCharOffset: start,
                    endBlockIndex: 0,
                    endCharOffset: end,
                  );
              await _loadCanonicalHighlights();
            }
          : null,
    );
  }

  void _selectCurrentParagraph(int order) {
    final cursor = '$order';
    if (cursor == _selectedRecordedCursor) return;
    setState(() {
      _selectedRecordedCursor = cursor;
      _spokenBlockId = null;
      _spokenMarginNotesBlockId = null;
    });
    unawaited(_autoScroll.stop());
    unawaited(_saveCurrentLocation());
    unawaited(
      _paragraphPlaybackKey.currentState?.selectForPlayback(
        cursor,
        exact: true,
      ),
    );
  }

  Future<void> _openCanonicalSelectionMenu() async {
    final block = _selectedMarkupBlock;
    final range = _selectedMarkupRange;
    if (block == null || range == null || range.isCollapsed) return;
    final start = range.start.clamp(0, block.plainText.length);
    final end = range.end.clamp(start, block.plainText.length);
    if (end <= start) return;
    final selectedText = block.plainText.substring(start, end);
    final reference = canonicalSelectionReference(widget.item, block);
    final action = await showLibrarySelectionRangeActionsSheet(
      context,
      payload: LibrarySelectionRangeActionsPayload(
        referenceLabel: reference,
        previewText: selectedText,
        enableClearMarkup:
            _canonicalHighlights['canonical:${block.id}']?.any(
              (m) => m.startCharOffset < end && m.endCharOffset > start,
            ) ??
            false,
      ),
      fontScale: _fontScale,
      showPlayFromHere: _paragraphPlaybackKey.currentState != null,
      showUnderline: true,
      onAddStudyNote: () =>
          addStudyLocationNote(context, [_studyContext(block)], reference),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case LibrarySelectionRangeAction.playFromHere:
        var order = block.displayOrder;
        var offset = start;
        final original = block.formatted.metadata['publisher_original_text'];
        if (block.formatted.metadata['publisher_joined_tail_id'] != null &&
            original is String &&
            offset >= original.length) {
          order++;
          offset -= original.length;
        }
        final cursor = '$order';
        setState(() => _selectedRecordedCursor = cursor);
        await _paragraphPlaybackKey.currentState?.playFromParagraph(
          cursor,
          startOffset: offset,
        );
        return;
      case LibrarySelectionRangeAction.copyNoCitation:
      case LibrarySelectionRangeAction.copyWithCitation:
      case LibrarySelectionRangeAction.copyWithMarkup:
      case LibrarySelectionRangeAction.copyWithMarkupAndCitation:
        await copyLibrarySelectionClipboard(
          action: action,
          selectedText: selectedText,
          referenceLabel: reference,
          buildParts: () => [canonicalLibraryClipboardPart(block, start, end)],
          sourceBlocks: [block.plainText],
          markups: _canonicalHighlights['canonical:${block.id}'],
        );
        return;
      case LibrarySelectionRangeAction.addHashTag:
      case LibrarySelectionRangeAction.chooseHashTag:
        final tags = HashTagRepository();
        Future<HashTagQuickApplyResult> apply(String tag) =>
            saveCanonicalSelectionToTag(
              repository: widget.repository,
              tags: tags,
              item: widget.item,
              block: block,
              start: start,
              end: end,
              tag: tag,
            );
        if (action == LibrarySelectionRangeAction.addHashTag) {
          final defaultTag = tags.normalizeTagName(
            await tags.loadDefaultTag() ?? '',
          );
          if (!mounted) return;
          if (defaultTag.isNotEmpty) {
            final result = await apply(defaultTag);
            if (!mounted) return;
            if (result.tag != null) {
              unawaited(_studyLocations.reload());
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    result.inserted > 0
                        ? 'Added selected range to ${result.tag}.'
                        : 'This range is already in ${result.tag}.',
                  ),
                ),
              );
              return;
            }
          }
        }
        if (!mounted) return;
        await showHashTagScreen(
          Navigator.of(context),
          passage: PassageData(
            bookNumber: null,
            bookName: widget.item.displayTitle,
            chapter: 0,
            lines: const <VerseLine>[],
          ),
          selection: const ViewerRangeSelection(),
          selectionTargets: const <HashTagTarget>[],
          fontScale: _fontScale,
          selectionLabelOverride: reference,
          onApplySelectionOverride: apply,
        );
        if (mounted) unawaited(_studyLocations.reload());
        return;
      case LibrarySelectionRangeAction.highlight:
        await _highlightCanonicalSelection();
        return;
      case LibrarySelectionRangeAction.underline:
        await _highlightCanonicalSelection(underline: true);
        return;
      case LibrarySelectionRangeAction.clearMarkup:
        await ElibraryMarkupRepository().clearHighlightsOverlappingSelection(
          libraryItemId: widget.item.id,
          epubHref: 'canonical:${block.id}',
          startBlockIndex: 0,
          startCharOffset: start,
          endBlockIndex: 0,
          endCharOffset: end,
          includeUnderlines: true,
        );
        await _loadCanonicalHighlights();
        return;
      case LibrarySelectionRangeAction.resetRange:
        _selectedMarkupBlock = null;
        _selectedMarkupRange = null;
        return;
    }
  }

  JournalContext _studyContext(LibraryDocumentBlock block) =>
      JournalContext.library(
        widget.item.id,
        'canonical:${block.id}',
        canonicalSelectionReference(widget.item, block),
      );

  VoidCallback? _studyMarkerForBlock(LibraryDocumentBlock block) {
    final location = 'canonical:${block.id}';
    final tags = _studyLocations.tagsAt([location]);
    if (tags.isEmpty && !_studyLocations.hasNotes(location)) return null;
    return () {
      _macAutoScroll?.stopForManualInteraction();
      _autoScroll.stopForManualInteraction();
      unawaited(
        showStudyLocationNotes(
          context,
          _studyContext(block),
          tags: tags,
          reloadTags: () async {
            await _studyLocations.reload();
            return _studyLocations.tagsAt([location]);
          },
        ).whenComplete(() {
          if (mounted) unawaited(_studyLocations.reload());
        }),
      );
    };
  }
}

@visibleForTesting
double canonicalMarginNoteFollowProgress({
  required int bodyLength,
  required List<int> noteLengths,
  required int noteIndex,
  required double noteProgress,
}) {
  if (noteLengths.isEmpty) return 1;
  final index = noteIndex.clamp(0, noteLengths.length - 1);
  final body = bodyLength.clamp(0, 1 << 30);
  final notes = noteLengths.map((length) => length.clamp(0, 1 << 30)).toList();
  final total = body + notes.fold<int>(0, (sum, length) => sum + length);
  if (total <= 0) return 1;
  final before =
      body + notes.take(index).fold<int>(0, (sum, length) => sum + length);
  final within = notes[index] * noteProgress.clamp(0.0, 1.0);
  return ((before + within) / total).clamp(0.0, 1.0);
}

@visibleForTesting
({String text, int offset}) canonicalSpeechSegmentForProgress({
  required String bodyText,
  required List<String> marginNotes,
  required double progress,
}) {
  final segments = <String>[bodyText, ...marginNotes];
  final total = segments.fold<int>(0, (sum, text) => sum + text.length);
  if (total <= 0) return (text: bodyText, offset: 0);
  var remaining = (progress.clamp(0.0, 1.0) * total).round();
  for (final segment in segments) {
    if (remaining <= segment.length) {
      return (text: segment, offset: remaining.clamp(0, segment.length));
    }
    remaining -= segment.length;
  }
  final last = segments.last;
  return (text: last, offset: last.length);
}

class _CanonicalProductionHeader extends StatelessWidget {
  const _CanonicalProductionHeader({
    required this.item,
    required this.foreground,
    required this.background,
    required this.onBack,
    required this.backLabel,
    required this.onSearch,
    required this.onLibrary,
    required this.onJournal,
    required this.menu,
  });

  final LibraryCatalogItem item;
  final Color foreground;
  final Color background;
  final VoidCallback onBack;
  final String backLabel;
  final VoidCallback? onSearch;
  final VoidCallback? onLibrary;
  final VoidCallback? onJournal;
  final Widget? menu;

  @override
  Widget build(BuildContext context) {
    Widget button(IconData icon, String label, VoidCallback? onPressed) =>
        FilledButton.tonalIcon(
          onPressed: onPressed,
          icon: Icon(icon),
          label: Text(label),
        );
    final back = button(Icons.arrow_back, backLabel, onBack);
    final title = Text(
      'eLibrary',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
        fontFamily: 'Roboto',
        color: foreground,
        fontWeight: FontWeight.w800,
      ),
    );
    final actions = <Widget>[
      button(Icons.search, 'Search', onSearch),
      button(Icons.library_books_outlined, 'Library', onLibrary),
      ?menu,
    ];
    final journal = onJournal == null
        ? null
        : IconButton(
            tooltip: 'Journal',
            onPressed: onJournal,
            color: foreground,
            icon: const Icon(Icons.edit_note),
          );
    if (usesCompactLibraryReader(context)) {
      return SafeArea(
        bottom: false,
        child: CompactLibraryReaderHeader(
          title: item.displayTitle,
          backLabel: backLabel,
          onBack: onBack,
          onSearch: onSearch,
          onLibrary: onLibrary,
          journal: journal,
          menu: menu,
        ),
      );
    }
    return SafeArea(
      bottom: false,
      child: Padding(
        key: const ValueKey('canonical-production-header'),
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < 900) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          back,
                          const SizedBox(width: 12),
                          Expanded(child: title),
                          ?journal,
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(spacing: 10, runSpacing: 10, children: actions),
                    ],
                  );
                }
                return Row(
                  children: <Widget>[
                    back,
                    const SizedBox(width: 12),
                    title,
                    const Spacer(),
                    ?journal,
                    ...actions.expand(
                      (action) => <Widget>[action, const SizedBox(width: 12)],
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            Material(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(18),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      item.displayTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: foreground,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (item.displayAuthor.trim().isNotEmpty &&
                        item.displayAuthor != 'Unknown author')
                      Text(
                        item.displayAuthor,
                        style: TextStyle(color: foreground),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CanonicalToolbarButton extends StatelessWidget {
  const _CanonicalToolbarButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton.tonalIcon(
    onPressed: onPressed,
    icon: Icon(icon, size: 18),
    label: Text(label),
  );
}

class _CanonicalZoomCluster extends StatelessWidget {
  const _CanonicalZoomCluster({
    required this.valueLabel,
    required this.onZoomOut,
    required this.onZoomIn,
  });
  final String valueLabel;
  final VoidCallback onZoomOut;
  final VoidCallback onZoomIn;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        IconButton(
          key: const ValueKey('canonical-font-decrease'),
          tooltip: 'Zoom out',
          onPressed: onZoomOut,
          icon: const Icon(Icons.zoom_out),
        ),
        Text(valueLabel),
        IconButton(
          key: const ValueKey('canonical-font-increase'),
          tooltip: 'Zoom in',
          onPressed: onZoomIn,
          icon: const Icon(Icons.zoom_in),
        ),
      ],
    ),
  );
}

class _CanonicalNavCluster extends StatelessWidget {
  const _CanonicalNavCluster({
    required this.onPreviousHeading,
    required this.onPageUp,
    required this.onPageDown,
    required this.onNextHeading,
  });
  final VoidCallback onPreviousHeading;
  final VoidCallback onPageUp;
  final VoidCallback onPageDown;
  final VoidCallback onNextHeading;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      IconButton(
        tooltip: 'Previous section heading',
        onPressed: onPreviousHeading,
        icon: const Icon(Icons.keyboard_double_arrow_left),
      ),
      IconButton(
        tooltip: 'Page up',
        onPressed: onPageUp,
        icon: const Icon(Icons.chevron_left),
      ),
      IconButton(
        tooltip: 'Page down',
        onPressed: onPageDown,
        icon: const Icon(Icons.chevron_right),
      ),
      IconButton(
        tooltip: 'Next section heading',
        onPressed: onNextHeading,
        icon: const Icon(Icons.keyboard_double_arrow_right),
      ),
    ],
  );
}

class CanonicalLibraryDocumentBody extends StatefulWidget {
  const CanonicalLibraryDocumentBody({
    super.key,
    required this.controller,
    this.sourceHash,
    this.coverPath,
    this.coverTitle = 'Book',
    required this.autoScrollTarget,
    required this.onVisibleOrderChanged,
    required this.textColor,
    this.isNightMode = false,
    this.readerBackground,
    this.onManualScroll,
    this.sourceRoot,
    this.loadEmbeddedImage,
    this.diagnostics,
    this.proofCommands,
    this.speechFollow,
    this.fontScale = 1,
    this.onReaderInteraction,
    this.showRefCodes = false,
    this.referenceLinkingEnabled = false,
    this.citationResolves,
    this.highlightTerms = const <String>[],
    this.initialScrollOrder,
    this.alignFlush = false,
    this.onInitialScrollCompleted,
    this.highlightedBlockIds = const <String>{},
    this.narrationBlockId,
    this.narrationMarginNotesBlockId,
    this.onParagraphTap,
    this.currentParagraphOrder,
    this.onPlayMarginNotes,
    this.onPlayMarginNote,
    this.markupsByBlockId = const <String, List<ElibraryMarkupRecord>>{},
    this.onSelectionChanged,
    this.onOpenSelectionMenu,
    this.studyMarkerForBlock,
    this.onFollowLink,
    this.sourceLinkTargetBlockId,
  });
  final LibraryDocumentController controller;
  final String? sourceHash;
  final String? coverPath;
  final String coverTitle;
  final CallbackReaderAutoScrollTarget autoScrollTarget;
  final ValueChanged<int> onVisibleOrderChanged;
  final Color textColor;
  final bool isNightMode;
  final Color? readerBackground;
  final VoidCallback? onManualScroll;
  final Directory? sourceRoot;
  final Future<File?> Function(String)? loadEmbeddedImage;
  final CanonicalScrollDiagnostics? diagnostics;
  final CanonicalLibraryProofCommands? proofCommands;
  final LibrarySpeechFollowHandle? speechFollow;
  final double fontScale;
  final VoidCallback? onReaderInteraction;
  final bool showRefCodes;
  // True once the citation resolver has finished loading for this reader
  // session; false only during that brief startup window.
  final bool referenceLinkingEnabled;
  final bool Function(String book, String locator)? citationResolves;
  final List<String> highlightTerms;
  final int? initialScrollOrder;
  // Contents-jump, saved-position resume, and the front-matter-skip first
  // open all want the target heading flush against the top of the list
  // (alignment 0); an explicit search-target open instead wants a little
  // context visible above the match (alignment 0.08).
  final bool alignFlush;
  final VoidCallback? onInitialScrollCompleted;
  final Set<String> highlightedBlockIds;
  final String? narrationBlockId;
  final String? narrationMarginNotesBlockId;
  final ValueChanged<int>? onParagraphTap;
  final int? currentParagraphOrder;
  final ValueChanged<LibraryDocumentBlock>? onPlayMarginNotes;
  final void Function(LibraryDocumentBlock block, int noteOrder, int lineIndex)?
  onPlayMarginNote;
  final Map<String, List<ElibraryMarkupRecord>> markupsByBlockId;
  final void Function(LibraryDocumentBlock block, TextSelection selection)?
  onSelectionChanged;
  final VoidCallback? onOpenSelectionMenu;
  final VoidCallback? Function(LibraryDocumentBlock)? studyMarkerForBlock;
  final void Function(LibraryDocumentBlock block, String href)? onFollowLink;
  final String? sourceLinkTargetBlockId;

  @override
  State<CanonicalLibraryDocumentBody> createState() =>
      _CanonicalLibraryDocumentBodyState();
}

class _CanonicalLibraryDocumentBodyState
    extends State<CanonicalLibraryDocumentBody> {
  bool get _hasCover => widget.coverPath != null;
  int _listIndex(int order) => order + (_hasCover ? 1 : 0);
  int _sourceOrder(int index) => index - (_hasCover ? 1 : 0);

  final ItemScrollController _itemController = ItemScrollController();
  final ItemPositionsListener _positions = ItemPositionsListener.create();
  final GlobalKey _visibleListKey = GlobalKey(
    debugLabel: 'canonical-visible-scroll-list',
  );
  ScrollPosition? _position;
  int _firstVisibleOrder = 0;
  bool _initialScrollApplied = false;
  Timer? _autoScrollIdleTimer;
  bool _frameAutoScrollActive = false;
  int _frameAutoScrollDirection = 1;
  DateTime? _lastAutoScrollFrame;

  void _captureVisiblePosition() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      void inspect(Element element) {
        if (element is StatefulElement && element.state is ScrollableState) {
          final position = (element.state as ScrollableState).position;
          if (position.hasPixels) _position = position;
          return;
        }
        element.visitChildElements(inspect);
      }

      (_visibleListKey.currentContext as Element?)?.visitChildElements(inspect);
    });
  }

  @override
  void initState() {
    super.initState();
    _positions.itemPositions.addListener(_onPositions);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.autoScrollTarget.attach(_scrollByPixels);
      widget.proofCommands?._attach(_jumpToOrder);
      widget.speechFollow?.attach(_followSpeech);
      _applyInitialScroll();
    });
    _captureVisiblePosition();
  }

  void _applyInitialScroll() {
    if (_initialScrollApplied) return;
    final order = widget.initialScrollOrder;
    if (order == null || !_itemController.isAttached) return;
    _initialScrollApplied = true;
    debugPrint('search_target_widget_found order=$order');
    _itemController.jumpTo(
      index: _listIndex(order),
      alignment: widget.alignFlush ? 0 : 0.08,
    );
    widget.onInitialScrollCompleted?.call();
  }

  @override
  void didUpdateWidget(covariant CanonicalLibraryDocumentBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialScrollOrder != widget.initialScrollOrder) {
      _initialScrollApplied = false;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _applyInitialScroll(),
      );
    }
  }

  void _jumpToOrder(int order) {
    if (!_itemController.isAttached || widget.controller.blockCount == 0) {
      return;
    }
    _itemController.jumpTo(
      index: order < 0 && _hasCover
          ? 0
          : _listIndex(order.clamp(0, widget.controller.blockCount - 1)),
      alignment: 0,
    );
  }

  ({int order, double progress})? _pendingSpeechFollow;
  Completer<bool>? _speechFollowCompletion;

  Future<bool> _followSpeech(int order, double progress) {
    _pendingSpeechFollow = (order: order, progress: progress);
    final running = _speechFollowCompletion;
    if (running != null) return running.future;
    final completion = _speechFollowCompletion = Completer<bool>();
    unawaited(_drainSpeechFollow(completion));
    return completion.future;
  }

  Future<void> _drainSpeechFollow(Completer<bool> completion) async {
    var moved = false;
    try {
      while (mounted && _pendingSpeechFollow != null) {
        final next = _pendingSpeechFollow!;
        _pendingSpeechFollow = null;
        moved = await _performSpeechFollow(next.order, next.progress) || moved;
      }
      completion.complete(moved);
    } catch (error, stack) {
      completion.completeError(error, stack);
    } finally {
      _speechFollowCompletion = null;
    }
  }

  /// Follow the rendered spoken line and its owning list, not a nested
  /// selectable-text scroller or a fraction of the whole paragraph height.
  ({ScrollPosition position, double top, double viewportHeight, bool tableRow})?
  _renderedSpeechLine(int order, double progress, double expectedLeading) {
    final source = widget.controller.blockAt(order);
    final root = _visibleListKey.currentContext;
    final viewport = root?.findRenderObject();
    if (source == null ||
        root is! Element ||
        viewport is! RenderBox ||
        !viewport.hasSize) {
      return null;
    }
    final origin = viewport.localToGlobal(Offset.zero).dy;
    final height = viewport.size.height;
    ({
      ScrollPosition position,
      double top,
      double viewportHeight,
      bool tableRow,
    })?
    result;
    var bestDistance = double.infinity;
    void inspect(Element element) {
      if (element.widget.key == ValueKey(source.id)) {
        final box = element.findRenderObject();
        final outer = Scrollable.maybeOf(element)?.position;
        if (box is RenderBox &&
            box.hasSize &&
            outer != null &&
            outer.hasPixels) {
          final distance =
              (box.localToGlobal(Offset.zero).dy -
                      origin -
                      expectedLeading * height)
                  .abs();
          final formatted = LibraryFormattedContent.fromJson(
            source.formattedContent,
          );
          final rawNotes = formatted.metadata['margin_notes'];
          final marginNotes = canonicalMarginNoteParagraphs(
            rawNotes,
          ).map((entry) => entry.text).toList(growable: false);
          final segment = canonicalSpeechSegmentForProgress(
            bodyText: source.plainText,
            marginNotes: marginNotes,
            progress: progress,
          );
          final sourceOffset = segment.offset;
          final tableRow = source.plainText.contains('\t');
          RenderEditable? editable;
          var editableOffset = sourceOffset;
          var cellCursor = 0;
          void findText(Element child) {
            if (child is RenderObjectElement &&
                child.renderObject is RenderEditable) {
              final candidate = child.renderObject as RenderEditable;
              final raw = candidate.text?.toPlainText() ?? '';
              final mappedOffset = canonicalRenderedSpeechOffset(
                sourceText: segment.text,
                renderedText: raw,
                sourceOffset: sourceOffset,
              );
              if (mappedOffset != null) {
                editable = candidate;
                editableOffset = mappedOffset;
                return;
              }
              if (tableRow && raw.trim().isNotEmpty) {
                final text = raw.trim();
                final start = source.plainText.indexOf(text, cellCursor);
                if (start >= 0) {
                  final end = start + text.length;
                  cellCursor = end;
                  if (sourceOffset >= start && sourceOffset <= end) {
                    editable = candidate;
                    editableOffset = sourceOffset - start + raw.indexOf(text);
                    return;
                  }
                }
              }
            }
            if (editable == null) child.visitChildElements(findText);
          }

          element.visitChildElements(findText);
          if (editable != null && distance < bestDistance) {
            final caret = editable!.getLocalRectForCaret(
              TextPosition(offset: editableOffset),
            );
            var top = editable!.localToGlobal(caret.center).dy - origin;
            if (tableRow) {
              RenderObject? ancestor = editable!.parent;
              while (ancestor != null && ancestor != box) {
                if (ancestor is RenderFlex &&
                    ancestor.direction == Axis.horizontal &&
                    ancestor.hasSize) {
                  top =
                      ancestor
                          .localToGlobal(ancestor.size.center(Offset.zero))
                          .dy -
                      origin;
                  break;
                }
                ancestor = ancestor.parent;
              }
            }
            bestDistance = distance;
            result = (
              position: outer,
              top: top,
              viewportHeight: height,
              tableRow: tableRow,
            );
          }
        }
        return;
      }
      element.visitChildElements(inspect);
    }

    root.visitChildElements(inspect);
    return result;
  }

  Future<bool> _performSpeechFollow(int order, double progress) async {
    final source = widget.controller.blockAt(order);
    if (progress == 0 &&
        source?.blockType == LibraryDocumentBlockType.heading &&
        RegExp(
          r'^(Chapter|Section)\s',
          caseSensitive: false,
        ).hasMatch(source!.plainText)) {
      if (!_itemController.isAttached) return false;
      _itemController.jumpTo(index: _listIndex(order), alignment: 0);
      await WidgetsBinding.instance.endOfFrame;
      return mounted;
    }
    var items = _positions.itemPositions.value.where(
      (item) => _sourceOrder(item.index) == order,
    );
    final visible =
        items.isNotEmpty &&
        items.first.itemTrailingEdge > 0 &&
        items.first.itemLeadingEdge < 1;
    if (!visible) {
      if (!_itemController.isAttached || widget.controller.blockCount == 0) {
        return false;
      }
      _itemController.jumpTo(
        index: order < 0 && _hasCover
            ? 0
            : _listIndex(order.clamp(0, widget.controller.blockCount - 1)),
        alignment: librarySpeechAnchor,
      );
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return false;
      items = _positions.itemPositions.value.where(
        (item) => _sourceOrder(item.index) == order,
      );
    }
    final position = _position;
    if (position == null || !position.hasPixels || items.isEmpty) return false;
    final item = items.first;
    final height =
        (item.itemTrailingEdge - item.itemLeadingEdge) *
        position.viewportDimension;
    final line = _renderedSpeechLine(order, progress, item.itemLeadingEdge);
    final spokenTop =
        line?.top ??
        (item.itemLeadingEdge * position.viewportDimension + progress * height);
    final followPosition = line?.position ?? position;
    _position = followPosition;
    // Exact rendered word/row geometry follows the spoken line in either
    // direction. Percentage-only fallback retains its conservative behavior.
    final delta = line != null
        ? (spokenTop - line.viewportHeight * .5)
        : recordedSpeechFollowDelta(
            spokenTop: spokenTop,
            paragraphHeight: height,
            viewportHeight: line?.viewportHeight ?? position.viewportDimension,
          );
    if (delta == null) return false;
    return animateSpeechFollow(
      followPosition,
      delta,
      duration: const Duration(milliseconds: 400),
      curve: Curves.linear,
    );
  }

  bool _scrollByPixels(double delta) {
    final position = _position;
    if (position == null || !position.hasPixels) {
      return false;
    }
    final target = (position.pixels + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((target - position.pixels).abs() <= .01) {
      return false;
    }
    final direction = delta < 0 ? -1 : 1;
    _lastAutoScrollFrame = DateTime.now();
    if (!_frameAutoScrollActive || direction != _frameAutoScrollDirection) {
      _frameAutoScrollActive = true;
      _frameAutoScrollDirection = direction;
      unawaited(
        widget.controller.beginAutoScroll(
          _firstVisibleOrder,
          direction: direction,
        ),
      );
      _scheduleAutoScrollIdleCheck();
    }
    final before = position.pixels;
    position.jumpTo(target);
    final appliedDelta = position.pixels - before;
    final diagnostics = widget.diagnostics;
    if (diagnostics != null) {
      final block = widget.controller.blockAt(_firstVisibleOrder);
      final heading = widget.controller.headingAtOrBefore(_firstVisibleOrder);
      diagnostics.record(
        CanonicalScrollDiagnosticSample(
          timestamp: DateTime.now().toUtc(),
          requestedDelta: delta,
          appliedDelta: appliedDelta,
          firstVisibleBlockId: block?.id,
          firstVisibleDisplayOrder: _firstVisibleOrder,
          headingBlockId: heading?.id,
          headingTitle: heading?.plainText,
          direction: delta < 0 ? 'backward' : 'forward',
          programmaticItemJump: false,
          controllerIdentity: identityHashCode(widget.controller),
          chapterNavigationFired: false,
        ),
      );
    }
    return appliedDelta.abs() > .01;
  }

  void _scheduleAutoScrollIdleCheck() {
    if (_autoScrollIdleTimer != null) return;
    _autoScrollIdleTimer = Timer(const Duration(milliseconds: 350), () {
      _autoScrollIdleTimer = null;
      final lastFrame = _lastAutoScrollFrame;
      if (lastFrame != null &&
          DateTime.now().difference(lastFrame) <
              const Duration(milliseconds: 300)) {
        _scheduleAutoScrollIdleCheck();
        return;
      }
      _frameAutoScrollActive = false;
      widget.controller.endAutoScroll(_firstVisibleOrder);
    });
  }

  void _onPositions() {
    final samples = _positions.itemPositions.value.map(
      (item) => (
        index: _sourceOrder(item.index),
        leading: item.itemLeadingEdge,
        trailing: item.itemTrailingEdge,
      ),
    );
    final order = firstMeaningfullyVisibleCanonicalOrder(samples);
    if (order >= 0) {
      final changed = order != _firstVisibleOrder;
      _firstVisibleOrder = order;
      if (changed && _frameAutoScrollActive) {
        unawaited(
          widget.controller.beginAutoScroll(
            order,
            direction: _frameAutoScrollDirection,
          ),
        );
      }
      widget.onVisibleOrderChanged(order);
    }
  }

  @override
  void dispose() {
    _autoScrollIdleTimer?.cancel();
    widget.controller.endAutoScroll(_firstVisibleOrder);
    widget.autoScrollTarget.detach();
    widget.proofCommands?._detach();
    widget.speechFollow?.detach();
    _positions.itemPositions.removeListener(_onPositions);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) =>
        NotificationListener<ScrollMetricsNotification>(
          onNotification: (notification) {
            if (notification.depth != 0) return false;
            _position = Scrollable.maybeOf(notification.context)?.position;
            return false;
          },
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification.depth != 0) return false;
              final notificationContext = notification.context;
              if (notificationContext != null) {
                _position = Scrollable.maybeOf(notificationContext)?.position;
              }
              if (readerScrollNotificationIsManual(notification)) {
                widget.onManualScroll?.call();
              }
              return false;
            },
            child: Listener(
              onPointerDown: (_) => widget.onReaderInteraction?.call(),
              child: KeyedSubtree(
                key: const ValueKey('canonical-flat-list'),
                child: ScrollablePositionedList.builder(
                  key: _visibleListKey,
                  itemCount: widget.controller.blockCount + (_hasCover ? 1 : 0),
                  itemScrollController: _itemController,
                  itemPositionsListener: _positions,
                  initialScrollIndex: widget.controller.blockCount == 0
                      ? 0
                      : _listIndex(
                          (widget.initialScrollOrder ?? 0).clamp(
                            0,
                            widget.controller.blockCount > 0
                                ? widget.controller.blockCount - 1
                                : 0,
                          ),
                        ),
                  initialAlignment:
                      widget.initialScrollOrder == null || widget.alignFlush
                      ? 0
                      : 0.08,
                  padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
                  itemBuilder: (context, listIndex) {
                    if (_hasCover && listIndex == 0) {
                      return SizedBox(
                        key: const ValueKey('canonical-inline-cover'),
                        height: (constraints.maxHeight - 8).clamp(
                          100.0,
                          double.infinity,
                        ),
                        child: LibraryBookCoverArtwork(
                          path: widget.coverPath!,
                          title: widget.coverTitle,
                        ),
                      );
                    }
                    final order = _sourceOrder(listIndex);
                    _position ??= Scrollable.maybeOf(context)?.position;
                    if (_position == null || !_position!.hasPixels) {
                      _captureVisiblePosition();
                    }
                    final block = widget.controller.blockAt(order);
                    if (block == null) {
                      widget.controller.ensureWindow(order);
                      // Directional prefetch keeps ordinary sequential scrolling
                      // out of this path. Do not inject a fabricated row height:
                      // it changes the sliver geometry when real content arrives.
                      return const SizedBox.shrink();
                    }
                    return Container(
                      key: ValueKey(block.id),
                      color:
                          widget.narrationBlockId == block.id ||
                              widget.currentParagraphOrder == order
                          ? Theme.of(
                              context,
                            ).colorScheme.primary.withValues(alpha: .16)
                          : null,
                      child: withStudyLocationMarker(
                        _CanonicalBlockView(
                          sourceHash: widget.sourceHash,
                          onParagraphTap: () =>
                              widget.onParagraphTap?.call(order),
                          coverReplacementPath: widget.coverPath,
                          block: librarySourcePresentationBlock(
                            block,
                            sourceHash: widget.sourceHash,
                          ),
                          isSourceLinkTarget:
                              widget.sourceLinkTargetBlockId == block.id,
                          expandMarginNotes:
                              widget.narrationMarginNotesBlockId == block.id,
                          color: widget.textColor,
                          isNightMode: widget.isNightMode,
                          readerBackground: widget.readerBackground,
                          sourceRoot: widget.sourceRoot,
                          loadEmbeddedImage: widget.loadEmbeddedImage,
                          fontScale: widget.fontScale,
                          showRefCode: widget.showRefCodes,
                          referenceLinkingEnabled:
                              widget.referenceLinkingEnabled,
                          citationResolves: widget.citationResolves,
                          highlightTerms: widget.highlightTerms,
                          markups:
                              widget.markupsByBlockId[block.id] ?? const [],
                          onSelectionChanged: (selection) =>
                              widget.onSelectionChanged?.call(block, selection),
                          onOpenSelectionMenu: widget.onOpenSelectionMenu,
                          onPlayMarginNotes: widget.onPlayMarginNotes == null
                              ? null
                              : () => widget.onPlayMarginNotes!(block),
                          onPlayMarginNote: widget.onPlayMarginNote == null
                              ? null
                              : (noteOrder, lineIndex) =>
                                    widget.onPlayMarginNote!(
                                      block,
                                      noteOrder,
                                      lineIndex,
                                    ),
                          onFollowLink: widget.onFollowLink == null
                              ? null
                              : (href) => widget.onFollowLink!(block, href),
                        ),
                        widget.studyMarkerForBlock?.call(block),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
  );
}

@visibleForTesting
List<({int noteOrder, int lineIndex, String text})>
canonicalMarginNoteParagraphs(Object? rawNotes) {
  final result = <({int noteOrder, int lineIndex, String text})>[];
  if (rawNotes is! List) return result;
  for (var noteOrder = 0; noteOrder < rawNotes.length; noteOrder++) {
    final note = rawNotes[noteOrder];
    if (note is! Map || note['text'] is! String) continue;
    final lines = (note['text'] as String)
        .replaceFirst(RegExp(r'^Margin notes\.\s*', caseSensitive: false), '')
        .split(RegExp(r'\r?\n'));
    var lineIndex = 0;
    for (final rawLine in lines) {
      final text = rawLine.trim();
      if (text.isEmpty) continue;
      result.add((noteOrder: noteOrder, lineIndex: lineIndex, text: text));
      lineIndex++;
    }
  }
  return result;
}

class _CanonicalBlockView extends StatefulWidget {
  const _CanonicalBlockView({
    required this.block,
    this.onParagraphTap,
    this.sourceHash,
    this.coverReplacementPath,
    required this.expandMarginNotes,
    required this.isSourceLinkTarget,
    required this.color,
    this.isNightMode = false,
    this.readerBackground,
    required this.sourceRoot,
    this.loadEmbeddedImage,
    required this.fontScale,
    required this.showRefCode,
    this.referenceLinkingEnabled = false,
    this.citationResolves,
    this.highlightTerms = const <String>[],
    this.markups = const [],
    required this.onSelectionChanged,
    required this.onOpenSelectionMenu,
    this.onPlayMarginNotes,
    this.onPlayMarginNote,
    this.onFollowLink,
  });
  final LibraryDocumentBlock block;
  final VoidCallback? onParagraphTap;
  final String? sourceHash;
  final String? coverReplacementPath;
  final bool expandMarginNotes;
  final bool isSourceLinkTarget;
  final Color color;
  final bool isNightMode;
  final Color? readerBackground;
  final Directory? sourceRoot;
  final Future<File?> Function(String)? loadEmbeddedImage;
  final double fontScale;
  final bool showRefCode;
  final bool referenceLinkingEnabled;
  final bool Function(String book, String locator)? citationResolves;
  final List<String> highlightTerms;
  final List<ElibraryMarkupRecord> markups;
  final ValueChanged<TextSelection>? onSelectionChanged;
  final VoidCallback? onOpenSelectionMenu;
  final VoidCallback? onPlayMarginNotes;
  final void Function(int noteOrder, int lineIndex)? onPlayMarginNote;
  final ValueChanged<String>? onFollowLink;

  @override
  State<_CanonicalBlockView> createState() => _CanonicalBlockViewState();
}

class _CanonicalBlockViewState extends State<_CanonicalBlockView> {
  final _linkRecognizers = <String, TapGestureRecognizer>{};
  var _hasSelection = false;
  final _selectableKey = GlobalKey();
  TextSelection? _tappedRange;
  final ExpansibleController _marginNotesController = ExpansibleController();

  String get _displayIndent =>
      librarySectionEpigraph(
        sourceHash: widget.sourceHash,
        href: widget.block.sourceHref,
        text: widget.block.plainText,
      )
      ? ''
      : libraryParagraphDisplayIndent(
          referenceCode: widget.block.sourceRefcode,
          sourceHash: widget.sourceHash,
          isParagraph:
              widget.block.blockType == LibraryDocumentBlockType.paragraph,
          alignment: LibraryFormattedContent.fromJson(
            widget.block.formattedContent,
          ).alignment,
        );

  TextSelection _sourceSelection(TextSelection selection) =>
      librarySourceSelectionFromDisplay(
        selection,
        prefixLength: _displayIndent.length,
      );

  @override
  void initState() {
    super.initState();
    // A virtualized paragraph can be mounted for the first time after its
    // margin-note cue has already become active. In that case there is no
    // didUpdateWidget transition, so open the disclosure after its first
    // frame as well.
    if (widget.expandMarginNotes) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _marginNotesController.expand();
      });
    }
  }

  EditableTextState? _editableText() {
    EditableTextState? editable;
    void visit(Element element) {
      if (element is StatefulElement && element.state is EditableTextState) {
        editable = element.state as EditableTextState;
      } else if (editable == null) {
        element.visitChildren(visit);
      }
    }

    (_selectableKey.currentContext as Element?)?.visitChildren(visit);
    return editable;
  }

  void _captureTappedRange(PointerDownEvent event) {
    _tappedRange = null;
    if (!event.down || widget.onOpenSelectionMenu == null || !_hasSelection)
      return;
    final editable = _editableText();
    if (editable == null) return;
    final selection = editable.currentTextEditingValue.selection;
    if (!selection.isValid || selection.isCollapsed) return;
    final render = editable.renderEditable;
    final point = render.globalToLocal(event.position);
    if (render
        .getBoxesForSelection(selection)
        .any((box) => box.toRect().contains(point))) {
      _tappedRange = selection;
    }
  }

  void _handleTextTap() {
    final range = _tappedRange;
    _tappedRange = null;
    if (range == null) {
      widget.onParagraphTap?.call();
      return;
    }
    final editable = _editableText();
    if (editable != null &&
        editable.currentTextEditingValue.selection != range) {
      editable.userUpdateTextEditingValue(
        editable.currentTextEditingValue.copyWith(selection: range),
        SelectionChangedCause.tap,
      );
    }
    _openSelectionMenuForRange(range);
  }

  void _openSelectionMenuForRange(TextSelection selection) {
    final sourceRange = _sourceSelection(selection);
    if (!sourceRange.isValid || sourceRange.isCollapsed) return;
    ContextMenuController.removeAny();
    widget.onSelectionChanged?.call(sourceRange);
    widget.onOpenSelectionMenu?.call();
  }

  GestureRecognizer? _recognizer(String href) {
    if (widget.onFollowLink == null ||
        !canonicalReaderSupportsLink(widget.block.sourceHref ?? '', href)) {
      return null;
    }
    return _linkRecognizers.putIfAbsent(
      href,
      () => TapGestureRecognizer()
        ..onTap = () {
          // A selected range belongs to the annotation flow; dragging or a long
          // press on a linked number must not unexpectedly navigate away.
          if (!_hasSelection) widget.onFollowLink?.call(href);
        },
    );
  }

  @override
  void didUpdateWidget(covariant _CanonicalBlockView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.expandMarginNotes && !oldWidget.expandMarginNotes) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _marginNotesController.expand();
      });
    }
    if (oldWidget.block.id != widget.block.id ||
        oldWidget.block.formattedContent != widget.block.formattedContent) {
      for (final recognizer in _linkRecognizers.values) {
        recognizer.dispose();
      }
      _linkRecognizers.clear();
      _hasSelection = false;
      _tappedRange = null;
    }
  }

  @override
  void dispose() {
    for (final recognizer in _linkRecognizers.values) {
      recognizer.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final block = widget.block, color = widget.color;
    final sourceRoot = widget.sourceRoot, fontScale = widget.fontScale;
    final showRefCode = widget.showRefCode,
        highlightTerms = widget.highlightTerms;
    final markups = widget.markups;
    // Hide page markers already stored by canonicalizer v5. New imports omit
    // them at ingestion, while this compatibility guard cleans existing
    // libraries without requiring the original EPUB archive to still exist.
    if (canonicalBlockIsPrintPageMarker(block)) {
      return const SizedBox.shrink();
    }
    if (block.blockType == LibraryDocumentBlockType.horizontalRule) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Divider(),
      );
    }
    final formatted = LibraryFormattedContent.fromJson(block.formattedContent);
    // Keep archived source fragments addressable without rendering duplicates.
    if (formatted.metadata['content_role'] == 'superseded_source_fragment') {
      return const SizedBox.shrink();
    }
    if (block.blockType == LibraryDocumentBlockType.image) {
      if (widget.coverReplacementPath != null &&
          RegExp(
            r'(^|/)cover\.(xhtml|html|htm)$',
            caseSensitive: false,
          ).hasMatch(block.sourceHref ?? '')) {
        return const SizedBox.shrink();
      }
      Map<String, Object?>? imageNode;
      for (final node in formatted.nodes) {
        if (node['type'] == 'image') {
          imageNode = node;
          break;
        }
      }
      final source = imageNode?['source']?.toString() ?? '';
      Widget buildImage(File? file) {
        if (file == null) {
          return _CanonicalImageFallback(color: color, alt: block.plainText);
        }
        final rotation = imageNode?['rotation_degrees'];
        return CanonicalReaderImage(
          file: file,
          rotationDegrees:
              rotation is int && const [0, 90, 180, 270].contains(rotation)
              ? rotation
              : 0,
          semanticLabel: block.plainText.isEmpty ? null : block.plainText,
          errorBuilder: (_, _, _) =>
              _CanonicalImageFallback(color: color, alt: block.plainText),
        );
      }

      final loader = widget.loadEmbeddedImage;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: loader != null
            ? FutureBuilder<File?>(
                key: ValueKey(source),
                future: loader(source),
                builder: (context, snapshot) =>
                    snapshot.connectionState == ConnectionState.waiting
                    ? const SizedBox(height: 48)
                    : buildImage(snapshot.data),
              )
            : buildImage(
                sourceRoot == null
                    ? null
                    : resolveCanonicalLocalImage(
                        sourceRoot: sourceRoot,
                        source: source,
                      ).file,
              ),
      );
    }
    final heading = block.blockType == LibraryDocumentBlockType.heading;
    final numberedSection = heading
        ? libraryNumberedSection(
            sourceHash: widget.sourceHash,
            anchor: block.sourceAnchor,
            text: block.plainText,
          )
        : null;
    final epigraph = librarySectionEpigraph(
      sourceHash: widget.sourceHash,
      href: block.sourceHref,
      text: block.plainText,
    );
    final outline = formatted.metadata['content_role'] == 'chapter_outline';
    final quotation = block.blockType == LibraryDocumentBlockType.quotation;
    final poem = block.blockType == LibraryDocumentBlockType.poem;
    final relativeSize = formatted.metadata['relative_font_scale'];
    final blockFontScale = relativeSize is num && relativeSize.isFinite
        ? relativeSize.clamp(0.7, 2.0).toDouble()
        : 1.0;
    final base = TextStyle(
      color: color,
      fontSize:
          (formatted.metadata['font_scale_basis'] == 'body'
              ? 18
              : heading
              ? 24
              : outline
              ? 16
              : 18) *
          fontScale *
          blockFontScale,
      height: heading ? 1.3 : 1.6,
      fontWeight: heading
          ? FontWeight.w800
          : widget.isSourceLinkTarget
          ? FontWeight.w700
          : FontWeight.w400,
      fontStyle: quotation || epigraph ? FontStyle.italic : null,
    );
    final align = switch (numberedSection != null || epigraph
        ? 'center'
        : formatted.alignment) {
      'center' => TextAlign.center,
      'right' => TextAlign.right,
      'justify' => TextAlign.justify,
      'end' => TextAlign.end,
      _ => TextAlign.start,
    };
    final tableRows = formatted.metadata['table_rows'];
    if (tableRows is List && tableRows.isNotEmpty) {
      final rows = tableRows
          .map(
            (row) => (row as List)
                .map((cell) => Map<String, Object?>.from(cell as Map))
                .toList(),
          )
          .toList();
      final columns = rows
          .map(
            (row) => row.fold<int>(
              0,
              (sum, cell) => sum + (cell['colspan'] as int? ?? 1),
            ),
          )
          .reduce((a, b) => a > b ? a : b);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final minWidth = columns > 2 ? columns * 150.0 * fontScale : 0.0;
            final width = constraints.maxWidth < minWidth
                ? minWidth
                : constraints.maxWidth;
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: width,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: rows
                      .map(
                        (row) => IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final cell in row)
                                SizedBox(
                                  width:
                                      width *
                                      (cell['colspan'] as int? ?? 1) /
                                      columns,
                                  child: Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      border: Border.all(
                                        color: color.withValues(alpha: .45),
                                      ),
                                    ),
                                    child: SelectableText.rich(
                                      TextSpan(
                                        style: base,
                                        children: canonicalInlineTextSpans(
                                          block: block,
                                          formatted: LibraryFormattedContent(
                                            nodes: (cell['nodes'] as List)
                                                .map(
                                                  (node) =>
                                                      Map<String, Object?>.from(
                                                        node as Map,
                                                      ),
                                                )
                                                .toList(),
                                          ),
                                          bodyStyle: cell['header'] == true
                                              ? base.copyWith(
                                                  fontWeight: FontWeight.bold,
                                                )
                                              : base,
                                          referenceStyle: base,
                                          showReferenceCode: false,
                                          highlightTerms: highlightTerms,
                                          linkRecognizer:
                                              widget.referenceLinkingEnabled
                                              ? _recognizer
                                              : null,
                                          citationResolves:
                                              widget.citationResolves,
                                        ),
                                      ),
                                      textAlign: switch (cell['alignment']) {
                                        'center' => TextAlign.center,
                                        'right' => TextAlign.right,
                                        'justify' => TextAlign.justify,
                                        'end' => TextAlign.end,
                                        'left' || 'start' => TextAlign.start,
                                        _ =>
                                          cell['header'] == true
                                              ? TextAlign.center
                                              : TextAlign.start,
                                      },
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
            );
          },
        ),
      );
    }
    final content = Padding(
      padding: EdgeInsets.only(
        top: formatted.metadata['compact_centered_paragraph'] == true
            ? 0
            : heading
            ? 20
            : 6,
        bottom: formatted.metadata['compact_centered_paragraph'] == true
            ? 0
            : heading
            ? 12
            : 14,
        left: quotation ? 12 : 0,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Listener(
              onPointerDown: _captureTappedRange,
              onPointerCancel: (_) => _tappedRange = null,
              child: SelectableText.rich(
                TextSpan(
                  style: base,
                  children: [
                    if (_displayIndent.isNotEmpty)
                      TextSpan(text: _displayIndent, semanticsLabel: ''),
                    ...canonicalInlineTextSpans(
                      block: block,
                      formatted: formatted,
                      bodyStyle: base,
                      referenceStyle: base.copyWith(
                        fontSize: base.fontSize! * .72,
                        color: color.withValues(alpha: .65),
                        fontWeight: FontWeight.w500,
                      ),
                      showReferenceCode: showRefCode,
                      highlightTerms: highlightTerms,
                      markups: markups,
                      linkRecognizer: widget.referenceLinkingEnabled
                          ? _recognizer
                          : null,
                      citationResolves: widget.citationResolves,
                      isNightMode: widget.isNightMode,
                      readerBackground: widget.readerBackground,
                    ),
                  ],
                ),
                key: _selectableKey,
                textAlign: align,
                style: poem ? base.copyWith(fontFamily: 'monospace') : base,
                onSelectionChanged: (selection, _) {
                  _hasSelection = !selection.isCollapsed;
                  widget.onSelectionChanged?.call(_sourceSelection(selection));
                },
                onTap: _handleTextTap,
                contextMenuBuilder: (context, editable) {
                  final selection = editable.currentTextEditingValue.selection;
                  final sourceRange = _sourceSelection(selection);
                  return AdaptiveTextSelectionToolbar.buttonItems(
                    anchors: editable.contextMenuAnchors,
                    buttonItems: [
                      if (widget.onOpenSelectionMenu != null &&
                          sourceRange.isValid &&
                          !sourceRange.isCollapsed)
                        ContextMenuButtonItem(
                          label: 'Range Actions',
                          onPressed: () =>
                              _openSelectionMenuForRange(selection),
                        ),
                      ...editable.contextMenuButtonItems,
                    ],
                  );
                },
              ),
            ),
            if (formatted.metadata['margin_notes'] is List &&
                (formatted.metadata['margin_notes'] as List).isNotEmpty)
              Theme(
                data: Theme.of(
                  context,
                ).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  controller: _marginNotesController,
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  iconColor: color,
                  collapsedIconColor: color,
                  title: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Margin notes · ${block.sourceRefcode ?? ''}',
                          style: base.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (widget.onPlayMarginNotes != null)
                        IconButton(
                          tooltip: 'Play margin notes',
                          icon: const Icon(Icons.play_arrow),
                          color: color,
                          onPressed: widget.onPlayMarginNotes,
                        ),
                    ],
                  ),
                  children: [
                    for (final entry in canonicalMarginNoteParagraphs(
                      formatted.metadata['margin_notes'],
                    ).indexed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (widget.onPlayMarginNote != null)
                              IconButton(
                                tooltip: 'Play this margin note',
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.only(right: 6),
                                constraints: const BoxConstraints(
                                  minWidth: 34,
                                  minHeight: 34,
                                ),
                                icon: const Icon(Icons.play_arrow, size: 20),
                                color: color,
                                onPressed: () => widget.onPlayMarginNote!(
                                  entry.$2.noteOrder,
                                  entry.$2.lineIndex,
                                ),
                              ),
                            Expanded(
                              child: SelectableText.rich(
                                TextSpan(
                                  children: [
                                    ...canonicalMarginNoteTextSpans(
                                      text: entry.$2.text,
                                      bodyStyle: base,
                                      linkStyle: base.copyWith(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.primary,
                                        decoration: TextDecoration.underline,
                                        decorationColor: Theme.of(
                                          context,
                                        ).colorScheme.primary,
                                      ),
                                      linkRecognizer:
                                          widget.referenceLinkingEnabled
                                          ? _recognizer
                                          : null,
                                      citationResolves: widget.citationResolves,
                                    ),
                                    if (showRefCode)
                                      TextSpan(
                                        text:
                                            '  MN · ${block.sourceRefcode ?? 'Unnumbered'} · ${entry.$1 + 1}',
                                        style: base.copyWith(
                                          fontSize: base.fontSize! * .72,
                                          fontWeight: FontWeight.w600,
                                          color: color.withValues(alpha: .62),
                                        ),
                                      ),
                                  ],
                                ),
                                style: base,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
    return numberedSection == null
        ? content
        : LibrarySectionDivider(
            section: numberedSection,
            color: color,
            fontScale: fontScale,
            child: content,
          );
  }
}

@visibleForTesting
bool canonicalBlockIsPrintPageMarker(LibraryDocumentBlock block) {
  if (!RegExp(r'^\d{1,4}$').hasMatch(block.plainText.trim())) return false;
  final formatted = LibraryFormattedContent.fromJson(block.formattedContent);
  if (formatted.metadata['classification_reason'] ==
      'numeric-only heading treated as page marker, not a real heading') {
    return true;
  }
  if (block.blockType != LibraryDocumentBlockType.listItem) return false;
  final href = (block.sourceHref ?? '').toLowerCase();
  return href.contains('toc.') ||
      href.contains('/toc') ||
      href.contains('nav.') ||
      href.contains('/nav');
}

/// Development-only command seam for explicit proof controls. Ordinary pixel
/// autoscroll never calls this object, so diagnostic jump counts can distinguish
/// a user-requested reposition from continuous scrolling.
class CanonicalLibraryProofCommands {
  void Function(int order)? _jump;
  int explicitJumpCount = 0;

  bool get isAttached => _jump != null;

  void jumpToOrder(int order) {
    final callback = _jump;
    if (callback == null) return;
    explicitJumpCount++;
    callback(order);
  }

  void _attach(void Function(int order) callback) => _jump = callback;
  void _detach() => _jump = null;
}

class _CanonicalImageFallback extends StatelessWidget {
  const _CanonicalImageFallback({required this.color, required this.alt});
  final Color color;
  final String alt;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: alt,
    child: Column(
      key: const ValueKey('canonical-image-fallback'),
      children: <Widget>[
        Icon(Icons.broken_image_outlined, color: color),
        if (alt.isNotEmpty) Text(alt, style: TextStyle(color: color)),
      ],
    ),
  );
}
