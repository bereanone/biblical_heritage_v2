import 'package:flutter/material.dart';

import '../../reader/presentation/highlight_popup.dart';
import '../../reader/presentation/reader_search_mode_picker.dart';

Future<bool?> showElibraryHighlightGroupPicker(
  BuildContext context, {
  required String referenceLabel,
  required Future<void> Function(String color) onApply,
  Future<void> Function()? onRemove,
}) => showHighlightGroupPopup(
  context,
  referenceLabel: referenceLabel,
  onApply: (group) => onApply(group.colorHex),
  onRemove: onRemove,
  initialReviewMode: ReaderSearchMode.elibrary,
);
