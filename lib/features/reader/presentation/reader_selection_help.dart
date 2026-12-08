import 'package:flutter/material.dart';

const readerSelectionHelp =
    'Press and hold a word to select it. Drag either end handle to expand or '
    'shrink the selection, including down to one word. You can release a handle '
    'and drag it again without opening a menu.\n\n'
    'Tap or click inside the selected text to open Range Actions. Tap or click '
    'outside the selected text and its handles to deselect it.\n\n'
    'In the Bible, tap Paint (the paintbrush button) to apply your default '
    'color to selected text. Colors opens Color Setup & Management. '
    'If text is selected, Apply Highlight returns to the Bible and highlights it. '
    'Going back without applying keeps the selection.\n\n'
    'In either reader, choose Highlight in Range Actions to pick a group, '
    'then tap Apply. Remove clears highlighting in the selected range, '
    'and Cancel leaves it as it was. Clear Markup in Range Actions removes markup '
    'from the selected text.\n\n'
    'To create a group, choose a color and tap Add. If you leave the name blank, '
    'the group gets a name such as Default Blue. The pencil renames a group '
    'and keeps its highlights. The check circle makes it the default. '
    'The previews show how the color looks in sepia and night mode. '
    'The trash button removes a group with no Bible highlights. eLibrary passages keep their saved color.\n\n'
    'Tap the eye next to a group, or Browse Group in the highlight picker, '
    'to open Search with that color selected. Use the Bible and eLibrary '
    'switch to see matching highlights in either place. You can also '
    'choose another color in Search.';

Future<void> showReaderSelectionHelp(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('Selection and highlighting'),
    content: const SingleChildScrollView(child: Text(readerSelectionHelp)),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Close'),
      ),
    ],
  ),
);
