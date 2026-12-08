import 'package:flutter/material.dart';

import '../../dictionary/data/webster_dictionary.dart';
import '../../dictionary/presentation/webster_dictionary_dialog.dart';
import '../../reader/presentation/tag_dialog_styles.dart';

enum LibrarySelectionRangeAction {
  playFromHere,
  copyNoCitation,
  copyWithCitation,
  copyWithMarkup,
  copyWithMarkupAndCitation,
  highlight,
  underline,
  addHashTag,
  chooseHashTag,
  clearMarkup,
  resetRange,
}

class LibrarySelectionRangeActionsPayload {
  const LibrarySelectionRangeActionsPayload({
    required this.referenceLabel,
    required this.previewText,
    required this.enableClearMarkup,
  });

  final String referenceLabel;
  final String previewText;
  final bool enableClearMarkup;
}

Future<LibrarySelectionRangeAction?> showLibrarySelectionRangeActionsSheet(
  BuildContext context, {
  required LibrarySelectionRangeActionsPayload payload,
  required double fontScale,
  bool showPlayFromHere = true,
  bool showRichCopy = true,
  bool showUnderline = false,
  bool showBookMarkup = true,
  bool showBibleHighlight = false,
  Future<void> Function()? onTagVerses,
  Future<void> Function()? onAddMarginNote,
  Future<void> Function()? onAddStudyNote,
}) async {
  final theme = Theme.of(context);
  final marginNoteAction = Object();
  final defineAction = Object();
  final tagVersesAction = Object();
  final studyNoteAction = Object();
  final canDefine = websterLookupTerm(payload.previewText) != null;
  final result = await showModalBottomSheet<Object>(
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
      return SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * .9,
          ),
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Range Actions',
                    style: TagDialogStyles.titleTextStyle(
                      theme,
                      fontScale,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.15,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    payload.referenceLabel,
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
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      payload.previewText,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: TagDialogStyles.bodyTextStyle(
                        theme,
                        fontScale,
                        color: TagDialogStyles.title(theme),
                        fontWeight: FontWeight.w500,
                        height: 1.22,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (showPlayFromHere)
                        _SelectionActionButton(
                          icon: Icons.play_arrow,
                          label: 'Play from here',
                          fontScale: fontScale,
                          onTap: () => Navigator.of(
                            sheetContext,
                          ).pop(LibrarySelectionRangeAction.playFromHere),
                        ),
                      _SelectionActionButton(
                        icon: Icons.copy_outlined,
                        label: 'Copy No Citation',
                        fontScale: fontScale,
                        onTap: () => Navigator.of(
                          sheetContext,
                        ).pop(LibrarySelectionRangeAction.copyNoCitation),
                      ),
                      _SelectionActionButton(
                        icon: Icons.assignment_outlined,
                        label: 'Copy With Citation',
                        fontScale: fontScale,
                        onTap: () => Navigator.of(
                          sheetContext,
                        ).pop(LibrarySelectionRangeAction.copyWithCitation),
                      ),
                      if (canDefine)
                        _SelectionActionButton(
                          icon: Icons.menu_book_outlined,
                          label: 'Define',
                          fontScale: fontScale,
                          onTap: () =>
                              Navigator.pop(sheetContext, defineAction),
                        ),
                      if (showRichCopy)
                        _SelectionActionButton(
                          icon: Icons.copy_all_outlined,
                          label: 'Copy With Markup',
                          fontScale: fontScale,
                          onTap: () => Navigator.of(
                            sheetContext,
                          ).pop(LibrarySelectionRangeAction.copyWithMarkup),
                        ),
                      if (showRichCopy)
                        _SelectionActionButton(
                          icon: Icons.copy_all_outlined,
                          label: 'Copy Markup + Citation',
                          fontScale: fontScale,
                          onTap: () => Navigator.of(sheetContext).pop(
                            LibrarySelectionRangeAction
                                .copyWithMarkupAndCitation,
                          ),
                        ),
                      if (onAddMarginNote != null)
                        _SelectionActionButton(
                          icon: Icons.add_comment_outlined,
                          label: 'Add margin note',
                          fontScale: fontScale,
                          onTap: () =>
                              Navigator.pop(sheetContext, marginNoteAction),
                        ),
                      if (showBibleHighlight)
                        _SelectionActionButton(
                          icon: Icons.format_paint_outlined,
                          label: 'Highlight',
                          fontScale: fontScale,
                          onTap: () => Navigator.pop(
                            sheetContext,
                            LibrarySelectionRangeAction.highlight,
                          ),
                        ),
                      if (onTagVerses != null)
                        _SelectionActionButton(
                          icon: Icons.tag_outlined,
                          label: 'Add to default hashtag',
                          fontScale: fontScale,
                          onTap: () =>
                              Navigator.pop(sheetContext, tagVersesAction),
                        ),
                      if (showBookMarkup) ...[
                        _SelectionActionButton(
                          icon: Icons.format_paint_outlined,
                          label: 'Highlight',
                          fontScale: fontScale,
                          onTap: () => Navigator.of(
                            sheetContext,
                          ).pop(LibrarySelectionRangeAction.highlight),
                        ),
                        if (showUnderline)
                          _SelectionActionButton(
                            icon: Icons.format_underlined,
                            label: 'Underline',
                            fontScale: fontScale,
                            onTap: () => Navigator.of(
                              sheetContext,
                            ).pop(LibrarySelectionRangeAction.underline),
                          ),
                        _SelectionActionButton(
                          icon: Icons.layers_clear_outlined,
                          label: 'Clear Markup',
                          fontScale: fontScale,
                          enabled: payload.enableClearMarkup,
                          onTap: () => Navigator.of(
                            sheetContext,
                          ).pop(LibrarySelectionRangeAction.clearMarkup),
                        ),
                        _SelectionActionButton(
                          icon: Icons.tag_outlined,
                          label: 'Add # Tag',
                          fontScale: fontScale,
                          onTap: () => Navigator.of(
                            sheetContext,
                          ).pop(LibrarySelectionRangeAction.addHashTag),
                        ),
                        _SelectionActionButton(
                          icon: Icons.tag_outlined,
                          label: 'Choose # Tag',
                          fontScale: fontScale,
                          onTap: () => Navigator.of(
                            sheetContext,
                          ).pop(LibrarySelectionRangeAction.chooseHashTag),
                        ),
                        if (onAddStudyNote != null)
                          _SelectionActionButton(
                            icon: Icons.edit_note,
                            label: 'Add Study Note',
                            fontScale: fontScale,
                            onTap: () =>
                                Navigator.pop(sheetContext, studyNoteAction),
                          ),
                        _SelectionActionButton(
                          icon: Icons.menu_book_outlined,
                          label: 'Add to Memory',
                          fontScale: fontScale,
                          enabled: false,
                        ),
                        _SelectionActionButton(
                          icon: Icons.translate_outlined,
                          label: "Strong's",
                          fontScale: fontScale,
                          enabled: false,
                        ),
                      ],
                      _SelectionActionButton(
                        icon: Icons.close_rounded,
                        label: 'Reset Range',
                        fontScale: fontScale,
                        onTap: () => Navigator.of(
                          sheetContext,
                        ).pop(LibrarySelectionRangeAction.resetRange),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
  if (identical(result, marginNoteAction)) {
    await onAddMarginNote?.call();
    return null;
  }
  if (identical(result, studyNoteAction)) {
    await onAddStudyNote?.call();
    return null;
  }
  if (identical(result, tagVersesAction)) {
    await onTagVerses?.call();
    return null;
  }
  if (identical(result, defineAction)) {
    if (context.mounted) {
      await showWebsterDictionary(context, payload.previewText);
    }
    return null;
  }
  return result as LibrarySelectionRangeAction?;
}

class _SelectionActionButton extends StatelessWidget {
  const _SelectionActionButton({
    required this.icon,
    required this.label,
    required this.fontScale,
    this.onTap,
    this.enabled = true,
  });

  final IconData icon;
  final String label;
  final double fontScale;
  final VoidCallback? onTap;
  final bool enabled;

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

String buildLibrarySelectionClipboardText(
  String selectedText, {
  String? referenceLabel,
}) {
  final text = selectedText.trimRight();
  final reference = referenceLabel?.trim() ?? '';
  return reference.isEmpty
      ? text
      : text.isEmpty
      ? reference
      : '$text\n— $reference';
}
