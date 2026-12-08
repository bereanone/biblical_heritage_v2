import 'package:flutter/material.dart';

import 'tag_dialog_styles.dart';
import 'reader_selection_help.dart';

enum ViewerRangeAction {
  playFromHere,
  copyNoCitation,
  copyWithCitation,
  highlight,
  clearMarkup,
  addHashTag,
  addStudyNote,
  addDollarTag,
  addToMemory,
  addToPromises,
  viewTags,
  extendRange,
  resetRange,
}

class ViewerRangeActionsPayload {
  const ViewerRangeActionsPayload({
    required this.label,
    required this.previewText,
    required this.startLabel,
    required this.endLabel,
  });

  final String label;
  final String previewText;
  final String startLabel;
  final String endLabel;
}

Future<ViewerRangeAction?> showViewerRangeActionsSheet(
  BuildContext context, {
  required ViewerRangeActionsPayload payload,
  required double fontScale,
  bool allowPromises = false,
  bool allowPlayback = false,
  bool allowStudyNotes = false,
  bool allowCopy = true,
  bool verseMarkupOnly = false,
  String playbackLabel = 'Play from here',
  String memoryLabel = 'Add to Memory',
  String selectionHelp = readerSelectionHelp,
}) {
  final theme = Theme.of(context);
  return showModalBottomSheet<ViewerRangeAction>(
    context: context,
    isScrollControlled: true,
    isDismissible: true,
    constraints: const BoxConstraints(maxWidth: 920),
    backgroundColor: theme.colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    clipBehavior: Clip.antiAlias,
    builder: (sheetContext) {
      final colorScheme = theme.colorScheme;
      final mediaQuery = MediaQuery.of(sheetContext);
      return SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: mediaQuery.size.height * 0.82),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Range Actions',
                      style: TagDialogStyles.titleTextStyle(
                        theme,
                        fontScale,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.15,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Selection help',
                    icon: const Icon(Icons.help_outline),
                    onPressed: () => showDialog<void>(
                      context: sheetContext,
                      builder: (helpContext) => AlertDialog(
                        title: const Text('Selection help'),
                        content: SingleChildScrollView(
                          child: Text(selectionHelp),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(helpContext).pop(),
                            child: const Text('Close'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                payload.label,
                style: TagDialogStyles.bodyTextStyle(
                  theme,
                  fontScale,
                  color: TagDialogStyles.mutedBody(theme),
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      payload.previewText,
                      style: TagDialogStyles.bodyTextStyle(
                        theme,
                        fontScale,
                        color: TagDialogStyles.title(theme),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      payload.label,
                      style: TagDialogStyles.bodyTextStyle(
                        theme,
                        fontScale,
                        color: TagDialogStyles.mutedBody(theme),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  if (allowPlayback)
                    _ActionButton(
                      icon: Icons.play_arrow_rounded,
                      label: playbackLabel,
                      fontScale: fontScale,
                      onTap: () => Navigator.of(
                        sheetContext,
                      ).pop(ViewerRangeAction.playFromHere),
                    ),
                  if (allowCopy)
                    _ActionButton(
                      icon: Icons.copy_outlined,
                      label: 'Copy No Citation',
                      fontScale: fontScale,
                      onTap: () => Navigator.of(
                        sheetContext,
                      ).pop(ViewerRangeAction.copyNoCitation),
                    ),
                  if (allowCopy)
                    _ActionButton(
                      icon: Icons.assignment_outlined,
                      label: 'Copy With Citation',
                      fontScale: fontScale,
                      onTap: () => Navigator.of(
                        sheetContext,
                      ).pop(ViewerRangeAction.copyWithCitation),
                    ),
                  _ActionButton(
                    icon: Icons.format_paint_outlined,
                    label: verseMarkupOnly ? 'Highlight Verses' : 'Highlight',
                    fontScale: fontScale,
                    onTap: () => Navigator.of(
                      sheetContext,
                    ).pop(ViewerRangeAction.highlight),
                  ),
                  _ActionButton(
                    icon: Icons.layers_clear_outlined,
                    label: verseMarkupOnly
                        ? 'Clear Verse Highlight'
                        : 'Clear Markup',
                    fontScale: fontScale,
                    onTap: () => Navigator.of(
                      sheetContext,
                    ).pop(ViewerRangeAction.clearMarkup),
                  ),
                  _ActionButton(
                    icon: Icons.tag_outlined,
                    label: 'Add # Tag',
                    fontScale: fontScale,
                    onTap: () => Navigator.of(
                      sheetContext,
                    ).pop(ViewerRangeAction.addHashTag),
                  ),
                  _ActionButton(
                    icon: Icons.attach_money_outlined,
                    label: 'Choose # Tag',
                    fontScale: fontScale,
                    onTap: () => Navigator.of(
                      sheetContext,
                    ).pop(ViewerRangeAction.addDollarTag),
                  ),
                  _ActionButton(
                    icon: Icons.tag,
                    label: 'View # Tags',
                    fontScale: fontScale,
                    onTap: () => Navigator.of(
                      sheetContext,
                    ).pop(ViewerRangeAction.viewTags),
                  ),
                  if (allowStudyNotes)
                    _ActionButton(
                      icon: Icons.edit_note,
                      label: 'Add Study Note',
                      fontScale: fontScale,
                      onTap: () => Navigator.of(
                        sheetContext,
                      ).pop(ViewerRangeAction.addStudyNote),
                    ),
                  _ActionButton(
                    icon: Icons.menu_book_outlined,
                    label: memoryLabel,
                    fontScale: fontScale,
                    onTap: () => Navigator.of(
                      sheetContext,
                    ).pop(ViewerRangeAction.addToMemory),
                  ),
                  if (allowPromises)
                    _ActionButton(
                      icon: Icons.bookmark_add_outlined,
                      label: 'Add to promise lists',
                      fontScale: fontScale,
                      onTap: () => Navigator.of(
                        sheetContext,
                      ).pop(ViewerRangeAction.addToPromises),
                    ),
                  _ActionButton(
                    icon: Icons.unfold_more,
                    label: 'Extend Range',
                    fontScale: fontScale,
                    onTap: () => Navigator.of(
                      sheetContext,
                    ).pop(ViewerRangeAction.extendRange),
                  ),
                  _ActionButton(
                    icon: Icons.close_rounded,
                    label: 'Reset Range',
                    fontScale: fontScale,
                    onTap: () => Navigator.of(
                      sheetContext,
                    ).pop(ViewerRangeAction.resetRange),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.fontScale,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final double fontScale;
  final VoidCallback? onTap;
  final bool enabled = true;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return OutlinedButton.icon(
      onPressed: enabled ? onTap : null,
      icon: Icon(icon, size: 18),
      label: Text(
        label,
        style: TagDialogStyles.buttonTextStyle(
          theme,
          fontScale,
          color: enabled
              ? colorScheme.primary
              : TagDialogStyles.disabledBody(theme),
          fontWeight: FontWeight.w700,
        ),
      ),
      style: OutlinedButton.styleFrom(
        foregroundColor: enabled
            ? colorScheme.primary
            : TagDialogStyles.disabledBody(theme),
        side: BorderSide(
          color: enabled
              ? colorScheme.outline.withValues(alpha: 0.45)
              : colorScheme.outline.withValues(alpha: 0.20),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}
