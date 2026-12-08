import 'package:flutter/material.dart';

import '../../../core/theme/reader_toolbar_badge.dart';

import 'presentation_prep/presentation_ui_helpers.dart';
import 'viewer_reference_title.dart';
import 'highlight_render.dart';
import 'highlight_paint_button.dart';
import 'reader_tag_button.dart';

class ViewerTopBar extends StatelessWidget {
  const ViewerTopBar({
    super.key,
    required this.bookName,
    required this.chapter,
    required this.verse,
    required this.fontScale,
    required this.baseBibleFontSize,
    required this.onSearch,
    this.onPaintSelection,
    this.onColorSetup,
    this.highlightColor,
    this.highlightName,
    required this.onSavedPresentations,
    required this.onStandardTag,
    required this.onDollarTag,
    required this.onRapidTag,
    required this.activeFamily,
    required this.onTopics,
    required this.onChoosePassage,
    this.onOpenJournal,
    this.onBibleVersions,
    this.roundedToolbar = false,
  });

  final String bookName;
  final int chapter;
  final int? verse;
  final double fontScale;
  final double baseBibleFontSize;
  final VoidCallback onSearch;
  final VoidCallback? onPaintSelection;
  final VoidCallback? onColorSetup;
  final Color? highlightColor;
  final String? highlightName;
  final VoidCallback onSavedPresentations;
  final VoidCallback onStandardTag;
  final VoidCallback onDollarTag;
  final VoidCallback onRapidTag;
  final ReaderTagFamily? activeFamily;
  final VoidCallback onTopics;
  final VoidCallback onChoosePassage;
  final VoidCallback? onOpenJournal;
  final VoidCallback? onBibleVersions;
  final bool roundedToolbar;

  Widget _iconFace(Widget icon) => roundedToolbar
      ? ReaderToolbarBadge(outlineOnly: true, child: icon)
      : icon;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) =>
        constraints.maxWidth >=
            (onBibleVersions == null
                ? (onOpenJournal == null ? 700 : 768)
                : (onOpenJournal == null ? 768 : 850))
        ? _buildWide(context)
        : _buildPhone(context),
  );

  Widget _journalButton(double extent, double iconSize) => IconButton(
    tooltip: 'Journal',
    constraints: BoxConstraints.tightFor(width: extent, height: extent),
    padding: EdgeInsets.zero,
    onPressed: onOpenJournal,
    icon: _iconFace(Icon(Icons.edit_note, size: iconSize)),
  );

  Widget _versionsButton(double extent, double iconSize) => IconButton(
    tooltip: 'Bible Versions',
    constraints: BoxConstraints.tightFor(width: extent, height: extent),
    padding: EdgeInsets.zero,
    onPressed: onBibleVersions,
    icon: _iconFace(Icon(Icons.view_week_outlined, size: iconSize)),
  );

  // ─── Phone / narrow layout ───────────────────────────────────────────────

  Widget _buildPhone(BuildContext context) {
    final theme = Theme.of(context);
    final compact = MediaQuery.sizeOf(context).width < 420;
    final actionExtent = compact ? 44.0 : 46.0;
    final inset = compact ? 6.0 : 10.0;
    final iconSize = presentationScaledSize(
      context,
      21,
      fontScale,
      min: 20,
      max: 26,
    );
    final titleStyle =
        theme.textTheme.headlineSmall?.copyWith(
          fontWeight: FontWeight.w700,
          color: theme.colorScheme.onSurface,
        ) ??
        const TextStyle(fontSize: 20, fontWeight: FontWeight.w700);

    final titleText = verse != null
        ? '$bookName $chapter:$verse'
        : '$bookName $chapter';

    return Material(
      key: const ValueKey('viewer-phone-two-row-toolbar'),
      color: theme.colorScheme.surface,
      child: SafeArea(
        bottom: false,
        child: _phoneTwoRows(
          context,
          actionExtent: actionExtent,
          inset: inset,
          iconSize: iconSize,
          titleStyle: titleStyle,
          titleText: titleText,
          compact: compact,
        ),
      ),
    );
  }

  // Two-row portrait layout: row 1 = navigation + title, row 2 = action buttons.
  Widget _phoneTwoRows(
    BuildContext context, {
    required double actionExtent,
    required double inset,
    required double iconSize,
    required TextStyle titleStyle,
    required String titleText,
    required bool compact,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          key: const ValueKey('viewer-phone-toolbar-row-1'),
          height: kToolbarHeight,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: inset),
            child: LayoutBuilder(
              builder: (context, constraints) {
                // Reserve equal space on both sides of the reference so its
                // center is the screen center, independent of action widths.
                final navigationWidth = 2 * 48.0;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: _leftButtons(
                          context,
                          actionExtent: actionExtent,
                          iconSize: iconSize,
                        ),
                      ),
                    ),
                    Center(
                      child: SizedBox(
                        width: (constraints.maxWidth - 2 * navigationWidth)
                            .clamp(40.0, double.infinity),
                        child: _titleInkWell(titleText, titleStyle),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (onBibleVersions != null)
                            _versionsButton(actionExtent, iconSize),
                          if (onOpenJournal != null)
                            _journalButton(actionExtent, iconSize),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        SizedBox(
          key: const ValueKey('viewer-phone-toolbar-row-2'),
          height: kToolbarHeight,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: inset),
            child: Row(
              children: [
                ..._paintButtons(context),
                ..._rightButtons(
                  context,
                  actionExtent: actionExtent,
                  iconSize: iconSize,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _leftButtons(
    BuildContext context, {
    required double actionExtent,
    required double iconSize,
  }) {
    return [
      IconButton(
        key: const ValueKey('viewer-back-button'),
        constraints: BoxConstraints.tightFor(
          width: actionExtent,
          height: actionExtent,
        ),
        padding: EdgeInsets.zero,
        onPressed: () => Navigator.of(context).maybePop(),
        icon: _iconFace(Icon(Icons.arrow_back, size: iconSize)),
      ),
      IconButton(
        key: const ValueKey('viewer-search-button'),
        constraints: BoxConstraints.tightFor(
          width: actionExtent,
          height: actionExtent,
        ),
        padding: EdgeInsets.zero,
        onPressed: onSearch,
        icon: _iconFace(Icon(Icons.search, size: iconSize)),
      ),
    ];
  }

  List<Widget> _paintButtons(BuildContext context) {
    final theme = Theme.of(context);
    final outline = roundedToolbar ? ReaderToolbarBadge.outline(context) : null;
    final preview = highlightColor == null
        ? null
        : resolveHighlightRender(
            highlightColor!,
            theme.brightness == Brightness.dark,
          );
    return [
      if (onColorSetup != null) ...[
        HighlightPaintButton(
          key: const ValueKey('viewer-paint-selection'),
          onPressed: onPaintSelection,
          compact: true,
          roundedToolbar: roundedToolbar,
        ),
        Tooltip(
          message: 'Colors: ${highlightName ?? 'choose a default color'}',
          child: TextButton(
            key: const ValueKey('viewer-highlight-color'),
            onPressed: onColorSetup,
            style: TextButton.styleFrom(
              minimumSize: const Size(72, 44),
              fixedSize: const Size(76, 44),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              shape: outline,
              side: outline?.side,
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
              decoration: BoxDecoration(
                color: preview?.backgroundColor,
                border: Border.all(color: theme.colorScheme.outline),
                borderRadius: BorderRadius.circular(3),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'Colors',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(fontSize: 11, color: preview?.textColor),
                ),
              ),
            ),
          ),
        ),
      ],
    ];
  }

  // Equal-width cells spread the phone actions across the complete second row
  // while preserving the wide toolbar order.
  List<Widget> _rightButtons(
    BuildContext context, {
    required double actionExtent,
    required double iconSize,
  }) {
    Widget cell(String key, Widget child) {
      return Expanded(
        key: ValueKey(key),
        child: Center(child: child),
      );
    }

    return [
      cell(
        'viewer-phone-action-cell-standard-tag',
        ReaderTagButtons(
          fontScale: fontScale,
          minimumButtonExtent: 44,
          activeFamily: activeFamily,
          roundedToolbar: roundedToolbar,
          showStandard: true,
          showDollar: false,
          showRapid: false,
          onStandardTap: onStandardTag,
          onDollarTap: onDollarTag,
          onRapidTap: onRapidTag,
        ),
      ),
      cell(
        'viewer-phone-action-cell-topics',
        IconButton(
          key: const ValueKey('viewer-topics-button'),
          constraints: BoxConstraints.tightFor(
            width: actionExtent,
            height: actionExtent,
          ),
          padding: EdgeInsets.zero,
          onPressed: onTopics,
          icon: _iconFace(Icon(Icons.list_alt, size: iconSize)),
          tooltip: 'Topics',
        ),
      ),
      cell(
        'viewer-phone-action-cell-rapid-tag',
        ReaderTagButtons(
          fontScale: fontScale,
          minimumButtonExtent: 44,
          activeFamily: activeFamily,
          roundedToolbar: roundedToolbar,
          showStandard: false,
          showDollar: false,
          showRapid: true,
          onStandardTap: onStandardTag,
          onDollarTap: onDollarTag,
          onRapidTap: onRapidTag,
        ),
      ),
    ];
  }

  Widget _titleInkWell(String titleText, TextStyle titleStyle) {
    return InkWell(
      key: const ValueKey('viewer-reference-control'),
      borderRadius: BorderRadius.circular(6),
      onTap: onChoosePassage,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            titleText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: titleStyle,
          ),
        ),
      ),
    );
  }

  // ─── Wide layout (iPad / macOS) ───────────────────────────────────────────

  Widget _buildWide(BuildContext context) {
    final theme = Theme.of(context);
    const actionExtent = 48.0;
    const inset = 10.0;
    final baseTitleStyle =
        theme.textTheme.headlineSmall?.copyWith(
          fontWeight: FontWeight.w700,
          color: theme.colorScheme.onSurface,
        ) ??
        const TextStyle(fontSize: 20, fontWeight: FontWeight.w700);
    final readingFontSize =
        (theme.textTheme.bodyLarge?.fontSize ?? 16) * fontScale;
    final iconSize = presentationScaledSize(
      context,
      23,
      fontScale,
      min: 20,
      max: 26,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final barWidth = constraints.maxWidth;
        final titleWidth = (barWidth * 0.30).clamp(72.0, 320.0);
        final halfBar = barWidth / 2.0;
        final halfTitle = titleWidth / 2.0;
        const clusterGap = 16.0;
        final tagLeft = halfBar + halfTitle + clusterGap;

        return Material(
          color: theme.colorScheme.surface,
          child: SafeArea(
            bottom: false,
            child: SizedBox(
              height: kToolbarHeight,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: inset),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned(
                      left: 0,
                      width: halfBar - halfTitle - inset,
                      top: 0,
                      bottom: 0,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            constraints: BoxConstraints.tightFor(
                              width: actionExtent,
                              height: actionExtent,
                            ),
                            padding: EdgeInsets.zero,
                            onPressed: () => Navigator.of(context).maybePop(),
                            icon: _iconFace(
                              Icon(Icons.arrow_back, size: iconSize),
                            ),
                          ),
                          IconButton(
                            constraints: BoxConstraints.tightFor(
                              width: actionExtent,
                              height: actionExtent,
                            ),
                            padding: EdgeInsets.zero,
                            onPressed: onSearch,
                            icon: _iconFace(Icon(Icons.search, size: iconSize)),
                          ),
                          ..._paintButtons(context),
                        ],
                      ),
                    ),
                    Align(
                      alignment: Alignment.center,
                      child: InkWell(
                        key: const ValueKey('viewer-reference-control'),
                        borderRadius: BorderRadius.circular(6),
                        onTap: onChoosePassage,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          child: SizedBox(
                            width: titleWidth,
                            child: ViewerReferenceTitle(
                              bookName: bookName,
                              chapter: chapter,
                              verse: verse,
                              baseStyle: baseTitleStyle,
                              minimumFontSize: readingFontSize,
                              maxWidth: titleWidth,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: tagLeft,
                      right: 0,
                      top: 0,
                      bottom: 0,
                      child: Row(
                        children:
                            [
                                  ReaderTagButtons(
                                    fontScale: fontScale,
                                    activeFamily: activeFamily,
                                    roundedToolbar: roundedToolbar,
                                    showDollar: false,
                                    showRapid: false,
                                    onStandardTap: onStandardTag,
                                    onDollarTap: onDollarTag,
                                    onRapidTap: onRapidTag,
                                  ),
                                  if (onBibleVersions != null)
                                    _versionsButton(44, iconSize),
                                  if (onOpenJournal != null)
                                    _journalButton(44, iconSize),
                                  IconButton(
                                    constraints: BoxConstraints.tightFor(
                                      width: actionExtent,
                                      height: actionExtent,
                                    ),
                                    padding: EdgeInsets.zero,
                                    onPressed: onTopics,
                                    icon: _iconFace(
                                      Icon(Icons.list_alt, size: iconSize),
                                    ),
                                    tooltip: 'Topics',
                                  ),
                                  ReaderTagButtons(
                                    fontScale: fontScale,
                                    activeFamily: activeFamily,
                                    roundedToolbar: roundedToolbar,
                                    showStandard: false,
                                    showDollar: false,
                                    onStandardTap: onStandardTag,
                                    onDollarTap: onDollarTag,
                                    onRapidTap: onRapidTag,
                                  ),
                                ]
                                .map(
                                  (button) =>
                                      Expanded(child: Center(child: button)),
                                )
                                .toList(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
