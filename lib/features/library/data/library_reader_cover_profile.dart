const ppListeningSourceHash =
    '149b46b345719eb5678339eacd9fa4b1f747358c7e8f7973b19b20a7683f9140';
const ppGrayscaleListeningSourceHash =
    '442946e3f2aa381c65277a80a50af8682a51468629258881b0f84ca1de91c114';

bool libraryUsesPpListeningEdition(String? sourceHash) =>
    sourceHash == ppListeningSourceHash ||
    sourceHash == ppGrayscaleListeningSourceHash;

const stepsToChristSourceHash =
    '31e9fa4ef34ff27e022fe02482db7308738628b4aa38eedaefacf97cb4622407';

// Exact historical wording and original-cover EPUB prepared for Android.
const stepsToChristClearedSourceHash =
    '0188ffaea3a28d6e45f909c82e7fcd97e12d6a2ea4ed844fb4f9babb2cb7fcb4';
// The Mac's reading text paired with its displayed project cover.
const stepsToChristMacTextSourceHash =
    '001392b52f1d9a55c1ff9de838206d9a695d107787e921f529a3e4785818f6f1';

bool libraryUsesSourceBoundStepsRecording(String? sourceHash) =>
    sourceHash == stepsToChristClearedSourceHash ||
    sourceHash == stepsToChristMacTextSourceHash;

const stepsToChristPublisherSourceHash =
    '776d8f748a84bcc80f6f180b3ea8ae8badd2d4f8e018e7c941d6463e617b58b9';

bool libraryUsesOriginalStepsCover({
  String? sourceHash,
  String? workId,
  String? fileName,
}) =>
    sourceHash == stepsToChristSourceHash ||
    (workId == 'SC' && fileName?.toLowerCase() == 'en_sc.epub');

/// Full masters exist for these approved shelf thumbnails. Other covers keep
/// their own saved image; no source EPUB, recording or content identity changes.
String? libraryFullSizeCoverPath(String? path) {
  final value = path?.trim();
  if (value == null || value.isEmpty) return null;
  if (RegExp(
    r'^assets/library_covers/thumbs/(WOR|DAR|FP187|LOF_ATJ|SSP|CIS)\.png$',
  ).hasMatch(value)) {
    return value.replaceFirst('/thumbs/', '/');
  }
  return value;
}

/// Replace only the known earlier PP shelf entry after the user has put the
/// accepted listening edition on the shelf. Both book records stay intact.
List<String> libraryPreferredPpShelf(List<String> ids, String? listeningId) {
  const earlier = 'library_item_research_epubs_egw_egw_books_en_pp_epub';
  if (listeningId == null ||
      !ids.contains(listeningId) ||
      !ids.contains(earlier))
    return ids;
  final result = <String>[];
  for (final id in ids) {
    final next = id == earlier ? listeningId : id;
    if (!result.contains(next)) result.add(next);
  }
  return result;
}
