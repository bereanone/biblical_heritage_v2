import 'dart:async';

/// One owner's reading progress. Capture before queueing so an older write
/// cannot sample a newer screen, or finish after a newer save and overwrite it.
class LibraryReaderProgress<T> {
  LibraryReaderProgress({
    required this.capture,
    required this.persist,
    required this.onError,
    this.delay = const Duration(milliseconds: 500),
  });

  final T? Function() capture;
  final Future<void> Function(T) persist;
  final void Function(Object, StackTrace) onError;
  final Duration delay;
  Timer? _timer;
  Future<void> _pending = Future<void>.value();
  bool _closed = false;

  void schedule() {
    if (_closed || _timer != null) return;
    _timer = Timer(delay, () {
      _timer = null;
      unawaited(saveNow());
    });
  }

  Future<void> saveNow() {
    if (_closed) return _pending;
    _timer?.cancel();
    _timer = null;
    final position = capture();
    if (position == null) return _pending;
    _pending = _pending.then((_) => persist(position)).catchError(onError);
    return _pending;
  }

  Future<void> close() {
    final pending = saveNow();
    _closed = true;
    return pending;
  }
}
