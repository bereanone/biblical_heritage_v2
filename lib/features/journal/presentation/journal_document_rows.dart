import 'package:flutter/material.dart';

import 'journal_document_listing.dart';

/// One compact row of the documents window: the name with its date on the
/// first line, then the format and a one-line preview, like the file lists
/// in Word and Pages. A selected row is highlighted.
class JournalDocumentRow extends StatelessWidget {
  const JournalDocumentRow({
    super.key,
    required this.icon,
    required this.name,
    required this.nameTooltip,
    required this.type,
    this.typeTooltip,
    this.date,
    this.dateTooltip,
    this.location,
    this.preview = '',
    this.selected = false,
    this.openNow = false,
    this.actions = const [],
    this.onTap,
  });

  final IconData icon;
  final String name, nameTooltip, type, preview;
  final String? typeTooltip, date, dateTooltip, location;
  final bool selected, openNow;
  final List<Widget> actions;
  final VoidCallback? onTap;

  /// The document's name, with "Open now" and its date at the right.
  Widget _nameLine(ThemeData theme, JournalRowColors look, TextStyle? faint) =>
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Tooltip(
              message: nameTooltip,
              child: Text(
                name,
                softWrap: true,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w500,
                  color: look.text,
                ),
              ),
            ),
          ),
          if (openNow) const _OpenNowTag(),
          if (date case final date?)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 8, top: 2),
              child: Tooltip(
                message: dateTooltip ?? date,
                child: Text(date, style: faint),
              ),
            ),
        ],
      );

  /// The document's type, then the start of its text.
  Widget _typeLine(ThemeData theme, JournalRowColors look, TextStyle? faint) =>
      Row(
        children: [
          Tooltip(
            message: typeTooltip ?? type,
            child: Text(
              type,
              style: theme.textTheme.labelMedium?.copyWith(color: look.accent),
            ),
          ),
          if (preview.isNotEmpty) ...[
            Text('  ·  ', style: faint),
            Expanded(
              child: Text(
                preview,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: faint,
              ),
            ),
          ],
        ],
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final look = JournalRowColors.of(theme, selected: selected);
    final faint = theme.textTheme.bodySmall?.copyWith(color: look.faint);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: look.background ?? Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Semantics(
            selected: selected,
            button: onTap != null,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(8, 6, 4, 6),
              child: Row(
                children: [
                  Icon(icon, size: 22, color: look.accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _nameLine(theme, look, faint),
                        const SizedBox(height: 2),
                        _typeLine(theme, look, faint),
                        if (location case final location?)
                          Text(
                            location,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: faint,
                          ),
                      ],
                    ),
                  ),
                  IconTheme.merge(
                    data: IconThemeData(color: look.text),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: actions,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OpenNowTag extends StatelessWidget {
  const _OpenNowTag();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsetsDirectional.only(start: 8, top: 2),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        'Open now',
        style: Theme.of(
          context,
        ).textTheme.labelSmall?.copyWith(color: colors.onPrimaryContainer),
      ),
    );
  }
}

/// A small icon button for a row's pin and Trash actions.
class JournalRowAction extends StatelessWidget {
  const JournalRowAction({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    iconSize: 20,
    visualDensity: VisualDensity.compact,
    icon: Icon(icon),
  );
}

/// All / Documents / PDFs.
class JournalKindFilter extends StatelessWidget {
  const JournalKindFilter({
    super.key,
    required this.kind,
    required this.onChanged,
  });

  final JournalDocumentKind kind;
  final ValueChanged<JournalDocumentKind>? onChanged;

  @override
  Widget build(BuildContext context) => SegmentedButton<JournalDocumentKind>(
    showSelectedIcon: false,
    style: const ButtonStyle(
      visualDensity: VisualDensity.compact,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    segments: [
      for (final value in JournalDocumentKind.values)
        ButtonSegment(value: value, label: Text(value.label)),
    ],
    selected: {kind},
    onSelectionChanged: onChanged == null
        ? null
        : (selection) => onChanged!(selection.single),
  );
}

/// The labeled Sort menu: date modified, name or type.
class JournalSortMenu extends StatelessWidget {
  const JournalSortMenu({
    super.key,
    required this.sort,
    required this.onChanged,
  });

  final JournalDocumentSort sort;
  final ValueChanged<JournalDocumentSort> onChanged;

  @override
  Widget build(BuildContext context) => PopupMenuButton<JournalDocumentSort>(
    tooltip: 'Sort documents',
    initialValue: sort,
    onSelected: onChanged,
    itemBuilder: (_) => [
      for (final value in JournalDocumentSort.values)
        CheckedPopupMenuItem(
          value: value,
          checked: value == sort,
          child: Text(value.menuLabel),
        ),
    ],
    child: _LabeledMenuChild(icon: Icons.sort, label: 'Sort: ${sort.label}'),
  );
}

/// The face of a labeled pop-up menu button, such as "More ▾".
class JournalMenuLabel extends StatelessWidget {
  const JournalMenuLabel({super.key, required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) =>
      _LabeledMenuChild(icon: icon, label: label);
}

class _LabeledMenuChild extends StatelessWidget {
  const _LabeledMenuChild({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.labelLarge?.copyWith(color: color),
          ),
          Icon(Icons.arrow_drop_down, size: 18, color: color),
        ],
      ),
    );
  }
}

/// The colours of a documents-window row. A selected row is tinted with the
/// app's accent colour, and its text is light or dark by measured contrast,
/// so it stays readable in every theme.
class JournalRowColors {
  const JournalRowColors._({
    required this.background,
    required this.text,
    required this.faint,
    required this.accent,
  });

  factory JournalRowColors.of(ThemeData theme, {required bool selected}) {
    final colors = theme.colorScheme;
    if (!selected) {
      return JournalRowColors._(
        background: null,
        text: colors.onSurface,
        faint: colors.onSurfaceVariant,
        accent: colors.primary,
      );
    }
    final background = Color.alphaBlend(
      colors.primary.withValues(alpha: 0.22),
      colors.surface,
    );
    final text = journalContrast(colors.onSurface, background) >= 4.5
        ? colors.onSurface
        : (background.computeLuminance() > 0.4 ? Colors.black : Colors.white);
    final faint = Color.alphaBlend(text.withValues(alpha: 0.78), background);
    final accent = journalContrast(colors.primary, background) >= 3
        ? colors.primary
        : text;
    return JournalRowColors._(
      background: background,
      text: text,
      faint: faint,
      accent: accent,
    );
  }

  final Color? background;
  final Color text, faint, accent;
}

/// The WCAG contrast ratio between two colours, from 1 to 21.
double journalContrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (x > y ? x + 0.05 : y + 0.05) / (x > y ? y + 0.05 : x + 0.05);
}
