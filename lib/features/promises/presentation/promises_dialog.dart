import 'dart:math';

import 'package:flutter/material.dart';

import '../data/promises_repository.dart';
import 'promises_audio.dart';
import 'promise_topic_groups.dart';
import 'promise_prayer_text.dart';
import '../../reader/presentation/tag_playback/tag_playback_models.dart';
import 'manage_promises_dialog.dart';

class PromiseReturnPosition {
  const PromiseReturnPosition({
    required this.number,
    required this.reference,
    required this.scrollOffset,
    this.topic,
  });
  final int number;
  final String reference;
  final String? topic;
  final double scrollOffset;
}

Future<int?> showPromisesDialog(
  BuildContext context, {
  PromiseReturnPosition? returnPosition,
  ValueChanged<PromiseReturnPosition>? onOpenPassage,
}) => showDialog<int>(
  context: context,
  builder: (_) => PromisesDialog(
    returnPosition: returnPosition,
    onOpenPassage: onOpenPassage,
  ),
);

class PromiseReturnBar extends StatelessWidget {
  const PromiseReturnBar({
    super.key,
    required this.position,
    required this.onReturn,
    required this.onDismiss,
  });
  final PromiseReturnPosition position;
  final ValueChanged<PromiseReturnPosition> onReturn;
  final VoidCallback onDismiss;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Row(
      children: [
        Expanded(
          child: TextButton.icon(
            onPressed: () {
              onDismiss();
              onReturn(position);
            },
            icon: const Icon(Icons.arrow_back),
            label: Text(
              'Back to promise · ${position.reference}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Dismiss return to promise',
          onPressed: onDismiss,
          icon: const Icon(Icons.close),
        ),
      ],
    ),
  );
}

class PromisesDialog extends StatefulWidget {
  const PromisesDialog({
    super.key,
    this.repository,
    this.openAudio,
    this.resolvePassage,
    this.returnPosition,
    this.onOpenPassage,
  });
  final PromiseReturnPosition? returnPosition;
  final ValueChanged<PromiseReturnPosition>? onOpenPassage;
  final PromisesRepository? repository;
  final Future<int> Function(String)? resolvePassage;
  final Future<PromiseAudio> Function(String)? openAudio;

  @override
  State<PromisesDialog> createState() => _PromisesDialogState();
}

class _PromisesDialogState extends State<PromisesDialog> {
  late final _repository = widget.repository ?? PromisesRepository();
  final _random = Random();
  late final _scroll = ScrollController(
    keepScrollOffset: false,
    initialScrollOffset: widget.returnPosition?.scrollOffset ?? 0,
  );
  List<PromiseEntry> _entries = [];
  Set<int> _saved = {};
  PromiseEntry? _current;
  String? _topic;
  String? _error;
  bool _loading = true;
  bool _saving = false;
  bool _picking = false;
  bool _openingPassage = false;
  bool _openingAudio = false;
  int _audioGeneration = 0;
  PromiseAudio? _audio;

  List<PromiseEntry> get _choices =>
      _entries.where((e) => _topic == null || e.topic == _topic).toList();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final entries = await _repository.loadAll();
      final saved = await _repository.loadSaved();
      var remembered = await _repository.loadCurrent(entries);
      final returning = widget.returnPosition;
      if (returning != null) {
        final matches = entries.where((e) => e.number == returning.number);
        if (matches.isNotEmpty) {
          final entry = matches.first;
          remembered = (
            entry: entry,
            topic: returning.topic == entry.topic ? returning.topic : null,
          );
        }
      }
      final current =
          remembered?.entry ??
          (entries.isEmpty
              ? null
              : await _repository.next(entries, random: _random));
      if (current != null) {
        await _repository.saveCurrent(current, topic: remembered?.topic);
      }
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _saved = saved;
        _current = current;
        _topic = remembered?.topic;
        _loading = false;
        if (entries.isEmpty) _error = 'No promises are available yet.';
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error =
              'Promises could not be loaded. Please close this window and try again.';
        });
      }
    }
  }

  void _stopAudio() {
    ++_audioGeneration;
    _openingAudio = false;
    _audio?.session.controller.removeListener(_audioChanged);
    _audio?.session.dispose();
    _audio = null;
  }

  void _audioChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _select(PromiseEntry entry) async {
    await _repository.saveCurrent(entry, topic: _topic);
    if (!mounted) return;
    _stopAudio();
    if (_current?.number != entry.number && _scroll.hasClients) {
      _scroll.jumpTo(0);
    }
    setState(() {
      _current = entry;
      _error = null;
    });
  }

  Future<void> _next({String? topic, bool changeTopic = false}) async {
    if (_picking || _openingPassage) return;
    _stopAudio();
    setState(() => _picking = true);
    final nextTopic = changeTopic ? topic : _topic;
    try {
      final selected = await _repository.next(
        _entries
            .where((e) => nextTopic == null || e.topic == nextTopic)
            .toList(),
        topic: nextTopic,
        current: _current?.number,
        random: _random,
      );
      if (!mounted) return;
      _topic = nextTopic;
      await _select(selected);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Your promise history could not be saved. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _openPassage(PromiseEntry entry, {String? reference}) async {
    if (_openingPassage || _picking) return;
    _stopAudio();
    setState(() => _openingPassage = true);
    try {
      final block = await (widget.resolvePassage ?? promisePassageBlock)(
        reference ?? entry.playbackReference,
      );
      if (mounted) {
        widget.onOpenPassage?.call(
          PromiseReturnPosition(
            number: entry.number,
            reference: entry.reference,
            topic: _topic,
            scrollOffset: _scroll.hasClients ? _scroll.offset : 0,
          ),
        );
        Navigator.pop(context, block);
      }
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'This Bible passage could not be opened. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _openingPassage = false);
    }
  }

  Future<void> _toggleSaved(PromiseEntry entry) async {
    if (_saving) return;
    setState(() => _saving = true);
    final updated = {..._saved};
    if (!updated.add(entry.number)) updated.remove(entry.number);
    try {
      await _repository.save(updated);
      if (mounted) {
        setState(() {
          _saved = updated;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Your saved promises could not be updated. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _listen() async {
    final existing = _audio;
    if (existing != null) {
      final controller = existing.session.controller;
      if (controller.isPlaying) {
        controller.pause();
      } else {
        controller.play();
      }
      return;
    }
    final entry = _current;
    if (entry == null || _openingAudio) return;
    final generation = ++_audioGeneration;
    setState(() {
      _openingAudio = true;
      _error = null;
    });
    try {
      final audio = await (widget.openAudio ?? openPromiseAudio)(
        entry.playbackReference,
      );
      if (!mounted || generation != _audioGeneration) {
        audio.session.dispose();
        return;
      }
      _audio = audio;
      audio.session.controller.addListener(_audioChanged);
      audio.session.pauseOtherSessions();
      setState(() => _openingAudio = false);
      audio.session.controller.play();
    } on FormatException catch (error) {
      if (mounted && generation == _audioGeneration) {
        setState(() {
          _openingAudio = false;
          _error = error.message;
        });
      }
    } catch (_) {
      if (mounted && generation == _audioGeneration) {
        setState(() {
          _openingAudio = false;
          _error =
              'The saved recording could not be opened. Please try another promise.';
        });
      }
    }
  }

  Future<void> _chooseTopic() async {
    final topics = _entries.map((e) => e.topic).toSet().toList()..sort();
    final groups = groupPromiseTopics(topics);
    var query = '';
    final selected = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Choose a topic'),
          content: SizedBox(
            width: 420,
            height: 400,
            child: Column(
              children: [
                TextField(
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Find a topic',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (value) =>
                      update(() => query = value.toLowerCase()),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      ListTile(
                        title: const Text('All topics'),
                        onTap: () => Navigator.pop(context, ''),
                      ),
                      if (query.isEmpty)
                        for (final group in groups.entries)
                          ExpansionTile(
                            title: Text(group.key),
                            children: [
                              for (final topic in group.value)
                                ListTile(
                                  title: Text(shortPromiseTopic(topic)),
                                  selected: topic == _topic,
                                  onTap: () => Navigator.pop(context, topic),
                                ),
                            ],
                          ),
                      if (query.isNotEmpty)
                        for (final topic in topics.where(
                          (topic) => topic.toLowerCase().contains(query),
                        ))
                          ListTile(
                            title: Text(topic),
                            selected: topic == _topic,
                            onTap: () => Navigator.pop(context, topic),
                          ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || selected == null) return;
    await _next(topic: selected.isEmpty ? null : selected, changeTopic: true);
  }

  Future<void> _manage() async {
    _stopAudio();
    setState(() {});
    final selected = await showDialog<PromiseEntry>(
      context: context,
      builder: (_) => ManagePromisesDialog(repository: _repository),
    );
    final entries = await _repository.loadAll();
    final saved = await _repository.loadSaved();
    if (!mounted) return;
    setState(() {
      _entries = entries;
      _saved = saved;
    });
    if (selected != null) {
      _topic = null;
      await _select(selected);
    } else {
      final matches = entries.where((e) => e.number == _current?.number);
      if (matches.isNotEmpty) {
        await _select(matches.first);
      } else {
        await _next(topic: null, changeTopic: true);
      }
    }
  }

  @override
  void dispose() {
    _stopAudio();
    _scroll.dispose();
    super.dispose();
  }

  void _showClaim(PromiseEntry entry) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('How to claim'),
        content: SelectableText(entry.claim),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final entry = _current;
    final controller = _audio?.session.controller;
    final audioError = controller?.errorMessage;
    final audioActive =
        controller != null &&
        {
          TagPlaybackStatus.playing,
          TagPlaybackStatus.paused,
          TagPlaybackStatus.loading,
        }.contains(controller.status);
    final theme = Theme.of(context);
    final gold = theme.brightness == Brightness.dark
        ? const Color(0xFFF2CC75)
        : const Color(0xFF705012);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: double.infinity,
          maxHeight: MediaQuery.sizeOf(context).height - 40,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'God’s Promises for You',
                            style: theme.textTheme.titleLarge,
                          ),
                        ),
                        const SizedBox(width: 12),
                        if (entry != null && entry.claim.isNotEmpty)
                          Tooltip(
                            message: 'How to claim — view original guidance',
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: gold,
                                side: BorderSide(color: gold),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                              ),
                              onPressed: () => _showClaim(entry),
                              child: const Text(
                                'Ask · Believe\nClaim',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close promises',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: CircularProgressIndicator(),
                ),
              if (entry != null) ...[
                Flexible(
                  child: SingleChildScrollView(
                    // A new promise starts at its beginning, never halfway through
                    // the question at the previous promise's scroll position.
                    controller: _scroll,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (entry.question.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          SelectableText(
                            entry.question,
                            style: theme.textTheme.bodyLarge,
                          ),
                        ],
                        const SizedBox(height: 12),
                        SelectableText(
                          entry.text,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontSize: 21,
                            height: 1.35,
                          ),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              child: TextButton.icon(
                                onPressed: _openingPassage || _picking
                                    ? null
                                    : () => _openPassage(entry),
                                icon: const Icon(Icons.menu_book, size: 18),
                                label: Text(
                                  entry.reference,
                                  style: theme.textTheme.titleMedium,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: _openingAudio
                                  ? 'Opening audio…'
                                  : controller?.isPlaying == true
                                  ? 'Pause'
                                  : 'Read verse aloud',
                              onPressed: _openingAudio ? null : _listen,
                              icon: _openingAudio
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Icon(
                                      controller?.isPlaying == true
                                          ? Icons.pause
                                          : Icons.volume_up_outlined,
                                    ),
                            ),
                            if (audioActive)
                              IconButton(
                                tooltip: 'Stop audio',
                                onPressed: () {
                                  _stopAudio();
                                  setState(() {});
                                },
                                icon: const Icon(Icons.stop, size: 20),
                              ),
                          ],
                        ),
                        if (entry.prayer.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Suggested prayer',
                            style: theme.textTheme.titleMedium,
                          ),
                          const SizedBox(height: 6),
                          PromisePrayerText(
                            text: entry.prayer,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              height: 1.35,
                            ),
                            onCitation: _openingPassage || _picking
                                ? null
                                : (reference) =>
                                      _openPassage(entry, reference: reference),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    FilledButton(
                      onPressed:
                          _choices.length > 1 && !_picking && !_openingPassage
                          ? () => _next()
                          : null,
                      child: const Text('I need another promise'),
                    ),
                    TextButton.icon(
                      onPressed: _chooseTopic,
                      icon: const Icon(Icons.topic_outlined, size: 18),
                      label: const Text('Topics'),
                    ),
                    TextButton.icon(
                      onPressed: _manage,
                      icon: const Icon(Icons.settings_outlined, size: 18),
                      label: const Text(
                        'Promises',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _saving ? null : () => _toggleSaved(entry),
                      icon: Icon(
                        _saved.contains(entry.number)
                            ? Icons.bookmark
                            : Icons.bookmark_border,
                        size: 18,
                      ),
                      label: Text(
                        _saved.contains(entry.number)
                            ? 'Saved'
                            : 'Save promise',
                      ),
                    ),
                  ],
                ),
              ],
              if (_error != null || audioError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error ??
                        'The recording is unavailable for this passage. Please try another promise.',
                    style: TextStyle(color: theme.colorScheme.error),
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
