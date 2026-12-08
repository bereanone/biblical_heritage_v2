import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'watch_library_playback.dart';

/// An existing book route replaces itself, preserving its Bible/theme callbacks.
class WatchLibraryReaderNavigation {
  static final _readers = <Object, Future<bool> Function(String)>{};
  static final _bibles = <Object, Future<bool> Function()>{};
  static void registerBible(Object owner, Future<bool> Function() open) =>
      _bibles[owner] = open;
  static void unregisterBible(Object owner) => _bibles.remove(owner);
  static Future<bool> openBible() async {
    for (final open in List.of(_bibles.values).reversed) {
      if (await open()) return true;
    }
    return false;
  }

  static void register(Object owner, Future<bool> Function(String) open) =>
      _readers[owner] = open;
  static void unregister(Object owner) => _readers.remove(owner);

  static Future<bool> open(String bookId) async {
    for (final open in List.of(_readers.values).reversed) {
      if (await open(bookId)) return true;
    }
    return false;
  }
}

/// Follow book choices, without pushing another route for position updates.
class WatchLibraryReaderCoordinator with WidgetsBindingObserver {
  WatchLibraryReaderCoordinator({
    required this.playback,
    required this.openBook,
    this.openBible,
  });
  final ValueListenable<WatchLibraryPlayback?> playback;
  final Future<void> Function(String) openBook;
  final Future<void> Function()? openBible;
  String? _lastBook;
  bool _disposed = false;
  int _revision = 0;

  void start() {
    WidgetsBinding.instance.addObserver(this);
    playback.addListener(_changed);
    _changed();
  }

  void dispose() {
    _disposed = true;
    _revision++;
    playback.removeListener(_changed);
    WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _changed();
  }

  void _changed() {
    final state = playback.value;
    if (state == null ||
        !state.navigate ||
        (state.mode == 'library' && !state.nativePlayback)) {
      _lastBook = null;
      _revision++;
      return;
    }
    final destination = state.mode == 'bible'
        ? 'bible'
        : 'library:${state.bookId}';
    if ((state.mode == 'library' && state.bookId.isEmpty) ||
        destination == _lastBook) {
      return;
    }
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    _lastBook = destination;
    final revision = ++_revision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed && revision == _revision) {
        unawaited(_open(state, revision));
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _open(WatchLibraryPlayback state, int revision) async {
    try {
      if (state.mode == 'bible') {
        if (await WatchLibraryReaderNavigation.openBible()) return;
        if (!_disposed && revision == _revision) await openBible?.call();
      } else {
        if (await WatchLibraryReaderNavigation.open(state.bookId)) return;
        if (!_disposed && revision == _revision) await openBook(state.bookId);
      }
    } catch (error) {
      if (revision == _revision) _lastBook = null;
      debugPrint('Watch-selected book could not open: $error');
    }
  }
}
