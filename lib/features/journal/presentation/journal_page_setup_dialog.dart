import 'package:flutter/material.dart';

import '../data/journal_page_setup.dart';

Future<JournalPageSetup?> showJournalPageSetup(
  BuildContext context,
  JournalPageSetup initial,
) {
  var paper = initial.paper;
  var landscape = initial.landscape;
  var margins = initial.margins;
  var pageNumbers = initial.pageNumbers;
  var chapterHeaders = initial.chapterHeaders;
  var hideFirstNumber = initial.hideFirstNumber;
  var hideChapterNumbers = initial.hideChapterNumbers;
  var custom = initial.edges != null;
  var error = '';
  var gutter = initial.binderGutter == 0
      ? '0'
      : (initial.binderGutter / 72)
            .toStringAsFixed(4)
            .replaceFirst(RegExp(r'\.?0+$'), '');
  final values = {
    for (final edge in ['left', 'right', 'top', 'bottom'])
      edge:
          (((initial.edgeMap?[edge] ?? margins.points ?? 48) / 72)
                  .toStringAsFixed(4))
              .replaceFirst(RegExp(r'\.?0+$'), ''),
  };

  return showDialog<JournalPageSetup>(
    context: context,
    barrierDismissible: false,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('Page Setup'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InputDecorator(
              decoration: const InputDecoration(labelText: 'Paper size'),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<JournalPaper>(
                  value: paper,
                  isExpanded: true,
                  items: [
                    for (final size in JournalPaper.values)
                      DropdownMenuItem(value: size, child: Text(size.label)),
                  ],
                  onChanged: (value) => setState(() => paper = value ?? paper),
                ),
              ),
            ),
            const SizedBox(height: 12),
            InputDecorator(
              decoration: const InputDecoration(labelText: 'Orientation'),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<bool>(
                  value: landscape,
                  isExpanded: true,
                  items: const [
                    DropdownMenuItem(value: false, child: Text('Portrait')),
                    DropdownMenuItem(value: true, child: Text('Landscape')),
                  ],
                  onChanged: (value) =>
                      setState(() => landscape = value ?? landscape),
                ),
              ),
            ),
            const SizedBox(height: 12),
            InputDecorator(
              decoration: const InputDecoration(labelText: 'Margins'),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: custom ? 'custom' : margins.name,
                  isExpanded: true,
                  items: [
                    for (final option in JournalMargins.values)
                      DropdownMenuItem(
                        value: option.name,
                        child: Text(option.label),
                      ),
                    const DropdownMenuItem(
                      value: 'custom',
                      child: Text('Custom'),
                    ),
                  ],
                  onChanged: (value) => setState(() {
                    custom = value == 'custom';
                    error = '';
                    if (!custom && value != null)
                      margins = JournalMargins.values.byName(value);
                  }),
                ),
              ),
            ),
            if (custom) ...[
              for (final edge in values.keys)
                TextFormField(
                  key: ValueKey(edge),
                  initialValue: values[edge],
                  decoration: InputDecoration(
                    labelText:
                        '${edge[0].toUpperCase()}${edge.substring(1)} margin (in)',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (value) => values[edge] = value,
                ),
            ],
            const SizedBox(height: 12),
            TextFormField(
              initialValue: gutter,
              decoration: const InputDecoration(
                labelText: 'Extra binder gutter (in)',
                helperText: 'Odd pages: left. Even pages: right.',
                helperMaxLines: 2,
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (value) => gutter = value,
            ),
            const SizedBox(height: 12),
            InputDecorator(
              decoration: const InputDecoration(labelText: 'Page numbers'),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<JournalPageNumbers>(
                  value: pageNumbers,
                  isExpanded: true,
                  items: [
                    for (final option in JournalPageNumbers.values)
                      DropdownMenuItem(
                        value: option,
                        child: Text(option.label),
                      ),
                  ],
                  onChanged: (value) =>
                      setState(() => pageNumbers = value ?? pageNumbers),
                ),
              ),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Chapter title in header'),
              value: chapterHeaders,
              onChanged: (value) =>
                  setState(() => chapterHeaders = value ?? false),
            ),
            if (pageNumbers != JournalPageNumbers.none) ...[
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Hide number on first page'),
                value: hideFirstNumber,
                onChanged: (value) =>
                    setState(() => hideFirstNumber = value ?? false),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Hide numbers on chapter-opening pages'),
                value: hideChapterNumbers,
                onChanged: (value) =>
                    setState(() => hideChapterNumbers = value ?? false),
              ),
            ],
            if (error.isNotEmpty) Text(error),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final edges = custom
                  ? readJournalEdges(
                      values.map(
                        (key, value) => MapEntry(
                          key,
                          (double.tryParse(value.replaceAll(',', '.')) ??
                                  double.nan) *
                              72,
                        ),
                      ),
                    )
                  : null;
              final gutterInches = gutter.trim().isEmpty
                  ? 0.0
                  : double.tryParse(gutter.replaceAll(',', '.'));
              if (gutterInches == null ||
                  !gutterInches.isFinite ||
                  gutterInches < 0) {
                setState(() => error = 'Enter a binder gutter of 0 or more.');
                return;
              }
              final setup = JournalPageSetup(
                paper: paper,
                landscape: landscape,
                margins: margins,
                edges: edges,
                binderGutter: gutterInches * 72,
                pageNumbers: pageNumbers,
                chapterHeaders: chapterHeaders,
                hideFirstNumber: hideFirstNumber,
                hideChapterNumbers: hideChapterNumbers,
                chapterTitleStyle: initial.chapterTitleStyle,
                chapterTitleFormats: initial.chapterTitleFormats,
                headerNumberStyle: initial.headerNumberStyle,
                footerNumberStyle: initial.footerNumberStyle,
                headerHtml: initial.headerHtml,
                footerHtml: initial.footerHtml,
              );
              if ((custom && edges == null) || !setup.fitsPaper) {
                setState(
                  () => error =
                      'Margins and gutter must leave at least half an inch for text.',
                );
                return;
              }
              Navigator.pop(context, setup);
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    ),
  );
}
