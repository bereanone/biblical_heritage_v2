// Printed 1913 Contents, sections I–VIII. Exact listening edition only.
import 'library_reader_cover_profile.dart';

const ppSectionSourceHash = ppListeningSourceHash;

class LibraryNumberedSection {
  const LibraryNumberedSection(
    this.number,
    this.roman,
    this.title,
    this.sourceTitle,
    this.href,
    this.epigraphs,
  );
  final int number;
  final String roman, title, sourceTitle, href;
  final List<String> epigraphs;
  String get anchor => 'sect$number';
  String get label => 'Section $roman — $title';
}

String _sectionText(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();
LibraryNumberedSection? libraryNumberedSection({
  required String? sourceHash,
  required String? anchor,
  required String text,
}) {
  if (!libraryUsesPpListeningEdition(sourceHash)) return null;
  for (final section in ppNumberedSections) {
    if (anchor == section.anchor && _sectionText(text) == section.sourceTitle)
      return section;
  }
  return null;
}

bool librarySectionEpigraph({
  required String? sourceHash,
  required String? href,
  required String text,
}) {
  if (!libraryUsesPpListeningEdition(sourceHash)) return false;
  for (final section in ppNumberedSections) {
    if (href?.toLowerCase() == section.href.toLowerCase() &&
        section.epigraphs.any((s) => _sectionText(s) == _sectionText(text)))
      return true;
  }
  return false;
}

const ppNumberedSections = <LibraryNumberedSection>[
  LibraryNumberedSection(
    1,
    "I",
    "In the Beginning",
    "IN THE BEGINNING",
    "oebps/8812953884571797068_79498-h-5.htm.xhtml",
    [
      "“By faith we understand that the worlds were framed by the word of God.”",
      "“He spake, and it was; he commanded, and it stood fast.”",
    ],
  ),
  LibraryNumberedSection(
    2,
    "II",
    "Apostasy",
    "APOSTASY",
    "oebps/8812953884571797068_79498-h-6.htm.xhtml",
    [
      "“There were giants in the earth in those days.”",
      "“When they knew God, they glorified him not\nas God, but became vain in their imagination, and\ntheir foolish heart was darkened.”",
    ],
  ),
  LibraryNumberedSection(
    3,
    "III",
    "Heirs of Faith",
    "HEIRS OF FAITH",
    "oebps/8812953884571797068_79498-h-7.htm.xhtml",
    [
      "“By faith Abraham became a sojourner in the\nland of promise, as in a land not his own, dwelling\nin tents, with Isaac and Jacob, the heirs with him\nof the same promise: for he looked for the city\nwhich hath the foundations, whose builder and\nmaker is God.”",
    ],
  ),
  LibraryNumberedSection(
    4,
    "IV",
    "The Chosen Nation",
    "THE CHOSEN NATION",
    "oebps/8812953884571797068_79498-h-9.htm.xhtml",
    [
      "“The Lord’s portion is his people; Jacob is the\nlot of his inheritance.”",
      "“He remembered his holy promise, and Abraham\nhis servant. And he brought forth his people with\njoy, and his chosen with gladness; ... that they\nmight observe his statutes, and keep his laws.”",
    ],
  ),
  LibraryNumberedSection(
    5,
    "V",
    "The Wilderness-Training",
    "THE WILDERNESS-TRAINING",
    "oebps/8812953884571797068_79498-h-11.htm.xhtml",
    [
      "“He found him in a desert land, and in the waste,\nhowling wilderness; he led him about, he instructed\nhim, he kept him as the apple of his eye. As an\neagle stirreth up her nest, fluttereth over her young,\nspreadeth abroad her wings, taketh them, beareth\nthem on her wings; so the Lord alone did lead him.”",
    ],
  ),
  LibraryNumberedSection(
    6,
    "VI",
    "Establishment in Canaan",
    "ESTABLISHMENT IN CANAAN",
    "oebps/8812953884571797068_79498-h-14.htm.xhtml",
    [
      "“He brought them to the border of his sanctuary, even to ... the Mount Zion which he loved.”",
      "“He cast out the heathen also before them, and divided them an inheritance.”",
    ],
  ),
  LibraryNumberedSection(
    7,
    "VII",
    "Under the Judges",
    "UNDER THE JUDGES",
    "oebps/8812953884571797068_79498-h-16.htm.xhtml",
    [
      "“They tempted and proved the most high God; ...\nso that he forsook the tabernacle of Shiloh.... He\ngave his people over also unto the sword, and was wroth\nwith his inheritance.”",
      "“When he slew them, then they sought him: and they\nreturned and inquired early after God.... Nevertheless ...\ntheir heart was not right with him, neither\nwere they steadfast in his covenant. But he, being full\nof compassion, forgave their iniquity, and destroyed them\nnot: yea, many a time turned he his anger away, and\ndid not stir up all his wrath. For he remembered that\nthey were but flesh; a wind that passeth away, and\ncometh not again.”",
    ],
  ),
  LibraryNumberedSection(
    8,
    "VIII",
    "The Earlier Kings",
    "THE EARLIER KINGS",
    "oebps/8812953884571797068_79498-h-17.htm.xhtml",
    [
      "“The throne is established by righteousness,” and\n“upholden by mercy.”",
      "“I have made a covenant with my chosen, I have\nsworn unto David my servant,” “His seed shall endure\nforever, and his throne as the sun before me. It shall\nbe established forever as the moon, and as a faithful\nwitness in heaven.”",
      "“For unto us a Child is born, unto us a Son is\ngiven: and the government shall be upon his shoulder:\nand his name shall be called ... the Prince of Peace.\nOf the increase of his government and peace there shall\nbe no end, upon the throne of David, and upon his kingdom,\nto order it, and to establish it with judgment and\nwith justice from henceforth even forever.”",
    ],
  ),
];
