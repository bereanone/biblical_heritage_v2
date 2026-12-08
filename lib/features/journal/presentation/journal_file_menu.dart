import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The parts of the Journal File menu, in the order they appear, each set
/// off from the next by a divider.
enum JournalMenuGroup { saving, printing, document, settings, close }

/// One item of the Journal File menu. An item with [children] opens a
/// submenu instead of running anything itself.
class JournalMenuEntry {
  const JournalMenuEntry(
    this.label,
    this.icon, {
    required this.group,
    required this.tip,
    this.run,
    this.shortcut,
    this.children = const [],
  });

  final String label, tip;
  final IconData icon;
  final JournalMenuGroup group;
  final VoidCallback? run;
  final JournalFileCommand? shortcut;
  final List<JournalMenuEntry> children;

  /// The items a toolbar shows as separate buttons: submenus are opened up.
  static List<JournalMenuEntry> flatten(List<JournalMenuEntry> entries) => [
    for (final entry in entries)
      if (entry.children.isEmpty) entry else ...entry.children,
  ];
}

/// The keyboard commands the Journal answers, as in Word and Pages.
enum JournalFileCommand {
  save('s'),
  saveAs('s', shift: true),
  print('p'),
  close('w'),
  open('o'),
  newNote('n');

  const JournalFileCommand(this.key, {this.shift = false});
  final String key;
  final bool shift;

  /// ⌘ on Apple devices, Ctrl elsewhere.
  static bool get usesCommandKey =>
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.iOS;

  SingleActivator get activator => SingleActivator(
    LogicalKeyboardKey(key.codeUnitAt(0)),
    shift: shift,
    meta: usesCommandKey,
    control: !usesCommandKey,
  );

  /// Reads a command name sent by the writing page.
  static JournalFileCommand? named(Object? name) =>
      values.where((command) => command.name == name).firstOrNull;
}

/// Answers the Journal's keyboard commands while focus is in Flutter (the
/// document name, the toolbar). The writing page sends the same commands
/// itself when it has the keyboard.
class JournalFileShortcuts extends StatelessWidget {
  const JournalFileShortcuts({
    super.key,
    required this.onCommand,
    required this.child,
  });

  final ValueChanged<JournalFileCommand> onCommand;
  final Widget child;

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      for (final command in JournalFileCommand.values)
        command.activator: () => onCommand(command),
    },
    child: child,
  );
}

/// The labeled "File" button and its grouped menu.
class JournalFileMenu extends StatelessWidget {
  const JournalFileMenu({
    super.key,
    required this.entries,
    required this.enabled,
  });

  static const tooltip = 'Save, print, export and more';

  final List<JournalMenuEntry> entries;
  final bool enabled;

  bool get _showShortcuts =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux);

  Widget _label(JournalMenuEntry entry, double labelWidth) => Tooltip(
    message: entry.tip,
    waitDuration: const Duration(milliseconds: 700),
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: labelWidth),
      child: Text(entry.label, softWrap: true),
    ),
  );

  Widget _item(JournalMenuEntry entry, double labelWidth) {
    if (entry.children.isNotEmpty) {
      return SubmenuButton(
        leadingIcon: Icon(entry.icon),
        menuChildren: [
          for (final child in entry.children) _item(child, labelWidth),
        ],
        child: _label(entry, labelWidth),
      );
    }
    return MenuItemButton(
      leadingIcon: Icon(entry.icon),
      shortcut: _showShortcuts ? entry.shortcut?.activator : null,
      onPressed: entry.run,
      child: _label(entry, labelWidth),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Never wider than the screen, however large the text is set: long
    // names wrap onto a second line instead of running off the edge.
    final width = MediaQuery.sizeOf(context).width - 16;
    final labelWidth = (width - 130).clamp(120.0, 420.0);
    final children = <Widget>[];
    JournalMenuGroup? group;
    for (final entry in entries) {
      if (group != null && entry.group != group) {
        children.add(const Divider(height: 9));
      }
      group = entry.group;
      children.add(_item(entry, labelWidth));
    }
    return MenuAnchor(
      style: MenuStyle(
        maximumSize: WidgetStatePropertyAll(Size(width, double.infinity)),
      ),
      menuChildren: children,
      builder: (context, controller, _) => Tooltip(
        message: tooltip,
        child: TextButton.icon(
          onPressed: enabled
              ? () => controller.isOpen ? controller.close() : controller.open()
              : null,
          icon: const Icon(Icons.description_outlined),
          label: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [Text('File'), Icon(Icons.arrow_drop_down, size: 18)],
          ),
        ),
      ),
    );
  }
}

/// The Journal File menu, grouped like Word and Pages: saving, printing,
/// this document, settings, then Close on its own at the bottom.
List<JournalMenuEntry> journalMenuEntries({
  required bool hasDocument,
  required bool canSaveToExisting,
  required bool canPrint,
  required bool busy,
  required bool switching,
  required VoidCallback onClose,
  required VoidCallback onMove,
  required VoidCallback onSaveToExisting,
  required VoidCallback onSaveAs,
  required VoidCallback onExport,
  required VoidCallback onPageSetup,
  required VoidCallback onPrint,
  required VoidCallback onHistory,
  required VoidCallback onDefaultFormat,
}) => [
  if (hasDocument) ...[
    ..._savingEntries(
      canSaveToExisting: canSaveToExisting,
      busy: busy,
      onSaveToExisting: onSaveToExisting,
      onSaveAs: onSaveAs,
      onExport: onExport,
    ),
    JournalMenuEntry(
      'Page Setup…',
      Icons.description_outlined,
      group: JournalMenuGroup.printing,
      tip: 'Paper size, margins, headers and footers',
      run: busy || switching ? null : onPageSetup,
    ),
    if (canPrint)
      JournalMenuEntry(
        'Print…',
        Icons.print_outlined,
        group: JournalMenuGroup.printing,
        tip: 'Print this document',
        shortcut: JournalFileCommand.print,
        run: busy ? null : onPrint,
      ),
    JournalMenuEntry(
      'Move to Folder…',
      Icons.drive_file_move_outlined,
      group: JournalMenuGroup.document,
      tip: 'Move this document to another Journal folder',
      run: onMove,
    ),
    JournalMenuEntry(
      'Version History…',
      Icons.history,
      group: JournalMenuGroup.document,
      tip: 'See and bring back earlier versions of this document',
      run: onHistory,
    ),
  ],
  JournalMenuEntry(
    'Default Save Format…',
    Icons.settings_outlined,
    group: JournalMenuGroup.settings,
    tip: 'Choose the file format Save uses for new documents',
    run: onDefaultFormat,
  ),
  if (hasDocument)
    JournalMenuEntry(
      'Close Document',
      Icons.close,
      group: JournalMenuGroup.close,
      tip: 'Close this document; you are asked first if it has unsaved changes',
      shortcut: JournalFileCommand.close,
      run: busy || switching ? null : onClose,
    ),
];

/// Save to Existing File, Save As and Export.
List<JournalMenuEntry> _savingEntries({
  required bool canSaveToExisting,
  required bool busy,
  required VoidCallback onSaveToExisting,
  required VoidCallback onSaveAs,
  required VoidCallback onExport,
}) => [
  if (canSaveToExisting)
    JournalMenuEntry(
      'Save to Existing File…',
      Icons.save_alt,
      group: JournalMenuGroup.saving,
      tip: 'Write this document into a file that is already saved',
      run: busy ? null : onSaveToExisting,
    ),
  JournalMenuEntry(
    'Save As…',
    Icons.save_as_outlined,
    group: JournalMenuGroup.saving,
    tip: 'Save under a new name or in a new place',
    shortcut: JournalFileCommand.saveAs,
    run: busy ? null : onSaveAs,
  ),
  JournalMenuEntry(
    'Export…',
    Icons.ios_share,
    group: JournalMenuGroup.saving,
    tip: 'Make a PDF, Word or HTML copy; this document stays as it is',
    run: busy ? null : onExport,
  ),
];
