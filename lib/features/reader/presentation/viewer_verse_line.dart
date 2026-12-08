import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../../journal/presentation/study_location_notes.dart';

import '../data/highlights_repository.dart';
import 'bible_visible_location_controller.dart';
import 'viewer_passage_models.dart';
import 'highlight_render.dart';
import 'viewer_markup_span_builder.dart';
import 'viewer_range_selection.dart';
import 'viewer_selection_style.dart';
import 'text_range_geometry.dart';

const bool _enableTextRangeGeometry = true;

class ViewerVerseLine extends StatelessWidget {
  const ViewerVerseLine({
    super.key,
    required this.line,
    required this.style,
    required this.isSelected,
    this.liveLocation,
    this.playbackLocation,
    this.hasUserMarkup = false,
    this.showChapterNumber = false,
    this.startsInRedLetter = false,
    this.isTagged = false,
    this.highlight,
    this.tokenHighlights = const <VerseHighlightRecord>[],
    this.isRangeSelected = false,
    required this.onTap,
    this.onVerseNumberTap,
    this.onOpenStudyNotes,
    this.onVerseNumberLongPress,
    this.onVerseNumberLongPressMoveDetails,
    this.rangeSelection,
    this.onTokenLongPress,
    this.onTokenLongPressEnd,
    this.onTokenLongPressMove,
    this.onTokenLongPressMoveDetails,
    this.underlineMappedStrongs = false,
    this.selectedMappedTokenIndex,
    this.onTapMappedPhrase,
    this.geometryRegistry,
    this.geometryScopeId,
    this.geometryRevision = 0,
  });

  final VerseLine line;
  final TextStyle style;
  final bool isSelected;
  final ValueListenable<BibleVisibleLocation?>? liveLocation;
  final BibleVisibleLocation? playbackLocation;
  final bool hasUserMarkup;
  final bool showChapterNumber;
  final bool startsInRedLetter;
  final bool isTagged;
  final VerseHighlightRecord? highlight;
  final List<VerseHighlightRecord> tokenHighlights;
  final bool isRangeSelected;
  final VoidCallback onTap;
  final VoidCallback? onVerseNumberTap;
  final VoidCallback? onOpenStudyNotes;
  final VoidCallback? onVerseNumberLongPress;
  final ValueChanged<LongPressMoveUpdateDetails>?
  onVerseNumberLongPressMoveDetails;
  final ViewerRangeSelection? rangeSelection;
  final ValueChanged<int>? onTokenLongPress;
  final VoidCallback? onTokenLongPressEnd;
  final ValueChanged<int>? onTokenLongPressMove;
  final ValueChanged<LongPressMoveUpdateDetails>? onTokenLongPressMoveDetails;
  final bool underlineMappedStrongs;
  final int? selectedMappedTokenIndex;
  final ValueChanged<ViewerMappedPhrase>? onTapMappedPhrase;
  final TextRangeGeometryRegistry? geometryRegistry;
  final String? geometryScopeId;
  final int geometryRevision;

  @override
  Widget build(BuildContext context) {
    final source = liveLocation;
    if (source == null) {
      return _buildLine(context, isSelected: isSelected);
    }
    return ValueListenableBuilder<BibleVisibleLocation?>(
      valueListenable: source,
      builder: (context, visible, _) {
        final active = resolveBibleActiveLocation(
          visibleLocation: visible,
          playbackLocation: playbackLocation,
        );
        return _buildLine(
          context,
          isSelected: active == null
              ? isSelected
              : active.blockId == line.blockId,
        );
      },
    );
  }

  Widget _buildLine(BuildContext context, {required bool isSelected}) {
    // A caller may have stale or incomplete window context after navigation.
    // Only an actual first verse can substitute a chapter heading for its label.
    final displayChapterNumber = showChapterNumber && line.verse == 1;
    final theme = Theme.of(context);
    final textDirection = Directionality.of(context);
    final brightness = theme.brightness;
    final redLetterColor = brightness == Brightness.dark
        ? const Color(0xFFFF3B30)
        : const Color(0xFFC62828);
    final chapterStyle = style.copyWith(
      fontSize: 24 * (1 + (fontScaleFromStyle(style) - 1) * 0.5),
      fontWeight: FontWeight.w500,
      height: 1.0,
      color: theme.colorScheme.onSurface.withValues(alpha: 0.72),
    );
    final numberStyle = style.copyWith(
      fontSize: 12 * fontScaleFromStyle(style),
      fontWeight: (liveLocation == null && isSelected) || isTagged || hasUserMarkup
          ? FontWeight.w700
          : FontWeight.w600,
      height: 1,
      color: theme.colorScheme.onSurface.withValues(
        alpha: isTagged ? 0.94 : 0.56,
      ),
    );
    final highlightSpec = highlight == null
        ? null
        : resolveHighlightRender(
            highlight!.color,
            brightness == Brightness.dark,
            layerType: HighlightLayerType.savedVerse,
            readerBackground: theme.scaffoldBackgroundColor,
          );
    final selectedBackground = viewerSelectedVerseColor(context);
    final baseTextColor = isSelected
        ? highlightForegroundForBackground(
            selectedBackground,
            semanticColor: theme.colorScheme.onSurface,
          )
        : highlightSpec?.textColor ?? theme.colorScheme.onSurface;
    final rangeSelectionSpec = resolveHighlightRender(
      theme.colorScheme.primary,
      brightness == Brightness.dark,
      layerType: HighlightLayerType.temporarySelection,
      readerBackground: theme.scaffoldBackgroundColor,
    );
    final verseBackground = highlightSpec?.backgroundColor;
    final rangeSelectionBackground = isRangeSelected
        ? (rangeSelection?.hasTokenSelection == true
              ? verseBackground
              : Color.alphaBlend(
                  rangeSelectionSpec.backgroundColor,
                  verseBackground ?? Colors.transparent,
                ))
        : verseBackground;
    final geometrySeeds = <TextRangeLayoutSeed>[];
    final textSpan = TextSpan(
      children: [
        buildViewerMarkupSpan(
          html: line.html,
          fallbackText: line.text,
          baseStyle: style.copyWith(color: baseTextColor),
          redLetterColor: redLetterColor,
          isNightMode: brightness == Brightness.dark,
          startsInRedLetter: startsInRedLetter,
          blockId: line.blockId,
          rangeSelection: rangeSelection,
          wordSelection: true,
          onTokenLongPress: onTokenLongPress,
          onTokenLongPressEnd: onTokenLongPressEnd,
          onTokenLongPressMove: onTokenLongPressMove,
          onTokenLongPressMoveDetails: onTokenLongPressMoveDetails,
          persistedHighlights: tokenHighlights,
          underlineMappedStrongs: underlineMappedStrongs,
          selectedMappedTokenIndex: selectedMappedTokenIndex,
        ),
      ],
    );

    if (geometryRegistry != null && line.blockId != null) {
      var offset = 0;
      final ranges = <int, List<int>>{};
      for (final segment in parseViewerMarkupSegments(
        html: line.html,
        fallbackText: line.text,
        baseStyle: style.copyWith(color: baseTextColor),
        redLetterColor: redLetterColor,
        startsInRedLetter: startsInRedLetter,
        splitWords: rangeSelection?.usesWordIndices == true,
      )) {
        final end = offset + segment.text.length;
        if ((rangeSelection?.usesWordIndices == true
                ? segment.wordIndex
                : segment.tokenIndex)
            case final int token) {
          final range = ranges.putIfAbsent(token, () => [offset, end]);
          range[1] = end;
        }
        offset = end;
      }
      for (final entry in ranges.entries) {
        geometrySeeds.add(
          TextRangeLayoutSeed(
            anchor: TextRangeAnchor.bible(
              scopeId: geometryScopeId ?? 'viewer:${line.blockId}',
              verseBlockId: line.blockId!,
              tokenIndex: entry.key,
            ),
            startOffset: entry.value[0],
            endOffset: entry.value[1],
          ),
        );
      }
    }
    final registry = geometryRegistry;
    final mappedTapEnabled =
        underlineMappedStrongs && onTapMappedPhrase != null;
    final richTextKey = mappedTapEnabled ? GlobalKey() : null;
    final richText = RichText(key: richTextKey, text: textSpan);
    final renderedText = _enableTextRangeGeometry && registry != null
        ? TextRangeGeometryReporter(
            registry: registry,
            scopeId: geometryScopeId ?? 'viewer:${line.blockId ?? 0}',
            sourceKind: TextRangeSourceKind.bible,
            text: textSpan,
            seeds: geometrySeeds,
            geometryRevision: geometryRevision,
            textDirection: textDirection,
            textAlign: TextAlign.start,
            child: richText,
          )
        : richText;
    final textWidget = !mappedTapEnabled
        ? renderedText
        : GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTapUp: (details) {
              final paragraph = richTextKey?.currentContext?.findRenderObject();
              if (paragraph is! RenderParagraph) {
                onTap();
                return;
              }
              final local = paragraph.globalToLocal(details.globalPosition);
              final position = paragraph.getPositionForOffset(local);
              final segments = parseViewerMarkupSegments(
                html: line.html,
                fallbackText: line.text,
                baseStyle: style.copyWith(color: baseTextColor),
                redLetterColor: redLetterColor,
                startsInRedLetter: startsInRedLetter,
              );
              final phrase = viewerMappedPhraseAtTextOffset(
                segments,
                position.offset,
              );
              if (phrase == null ||
                  !paragraph
                      .getBoxesForSelection(
                        TextSelection(
                          baseOffset: phrase.startOffset,
                          extentOffset: phrase.endOffset,
                        ),
                      )
                      .any((box) => box.toRect().inflate(2).contains(local))) {
                onTap();
                return;
              }
              onTapMappedPhrase!(phrase);
            },
            child: renderedText,
          );

    return Material(
      color: Colors.transparent,
      child: AnimatedContainer(
        duration: liveLocation == null
            ? const Duration(milliseconds: 180)
            : Duration.zero,
        curve: Curves.easeOut,
        width: double.infinity,
        padding: EdgeInsets.symmetric(
          // Moving the active marker must not change the scroll geometry.
          horizontal: liveLocation != null || isSelected ? 0 : 2,
          vertical: liveLocation != null || isSelected ? 0 : 1,
        ),
        decoration: BoxDecoration(
          color: isSelected
              ? selectedBackground
              : rangeSelectionBackground ?? Colors.transparent,
          borderRadius: BorderRadius.circular(isSelected ? 3 : 6),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _VerseGutter(
              chapter: line.chapter,
              verse: line.verse,
              showVerseNumber:
                  !displayChapterNumber || isTagged || onOpenStudyNotes != null,
              showChapterNumber: displayChapterNumber,
              chapterStyle: chapterStyle,
              numberStyle: isSelected
                  ? numberStyle.copyWith(color: baseTextColor)
                  : highlightSpec == null
                  ? numberStyle
                  : numberStyle.copyWith(color: highlightSpec.textColor),
              isTagged: isTagged,
              textDirection: textDirection,
              onTap: onVerseNumberTap,
              onOpenStudyNotes: onOpenStudyNotes,
              onLongPress: onVerseNumberLongPress,
              onLongPressMoveDetails: onVerseNumberLongPressMoveDetails,
            ),
            Expanded(
              child: InkWell(
                onTap: mappedTapEnabled ? null : onTap,
                borderRadius: BorderRadius.circular(isSelected ? 3 : 6),
                child: textWidget,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

double fontScaleFromStyle(TextStyle style) {
  final size = style.fontSize ?? 16;
  return size / 16;
}

class _VerseGutter extends StatelessWidget {
  const _VerseGutter({
    required this.chapter,
    required this.verse,
    required this.showVerseNumber,
    required this.showChapterNumber,
    required this.chapterStyle,
    required this.numberStyle,
    required this.isTagged,
    required this.textDirection,
    this.onTap,
    this.onOpenStudyNotes,
    this.onLongPress,
    this.onLongPressMoveDetails,
  });

  final int chapter;
  final int verse;
  final bool showVerseNumber;
  final bool showChapterNumber;
  final TextStyle chapterStyle;
  final TextStyle numberStyle;
  final bool isTagged;
  final TextDirection textDirection;
  final VoidCallback? onTap;
  final VoidCallback? onOpenStudyNotes;
  final VoidCallback? onLongPress;
  final ValueChanged<LongPressMoveUpdateDetails>? onLongPressMoveDetails;

  @override
  Widget build(BuildContext context) {
    final verseWidth = _measureTextWidth(
      context,
      '$verse',
      numberStyle,
      textDirection,
    ).ceilToDouble();
    // Reserve a 3-digit verse slot so chapters like Psalm 119 do not clip
    // once the verse numbers reach 100+ at larger font sizes.
    final reservedVerseWidth =
        _measureTextWidth(
          context,
          '888',
          numberStyle,
          textDirection,
        ).ceilToDouble() +
        4.0;
    final verseSlotWidth = verseWidth > reservedVerseWidth
        ? verseWidth
        : reservedVerseWidth;
    final chapterWidth = showChapterNumber
        ? _measureTextWidth(
            context,
            '$chapter',
            chapterStyle,
            textDirection,
          ).ceilToDouble()
        : 0.0;

    final contentWidth = showChapterNumber
        ? (chapterWidth > verseSlotWidth ? chapterWidth : verseSlotWidth)
        : verseSlotWidth;
    final width = contentWidth + 16.0;

    final number = GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: onTap,
      onLongPress: onLongPress,
      onLongPressMoveUpdate: onLongPressMoveDetails,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: width,
          minHeight: onOpenStudyNotes == null ? 48 : 22,
        ),
        child: Padding(
          padding: EdgeInsets.only(
            left: showChapterNumber ? 5 : 6,
            right: 6,
            top: 2,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (showChapterNumber)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    '$chapter',
                    style: chapterStyle,
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.clip,
                  ),
                ),
              _VerseNumberBadge(
                verse: verse,
                showVerseNumber: showVerseNumber,
                style: numberStyle,
                isTagged: isTagged,
              ),
            ],
          ),
        ),
      ),
    );
    if (onOpenStudyNotes == null) return number;
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          number,
          StudyLocationMarker(onPressed: onOpenStudyNotes!),
        ],
      ),
    );
  }
}

class _VerseNumberBadge extends StatelessWidget {
  const _VerseNumberBadge({
    required this.verse,
    required this.showVerseNumber,
    required this.style,
    required this.isTagged,
  });

  final int verse;
  final bool showVerseNumber;
  final TextStyle style;
  final bool isTagged;

  @override
  Widget build(BuildContext context) {
    if (!showVerseNumber) return const SizedBox.shrink();
    return Text(
      '$verse',
      style: isTagged
          ? style.copyWith(
              decoration: TextDecoration.underline,
              decorationColor: style.color,
              decorationThickness: 1.5,
            )
          : style,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.clip,
    );
  }
}

double _measureTextWidth(
  BuildContext context,
  String text,
  TextStyle style,
  TextDirection textDirection,
) {
  final textScaler = MediaQuery.textScalerOf(context);
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: textDirection,
    maxLines: 1,
    textScaler: textScaler,
  )..layout();
  return painter.width;
}
