/// Move an old audio time to the same source word in a corrected recording.
/// Unknown versions and books without an explicit map are left untouched.
Map<String, dynamic> remapLibraryAudioPosition(
  Map<String, dynamic> saved,
  Map<String, dynamic>? migration,
  List<dynamic>? currentTracks,
) {
  if (migration == null || currentTracks == null) return saved;
  final target = migration['to'];
  final version = saved['timeline_version'] ?? '';
  if (target is! String ||
      version == target ||
      !(migration['from_versions'] as List? ?? const []).contains(version))
    return saved;
  final chapter = saved['chapter'];
  final position = saved['position_ms'];
  if (position is! num || chapter is! num) return saved;
  final variants = migration['tracks_by_from_version'];
  final selectedTracks = variants is Map && variants.containsKey(version)
      ? variants[version]
      : migration['tracks'];
  if (selectedTracks is! List) return saved;
  Map? previousTrack, currentTrack;
  for (final t in selectedTracks) {
    if (t['chapter'] == chapter) previousTrack = t as Map;
  }
  for (final t in currentTracks) {
    if (t['chapter'] == chapter) currentTrack = t as Map;
  }
  if (previousTrack == null || currentTrack == null) return saved;
  // Exact edits preserve every unchanged sample's saved time, including books
  // whose older manifests never supplied paragraph source cursors.
  if (previousTrack.containsKey('exact_time_edits')) {
    final edits = previousTrack['exact_time_edits'];
    if (edits is! List || position < 0) return saved;
    num shift = 0, previousEnd = -1;
    final intervals = <List<num>>[];
    for (final raw in edits) {
      if (raw is! Map) return saved;
      final a = raw['old_start_ms'], z = raw['old_end_ms'];
      final b = raw['new_start_ms'], y = raw['new_end_ms'];
      if (a is! num ||
          z is! num ||
          b is! num ||
          y is! num ||
          !a.isFinite ||
          !z.isFinite ||
          !b.isFinite ||
          !y.isFinite ||
          a < 0 ||
          z < a ||
          a < previousEnd ||
          b < 0 ||
          y < b ||
          b != a + shift) {
        return saved;
      }
      intervals.add([a, z, b, y]);
      previousEnd = z;
      shift = y - z;
    }
    shift = 0;
    var mapped = position;
    for (final edit in intervals) {
      if (position < edit[0]) break;
      if (position < edit[1]) {
        return {
          ...saved,
          'position_ms': edit[2].round(),
          'timeline_version': target,
        };
      }
      shift = edit[3] - edit[1];
    }
    mapped += shift;
    return {
      ...saved,
      'position_ms': mapped.round(),
      'timeline_version': target,
    };
  }
  Map? previousCue;
  for (final c in previousTrack['cues'] as List? ?? const []) {
    if ((c['start_ms'] as num) <= position) previousCue = c as Map;
  }
  var mapped = 0;
  if (previousCue != null) {
    if (previousCue['source_cursor'] == null) return saved;
    Map? currentCue;
    for (final c in currentTrack['cues'] as List? ?? const []) {
      if (c['source_cursor'].toString() ==
          previousCue['source_cursor'].toString())
        currentCue = c as Map;
    }
    if (currentCue == null) return saved;
    var offset = 0;
    final elapsed = position - (previousCue['start_ms'] as num);
    for (final w in previousCue['words'] as List? ?? const []) {
      if ((w[0] as num) <= elapsed) offset = (w[1] as num).toInt();
    }
    num relative = 0;
    var nearestOffset = -1;
    for (final w in currentCue['phrases'] as List? ?? const []) {
      final candidate = w['source_start_offset'] as num?;
      if (candidate != null &&
          candidate <= offset &&
          candidate >= nearestOffset) {
        nearestOffset = candidate.toInt();
        relative = w['start_ms'] as num;
      }
    }
    mapped = ((currentCue['start_ms'] as num) + relative).round();
  }
  return {...saved, 'position_ms': mapped, 'timeline_version': target};
}
