import 'package:flutter/material.dart';

/// Presentation-only first-line padding. Never insert it into book/source text.
const libraryFirstLineIndent = '\u00a0\u00a0\u00a0\u00a0\u00a0';

// Exact curated editions also contain prose without publisher paragraph codes.
// This gate affects presentation only; unknown editions retain refcode fallback.
const _curatedIndentedSources = <String>{
  '34c4451db9ea50b730f229a9b518f01d03690e2acffd8f1b30e9c9e4768b2ab4',
  'a0d3d029a4af166c5658b2be3f8adb35d05741e618229af7f7b17950863b7b22',
  'b034b5debfbe43f1af4b10a78cf0a0fb79dda2c0f78659b70c3a386fd0e66d1a',
  '04bf636652a5dfed105af7ae1df406dbb75d34d0918889c89ee5fbee1c187d10',
};

String libraryParagraphDisplayIndent({
  required String? referenceCode,
  String? sourceHash,
  required bool isParagraph,
  String? alignment,
}) {
  if (!isParagraph ||
      (!_curatedIndentedSources.contains(sourceHash) &&
          !RegExp(
            r'^(?:CIS|PP|PK|DA|AA|GC|GC88)\s',
          ).hasMatch(referenceCode?.trimLeft() ?? ''))) {
    return '';
  }
  if (alignment != null &&
      !const ['start', 'left', 'justify'].contains(alignment))
    return '';
  return libraryFirstLineIndent;
}

/// A displayed indent occupies characters in Flutter's selection buffer only.
/// Translate both forward and backward selections back to source coordinates.
TextSelection librarySourceSelectionFromDisplay(
  TextSelection selection, {
  required int prefixLength,
}) {
  if (prefixLength == 0 || !selection.isValid) return selection;
  int sourceOffset(int offset) =>
      offset < prefixLength ? 0 : offset - prefixLength;
  return TextSelection(
    baseOffset: sourceOffset(selection.baseOffset),
    extentOffset: sourceOffset(selection.extentOffset),
    affinity: selection.affinity,
    isDirectional: selection.isDirectional,
  );
}
