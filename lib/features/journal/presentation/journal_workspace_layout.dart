import 'package:flutter/material.dart';

enum JournalPaneMode { split, journalOnly, sourcesOnly }

/// Keeps both sides in stable tree slots so editor undo/selection and nested
/// source navigation survive phone tabs, pane hiding and window resizing.
class JournalWorkspaceLayout extends StatelessWidget {
  const JournalWorkspaceLayout({
    super.key,
    required this.editor,
    required this.sources,
    required this.mode,
    required this.phoneSources,
    required this.fraction,
    required this.onPhoneSources,
    required this.onFraction,
    required this.onDragEnd,
    this.focus = false,
    this.showPhoneTabs = true,
  });
  final Widget editor, sources;
  static const splitViewMinWidth = 760.0;

  // The source pane hosts its own toolbar (Bible markup tools, tabs, etc.).
  // ViewerTopBar itself only switches into its narrowest ("compact") phone
  // layout below 420pt, so that's the floor this pane can safely be
  // squeezed to; above it, the toolbar fits with room to spare. A persisted
  // or dragged fraction must never be allowed to go past that floor.
  static const _minSourcePaneWidth = 420.0;

  static double _maxFraction(double totalWidth) =>
      (1 - (_minSourcePaneWidth + 10) / totalWidth).clamp(.35, .7);

  final JournalPaneMode mode;
  final bool phoneSources;
  final bool focus;
  final bool showPhoneTabs;
  final double fraction;
  final ValueChanged<bool> onPhoneSources;
  final ValueChanged<double> onFraction;
  final VoidCallback onDragEnd;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final wide = size.maxWidth >= splitViewMinWidth;
      final split = wide && mode == JournalPaneMode.split;
      final writerVisible = wide
          ? mode != JournalPaneMode.sourcesOnly
          : !phoneSources;
      final sourceVisible = wide
          ? mode != JournalPaneMode.journalOnly
          : phoneSources;
      final effectiveFraction = wide
          ? fraction.clamp(.35, _maxFraction(size.maxWidth))
          : fraction;
      final sourceWidth = wide && (split || !sourceVisible)
          ? size.maxWidth * (1 - effectiveFraction) - 10
          : size.maxWidth;
      final editorWidth = wide && (split || !writerVisible)
          ? size.maxWidth * effectiveFraction
          : size.maxWidth;
      return Column(
        children: [
          if (!wide && !focus && showPhoneTabs)
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                  value: false,
                  label: Text('Write'),
                  icon: Icon(Icons.edit_note),
                ),
                ButtonSegment(
                  value: true,
                  label: Text('Sources'),
                  icon: Icon(Icons.menu_book),
                ),
              ],
              selected: {phoneSources},
              onSelectionChanged: (value) => onPhoneSources(value.single),
            ),
          Expanded(
            child: Stack(
              children: [
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: editorWidth,
                  child: Offstage(offstage: !writerVisible, child: editor),
                ),
                Positioned(
                  right: 0,
                  top: 0,
                  bottom: 0,
                  width: sourceWidth,
                  child: Offstage(
                    offstage: !sourceVisible,
                    child: MediaQuery(
                      data: MediaQuery.of(
                        context,
                      ).copyWith(size: Size(sourceWidth, size.maxHeight)),
                      child: sources,
                    ),
                  ),
                ),
                if (split)
                  Positioned(
                    left: editorWidth,
                    top: 0,
                    bottom: 0,
                    width: 10,
                    child: GestureDetector(
                      onHorizontalDragUpdate: (details) => onFraction(
                        (fraction + details.delta.dx / size.maxWidth).clamp(
                          .35,
                          _maxFraction(size.maxWidth),
                        ),
                      ),
                      onHorizontalDragEnd: (_) => onDragEnd(),
                      child: MouseRegion(
                        cursor: SystemMouseCursors.resizeColumn,
                        child: ColoredBox(
                          color: Theme.of(
                            context,
                          ).dividerColor.withValues(alpha: .25),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    },
  );
}
