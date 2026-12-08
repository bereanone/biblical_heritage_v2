import 'package:flutter/material.dart';

bool useCompactJournalLessonLayout(BuildContext context) {
  final platform = Theme.of(context).platform;
  return (platform == TargetPlatform.android ||
          platform == TargetPlatform.iOS) &&
      MediaQuery.sizeOf(context).shortestSide < 600;
}

class JournalLessonNavigation extends StatelessWidget {
  const JournalLessonNavigation({
    super.key,
    required this.date,
    required this.weeklyTitle,
    required this.textScale,
    required this.onTextScaleChanged,
    required this.onStep,
    required this.onChooseDate,
    required this.onArchive,
    required this.onToday,
    required this.nextQuarter,
    required this.onNextQuarter,
    required this.compact,
  });

  final DateTime date;
  final String? weeklyTitle;
  final double textScale;
  final ValueChanged<double>? onTextScaleChanged;
  final ValueChanged<int> onStep;
  final VoidCallback onChooseDate, onArchive;
  final VoidCallback? onToday;
  final Future<DateTime?> nextQuarter;
  final ValueChanged<DateTime> onNextQuarter;
  final bool compact;

  VoidCallback? _resize(double delta) {
    final resize = onTextScaleChanged;
    final atLimit = delta < 0 ? textScale <= 0.6 : textScale >= 2.0;
    if (resize == null || atLimit) return null;
    return () => resize((textScale + delta).clamp(0.6, 2.0));
  }

  Widget _step(int days, IconData icon, String label) => IconButton(
    tooltip: label,
    onPressed: () => onStep(days),
    icon: Icon(icon),
  );

  Widget _dateRow(BuildContext context, {Widget? options}) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      _step(-7, Icons.skip_previous, 'Previous week'),
      _step(-1, Icons.chevron_left, 'Previous day'),
      Flexible(
        child: TextButton(
          onPressed: onChooseDate,
          child: Text(
            MaterialLocalizations.of(context).formatMediumDate(date),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
      _step(1, Icons.chevron_right, 'Next day'),
      _step(7, Icons.skip_next, 'Next week'),
      if (options != null) options,
    ],
  );

  Widget _optionsMenu(DateTime? upcoming) => PopupMenuButton<VoidCallback>(
    tooltip: 'Lesson options',
    onSelected: (action) => action(),
    itemBuilder: (_) => [
      if (onTextScaleChanged != null) ...[
        PopupMenuItem(
          value: _resize(-0.1),
          enabled: _resize(-0.1) != null,
          child: const Text('Decrease lesson text size'),
        ),
        PopupMenuItem(
          value: _resize(0.1),
          enabled: _resize(0.1) != null,
          child: const Text('Increase lesson text size'),
        ),
      ],
      PopupMenuItem(value: onArchive, child: const Text('Archive')),
      if (onToday case final goToToday?)
        PopupMenuItem(value: goToToday, child: const Text('Today')),
      if (upcoming != null)
        PopupMenuItem(
          value: () => onNextQuarter(upcoming),
          child: const Text('Next quarter'),
        ),
    ],
  );

  Widget _desktopOptions(DateTime? upcoming) => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      if (onTextScaleChanged != null) ...[
        IconButton(
          tooltip: 'Decrease lesson text size',
          icon: const Icon(Icons.text_decrease),
          onPressed: _resize(-0.1),
        ),
        IconButton(
          tooltip: 'Increase lesson text size',
          icon: const Icon(Icons.text_increase),
          onPressed: _resize(0.1),
        ),
      ],
      TextButton(onPressed: onArchive, child: const Text('Archive')),
      if (onToday case final goToToday?)
        TextButton(onPressed: goToToday, child: const Text('Today')),
      if (upcoming != null)
        IconButton(
          tooltip: 'Next quarter',
          icon: const Icon(Icons.cloud_download_outlined),
          onPressed: () => onNextQuarter(upcoming),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: nextQuarter,
    builder: (context, snapshot) {
      final upcoming = snapshot.data;
      if (compact) return _dateRow(context, options: _optionsMenu(upcoming));
      return Column(
        children: [
          _dateRow(context),
          if (weeklyTitle case final title?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium!.apply(fontSizeFactor: textScale),
              ),
            ),
          _desktopOptions(upcoming),
        ],
      );
    },
  );
}
