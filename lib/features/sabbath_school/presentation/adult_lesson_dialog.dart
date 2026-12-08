import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../library/presentation/library_verse_popup.dart';
import '../data/adult_lesson_repository.dart';

class AdultLessonReturnPosition {
  const AdultLessonReturnPosition._({
    required this.day,
    required this.selectedDate,
    required this.nextQuarter,
    required this.savedCopy,
    required this.message,
    required this.scrollOffset,
    required this.expanded,
    required this.loadedVerses,
  });

  final AdultLessonDay day;
  final DateTime? selectedDate;
  final DateTime? nextQuarter;
  final bool savedCopy;
  final String? message;
  final double scrollOffset;
  final Map<String, bool> expanded;
  final Map<String, List<LibraryPopupVerse>> loadedVerses;
}

typedef AdultLessonPassage = ({
  int blockId,
  AdultLessonReturnPosition position,
});

Future<AdultLessonPassage?> showAdultLessonDialog(
  BuildContext context,
  double fontScale, {
  AdultLessonReturnPosition? returnPosition,
}) => showDialog<AdultLessonPassage>(
  context: context,
  builder: (_) => AdultLessonDialog(
    repository: AdultLessonRepository.instance,
    fontScale: fontScale,
    returnPosition: returnPosition,
  ),
);

class AdultLessonDialog extends StatefulWidget {
  const AdultLessonDialog({
    super.key,
    required this.repository,
    required this.fontScale,
    this.returnPosition,
    this.loadVerses = loadLibraryPopupVerses,
  });

  final AdultLessonRepository repository;
  final AdultLessonReturnPosition? returnPosition;
  final Future<List<LibraryPopupVerse>> Function(String) loadVerses;
  final double fontScale;

  @override
  State<AdultLessonDialog> createState() => _AdultLessonDialogState();
}

class _AdultLessonDialogState extends State<AdultLessonDialog> {
  AdultLessonDay? _day;
  DateTime? _selectedDate;
  DateTime? _nextQuarter;
  bool _refreshing = true;
  int _dateRequest = 0;
  bool _savedCopy = false;
  final _expanded = <String, bool>{};
  final _loadedVerses = <String, List<LibraryPopupVerse>>{};
  late final ScrollController _scroll;
  Timer? _retry;
  String? _message;

  DateTime get _displayedDate =>
      _selectedDate ?? _day?.date ?? lessonDate(DateTime.now());

  bool _isCurrentRequest(int request) => mounted && request == _dateRequest;

  void _stepDate(int days) =>
      unawaited(_browse(_displayedDate.add(Duration(days: days))));

  @override
  void initState() {
    super.initState();
    final position = widget.returnPosition;
    _scroll = ScrollController(
      initialScrollOffset: position?.scrollOffset ?? 0,
    );
    if (position != null) {
      _day = position.day;
      _selectedDate = position.selectedDate;
      _nextQuarter = position.nextQuarter;
      _savedCopy = position.savedCopy;
      _message = position.message;
      _expanded.addAll(position.expanded);
      _loadedVerses.addAll(position.loadedVerses);
      _refreshing = false;
      return;
    }
    unawaited(_start());
    _retry = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_selectedDate == null &&
          !_refreshing &&
          (_savedCopy ||
              _message != null ||
              _day?.date != lessonDate(DateTime.now()))) {
        unawaited(_refresh());
      }
    });
  }

  @override
  void dispose() {
    _retry?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    try {
      await widget.repository.enableUpdates();
    } on Exception {
      // The current session can still fetch or show the saved day.
    }
    if (mounted && _dateRequest == 0) await _refresh();
  }

  Future<void> _refresh() async {
    final today = lessonDate(DateTime.now());
    final request = ++_dateRequest;
    setState(() {
      if (_selectedDate != null) {
        _resetReadingView();
        _day = null;
        _savedCopy = false;
      }
      _selectedDate = null;
      _nextQuarter = null;
      _refreshing = true;
      _message = null;
    });
    AdultLessonDay? saved;
    try {
      final exact = await widget.repository.saved(today);
      saved = exact?.references.isNotEmpty == true
          ? exact
          : await widget.repository.lastSavedTexts(today);
    } on Exception {
      // An unavailable cache does not prevent an online refresh.
    }
    if (!_isCurrentRequest(request)) return;
    setState(() {
      _day = saved;
      _savedCopy = saved != null;
    });
    try {
      final fresh = await widget.repository.refresh(today);
      if (!_isCurrentRequest(request)) return;
      setState(() {
        _day = fresh;
        _savedCopy = false;
      });
    } on SocketException {
      if (_isCurrentRequest(request)) {
        _showRefreshFailure(connectionUnavailable: true);
      }
    } on TimeoutException {
      if (_isCurrentRequest(request)) {
        _showRefreshFailure(connectionUnavailable: true);
      }
    } on Exception {
      if (_isCurrentRequest(request)) _showRefreshFailure();
    } on TypeError {
      if (_isCurrentRequest(request)) _showRefreshFailure();
    } finally {
      if (_isCurrentRequest(request)) {
        setState(() => _refreshing = false);
        unawaited(_checkNextQuarter(_displayedDate, request));
      }
    }
  }

  Future<void> _checkNextQuarter(DateTime from, int request) async {
    final next = await widget.repository.nextPublishedQuarter(from);
    if (_isCurrentRequest(request) && _displayedDate == from) {
      setState(() => _nextQuarter = next);
    }
  }

  void _showRefreshFailure({bool connectionUnavailable = false}) =>
      setState(() {
        final problem = connectionUnavailable
            ? 'The app couldn’t reach Sabbath School Net.'
            : 'Sabbath School Net didn’t return usable readings for this date.';
        _message = _day == null ? problem : '$problem Showing saved texts.';
      });

  Future<void> _pickDate() async {
    final today = DateTime.now();
    final displayed = _displayedDate;
    final first = DateTime(2016);
    final initial = DateTime(displayed.year, displayed.month, displayed.day);
    final date = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(first) || initial.isAfter(today)
          ? today
          : initial,
      firstDate: first,
      lastDate: today,
      helpText: 'Browse archived lesson dates',
    );
    if (!mounted || date == null) return;
    await _browse(lessonDate(date));
  }

  Future<void> _browse(DateTime date) async {
    final request = ++_dateRequest;
    setState(() {
      _resetReadingView();
      _selectedDate = date;
      _nextQuarter = null;
      _day = null;
      _savedCopy = false;
      _refreshing = true;
      _message = null;
    });
    try {
      final saved = await widget.repository.saved(date);
      if (!_isCurrentRequest(request)) return;
      if (saved != null) {
        setState(() {
          _day = saved;
          _savedCopy = true;
        });
        if (saved.weeklyTitle != null) return;
      }
      final day = await widget.repository.loadDate(date);
      if (!_isCurrentRequest(request)) return;
      setState(() {
        _day = day;
        _savedCopy = false;
      });
    } on Exception {
      if (_isCurrentRequest(request) && _day == null) _showMissingDate();
    } on TypeError {
      if (_isCurrentRequest(request) && _day == null) _showMissingDate();
    } finally {
      if (_isCurrentRequest(request)) {
        setState(() => _refreshing = false);
        unawaited(_checkNextQuarter(date, request));
      }
    }
  }

  void _showMissingDate() => setState(() {
    _message = 'Bible texts for this date are unavailable. Try again online.';
  });

  void _resetReadingView() {
    _expanded.clear();
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<List<LibraryPopupVerse>> _loadVerses(String reference) async =>
      _loadedVerses[reference] ??= await widget.loadVerses(reference);

  void _openVerse(int blockId) {
    final day = _day;
    if (day == null || ModalRoute.of(context)?.isCurrent != true) return;
    Navigator.of(context).pop<AdultLessonPassage>((
      blockId: blockId,
      position: AdultLessonReturnPosition._(
        day: day,
        selectedDate: _selectedDate,
        nextQuarter: _nextQuarter,
        savedCopy: _savedCopy,
        message: _message,
        scrollOffset: _scroll.hasClients ? _scroll.offset : 0,
        expanded: Map.unmodifiable(_expanded),
        loadedVerses: Map.unmodifiable(_loadedVerses),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final day = _day;
    final displayedDate = _displayedDate;
    final compact = MediaQuery.sizeOf(context).width < 440;
    Widget step(int days, IconData icon, String label) => IconButton(
      tooltip: label,
      onPressed: () => _stepDate(days),
      constraints: compact
          ? const BoxConstraints.tightFor(width: 44, height: 44)
          : null,
      padding: compact ? EdgeInsets.zero : null,
      icon: Icon(icon),
    );
    return PrimaryScrollController(
      controller: _scroll,
      automaticallyInheritForPlatforms: TargetPlatform.values.toSet(),
      child: AlertDialog(
        title: const Text('Adult Sabbath School Bible Texts'),
        insetPadding: EdgeInsets.symmetric(
          horizontal: compact ? 12 : 40,
          vertical: 24,
        ),
        contentPadding: EdgeInsets.fromLTRB(
          compact ? 12 : 24,
          20,
          compact ? 12 : 24,
          24,
        ),
        scrollable: true,
        content: SizedBox(
          width: 520,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_refreshing) const LinearProgressIndicator(),
              Row(
                children: [
                  step(-7, Icons.skip_previous, 'Previous week'),
                  step(-1, Icons.chevron_left, 'Previous day'),
                  Expanded(
                    child: Text(
                      '${MaterialLocalizations.of(context).formatFullDate(displayedDate)}'
                      '${day != null && _savedCopy ? ' · Saved' : ''}',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  step(1, Icons.chevron_right, 'Next day'),
                  step(7, Icons.skip_next, 'Next week'),
                ],
              ),
              if (_message case final message?)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(message),
                ),
              if (day?.weeklyTitle case final title?)
                Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 8),
                  child: Center(
                    child: Text(
                      title,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ),
              if (day != null)
                if (day.references.isEmpty)
                  const Text('No Bible texts are listed for this lesson day.')
                else
                  for (final (index, reference) in day.references.indexed)
                    _LessonPassage(
                      key: ValueKey((day.date, reference)),
                      reference: reference,
                      initiallyExpanded: _expanded[reference] ?? index == 0,
                      initialVerses: _loadedVerses[reference],
                      fontScale: widget.fontScale,
                      loadVerses: () => _loadVerses(reference),
                      onExpansionChanged: (expanded) =>
                          _expanded[reference] = expanded,
                      onOpenVerse: _openVerse,
                    ),
            ],
          ),
        ),
        actions: [
          if (_nextQuarter case final next?)
            IconButton(
              tooltip: 'Next quarter',
              onPressed: _refreshing ? null : () => _browse(next),
              icon: const Icon(Icons.cloud_download_outlined),
            ),
          TextButton(
            onPressed: _refreshing ? null : _pickDate,
            child: const Text('Archive'),
          ),
          if (_selectedDate != null)
            TextButton(
              onPressed: _refreshing ? null : _refresh,
              child: const Text('Today'),
            ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

// SSNet sometimes assigns two entire books as a single reading.
final _wholeBookPair = RegExp(
  r'^[1-3] and [1-3] [A-Za-z ]+$',
  caseSensitive: false,
);

class _LessonPassage extends StatefulWidget {
  const _LessonPassage({
    super.key,
    required this.reference,
    required this.initiallyExpanded,
    required this.initialVerses,
    required this.fontScale,
    required this.loadVerses,
    required this.onExpansionChanged,
    required this.onOpenVerse,
  });

  final String reference;
  final bool initiallyExpanded;
  final List<LibraryPopupVerse>? initialVerses;
  final double fontScale;
  final Future<List<LibraryPopupVerse>> Function() loadVerses;
  final ValueChanged<bool> onExpansionChanged;
  final ValueChanged<int> onOpenVerse;

  @override
  State<_LessonPassage> createState() => _LessonPassageState();
}

class _LessonPassageState extends State<_LessonPassage> {
  Future<List<LibraryPopupVerse>>? _verses;

  @override
  void initState() {
    super.initState();
    if (widget.initiallyExpanded &&
        !_wholeBookPair.hasMatch(widget.reference)) {
      _verses = widget.loadVerses();
    }
  }

  @override
  Widget build(BuildContext context) =>
      _wholeBookPair.hasMatch(widget.reference)
      ? ListTile(title: Text(widget.reference), contentPadding: EdgeInsets.zero)
      : ExpansionTile(
          title: Text(widget.reference),
          tilePadding: EdgeInsets.zero,
          initiallyExpanded: widget.initiallyExpanded,
          onExpansionChanged: (expanded) {
            widget.onExpansionChanged(expanded);
            if (expanded && _verses == null) {
              final verses = widget.loadVerses();
              setState(() {
                _verses = verses;
              });
            }
          },
          children: [
            if (_verses case final verses?)
              FutureBuilder(
                future: verses,
                initialData: widget.initialVerses,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text(
                        'This reference could not be opened in the Bible.',
                      ),
                    );
                  }
                  final rows = snapshot.data;
                  if (rows == null) return const LinearProgressIndicator();
                  final theme = Theme.of(context);
                  final style = theme.textTheme.bodyLarge!.copyWith(
                    fontSize: 16 * widget.fontScale,
                  );
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final verse in rows)
                          Tooltip(
                            message: 'Open ${verse.label} in Bible',
                            child: SelectableText.rich(
                              TextSpan(
                                style: style,
                                children: [
                                  TextSpan(
                                    text: '${verse.target.verse}  ',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  verse.buildSpan(
                                    baseStyle: style,
                                    redLetterColor: theme.colorScheme.error,
                                    isNightMode:
                                        theme.brightness == Brightness.dark,
                                  ),
                                ],
                              ),
                              onTap: verse.blockId == null
                                  ? null
                                  : () => widget.onOpenVerse(verse.blockId!),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
          ],
        );
}
