import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'journal_webview.dart';

import '../../../core/input/dictation_service.dart';
import '../../library/presentation/library_verse_popup.dart';
import 'journal_editor_clipboard.dart';
import 'journal_file_menu.dart';
import 'journal_file_picture.dart';
import 'journal_image_library_dialog.dart';
import '../data/journal_repository.dart';
import '../data/journal_fonts.dart';
import '../data/journal_page_setup.dart';
import '../data/journal_preserved_html.dart';

class JournalEditor extends StatefulWidget {
  const JournalEditor({
    super.key,
    required this.document,
    this.keyboardWriting = false,
    required this.onChanged,
    required this.onReady,
    required this.onInteraction,
    required this.onImportTagList,
    required this.onPageSetup,
    this.onFileCommand,
    this.onPageLayoutChanged,
    required this.onFocusChanged,
  });
  final JournalDocument document;
  final bool keyboardWriting;
  final void Function(String html, String position) onChanged;
  final ValueChanged<WebViewController?> onReady;
  final VoidCallback onInteraction;
  final VoidCallback onPageSetup;

  /// ⌘S, ⌘⇧S, ⌘P, ⌘W, ⌘O and ⌘N typed while the page has the keyboard.
  final ValueChanged<JournalFileCommand>? onFileCommand;
  final void Function(JournalPageSetup Function(JournalPageSetup))?
  onPageLayoutChanged;
  final ValueChanged<bool> onFocusChanged;
  final Future<void> Function(Future<void> Function(String html) insert)
  onImportTagList;
  @override
  State<JournalEditor> createState() => _JournalEditorState();
}

class _JournalEditorState extends State<JournalEditor>
    with WidgetsBindingObserver {
  late final WebViewController controller;
  late final Future<void> configuration;
  late Map<String, String> colors;
  late JournalEditorSnapshot lastSnapshot = (
    html: widget.document.html,
    position: widget.document.position,
  );
  Timer? loadTimer;
  bool retryOnResume = false;
  bool retriedAfterTermination = false;
  bool ready = false;
  String? loadError;
  late final clipboard = JournalEditorClipboard(
    controller: controller,
    isReady: () => mounted && ready,
    documentId: () => widget.document.id,
    say: (message) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    },
  );
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    controller = WebViewController();
    configuration = _configureEditor();
    unawaited(_loadEditor());
  }

  Future<void> _configureEditor() async {
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setNavigationDelegate(
      NavigationDelegate(
        onNavigationRequest: (request) =>
            request.url == 'about:blank' ||
                (!request.isMainFrame && request.url == 'about:srcdoc')
            ? NavigationDecision.navigate
            : NavigationDecision.prevent,
        onWebResourceError: _handleWebError,
      ),
    );
    await controller.addJavaScriptChannel(
      'Journal',
      onMessageReceived: (message) {
        if (!mounted) return;
        final value = jsonDecode(message.message) as Map<String, dynamic>;
        if (value['ready'] == true) {
          loadTimer?.cancel();
          retriedAfterTermination = false;
          setState(() {
            ready = true;
            loadError = null;
          });
          unawaited(_applyTheme());
          if (widget.keyboardWriting) unawaited(_applyKeyboardWriting());
          widget.onFocusChanged(false);
          widget.onReady(controller);
          return;
        }
        if (value['expandReference'] case {
          'id': final int id,
          'reference': final String reference,
        }) {
          unawaited(_expandReference(id, reference));
          return;
        }
        if (value['importTagList'] case final int id when ready) {
          unawaited(_importTagList(id));
          return;
        }
        if (value['insertImage'] case final int id when ready) {
          widget.onInteraction();
          unawaited(_pickImage(id, fromFiles: value['source'] == 'files'));
          return;
        }
        if (value['journalFocus'] case final bool focus when ready) {
          widget.onFocusChanged(focus);
          return;
        }
        if (ready && _pageMessage(value)) return;
        if (value['editorInteraction'] == true) {
          widget.onInteraction();
          return;
        }
        if (value.containsKey('paste') && ready) widget.onInteraction();
        if (clipboard.handle(value, ready: ready)) return;
        if (value['dictation'] case final String action) {
          if (action == 'toggle') unawaited(_toggleDictation());
          if (action == 'cancel') {
            unawaited(DictationService.instance.cancel(this));
          }
          return;
        }
        if (value['html'] case final String html when ready) {
          lastSnapshot = (html: html, position: jsonEncode(value['position']));
          widget.onChanged(lastSnapshot.html, lastSnapshot.position);
        }
      },
    );
    await controller.setOnJavaScriptTextInputDialog((request) async {
      final input = TextEditingController(
        text: request.defaultText ?? 'https://',
      );
      final result = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Insert link'),
          content: TextField(
            controller: input,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Link address'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, input.text),
              child: const Text('Insert'),
            ),
          ],
        ),
      );
      Future<void>.delayed(const Duration(seconds: 1), input.dispose);
      return result ?? '';
    });
  }

  /// Page layout and file messages from the page; false for any other.
  bool _pageMessage(Map<String, dynamic> value) {
    if (value.containsKey('rulerMargins')) {
      final edges = readJournalEdges(value['rulerMargins']);
      if (edges != null) {
        widget.onPageLayoutChanged?.call((current) {
          final setup = current.withEdges(edges);
          return setup.fitsPaper ? setup : current;
        });
      }
      return true;
    }
    if (value['pageText'] case final Map<String, dynamic> fields) {
      widget.onPageLayoutChanged?.call(
        (current) => current.withPageText(fields),
      );
      return true;
    }
    if (JournalFileCommand.named(value['fileCommand']) case final command?) {
      widget.onFileCommand?.call(command);
      return true;
    }
    if (value['pageSetup'] == true) {
      widget.onPageSetup();
      return true;
    }
    return false;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    colors = journalEditorColors(Theme.of(context).colorScheme);
    if (ready) unawaited(_applyTheme());
  }

  @override
  void didUpdateWidget(covariant JournalEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (ready && oldWidget.keyboardWriting != widget.keyboardWriting) {
      unawaited(_applyKeyboardWriting());
    }
    if (ready && (oldWidget.document.pageSetup != widget.document.pageSetup)) {
      unawaited(
        controller.runJavaScript(
          'window.setJournalPage(${_js(_picturePage(widget.document))})',
        ),
      );
    }
  }

  Future<void> _applyKeyboardWriting() async {
    try {
      await controller.runJavaScript(
        'window.setJournalTyping?.(${widget.keyboardWriting})',
      );
    } on PlatformException {
      // A closing WebView may no longer accept layout updates.
    }
  }

  Future<void> _applyTheme() async {
    try {
      await controller.runJavaScript('window.setJournalTheme(${_js(colors)})');
    } on PlatformException {
      // The initial HTML already has the theme if the WebView is closing.
    }
  }

  Future<void> _loadEditor() async {
    loadTimer?.cancel();
    if (loadError != null) setState(() => loadError = null);
    try {
      await configuration;
      final script = await rootBundle.loadString('assets/journal/editor.js');
      final decorativeFontCss = await journalEditorDecorativeFontCss();
      if (!mounted) return;
      loadTimer = Timer(const Duration(seconds: 12), () {
        if (!ready) _showLoadError();
      });
      await controller.loadHtmlString(
        journalEditorHtml(
          widget.document,
          snapshot: lastSnapshot,
          editorScript: script,
          fontCss: decorativeFontCss,
          colors: colors,
          dictationAvailable: DictationService.supported,
          useEditorContextMenu: Platform.isMacOS,
        ),
      );
    } catch (error) {
      debugPrint('Journal editor failed to load: $error');
      _showLoadError();
    }
  }

  void _showLoadError() {
    if (!mounted) return;
    loadTimer?.cancel();
    final wasReady = ready;
    setState(() {
      ready = false;
      loadError = 'Could not load the writing tools.';
    });
    if (wasReady) {
      widget.onReady(null);
      widget.onFocusChanged(false);
    }
  }

  void _handleWebError(WebResourceError error) {
    if (!mounted || error.isForMainFrame == false) return;
    debugPrint('Journal WebView error: ${error.description}');
    _showLoadError();
    if (error.errorType != WebResourceErrorType.webContentProcessTerminated ||
        retriedAfterTermination) {
      return;
    }
    retriedAfterTermination = true;
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      unawaited(_loadEditor());
    } else {
      retryOnResume = true;
    }
  }

  Future<void> _toggleDictation() => DictationService.instance.toggle(
    owner: this,
    onStatus: (phase, message) {
      unawaited(
        _updateDictationEditor(
          'window.setJournalDictationStatus(${_js(phase.name)}, ${_js(message)})',
        ),
      );
    },
    onPreview: (text) {
      unawaited(
        _updateDictationEditor('window.previewJournalDictation(${_js(text)})'),
      );
    },
    onText: (text) async {
      if (!mounted || !ready) return;
      final inserted = await controller.runJavaScriptReturningResult(
        'window.insertJournalDictation(${_js(text)})',
      );
      if (inserted != true && inserted != 'true') {
        throw StateError('The dictation insertion point is unavailable.');
      }
    },
  );

  Future<void> _updateDictationEditor(String script) async {
    if (!mounted || !ready) return;
    try {
      await controller.runJavaScript(script);
    } on PlatformException {
      // The editor may close while the operating system finishes dictation.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && retryOnResume) {
      retryOnResume = false;
      unawaited(_loadEditor());
    }
    if (const {
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.detached,
    }.contains(state)) {
      unawaited(DictationService.instance.cancel(this));
    }
  }

  @override
  void dispose() {
    loadTimer?.cancel();
    ready = false;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(DictationService.instance.cancel(this));
    super.dispose();
  }

  Future<void> _expandReference(int id, String reference) async {
    String? passage;
    try {
      passage = await loadJournalScriptureExpansion(reference);
    } catch (_) {
      // The WebView reports a failed lookup in the editor.
    }
    if (!mounted || !ready) return;
    try {
      await controller.runJavaScript(
        'window.finishJournalReference($id, ${passage == null ? 'null' : _js(passage)})',
      );
    } on PlatformException {
      // The editor can close while a passage is loading.
    }
  }

  Future<void> _importTagList(int id) async {
    try {
      await widget.onImportTagList((html) async {
        if (!mounted || !ready) throw StateError('The editor is unavailable.');
        final inserted = await controller.runJavaScriptReturningResult(
          'window.finishJournalTagImport($id, ${_js(html)})',
        );
        if (inserted != true && inserted != 'true') {
          throw StateError('The editor could not insert the list.');
        }
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open hashtag lists.')),
        );
      }
    } finally {
      if (mounted && ready) {
        try {
          await controller.runJavaScript(
            'window.finishJournalTagImport($id, null)',
          );
        } on PlatformException {
          // The editor may have closed while the picker was open.
        }
      }
    }
  }

  Future<void> _pickImage(int id, {bool fromFiles = false}) async {
    try {
      final image = fromFiles
          ? await pickJournalPictureFromFiles()
          : await showJournalImageLibrary(context);
      if (image == null) return;
      if (mounted && ready) {
        await controller.runJavaScript(
          'window.finishJournalImage($id, ${_js(image)})',
        );
      }
    } catch (error) {
      if (mounted) {
        final message = error is FormatException
            ? error.message
            : 'Could not insert the image.';
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted && ready) {
        try {
          await controller.runJavaScript(
            'window.finishJournalImage($id, null)',
          );
        } on PlatformException {
          // The editor may have closed while the picker was open.
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      // The WebView's own CSS safe-area padding depends on the platform
      // actually reporting non-zero insets inside the WKWebView, which isn't
      // guaranteed; inset the whole view natively instead — this is the same
      // MediaQuery padding already confirmed correct for the native toolbar
      // icons next to it.
      Padding(
        padding: EdgeInsets.only(right: MediaQuery.paddingOf(context).right),
        child: WebViewWidget(controller: controller),
      ),
      if (!ready)
        ColoredBox(
          color: Theme.of(context).colorScheme.surface,
          child: Center(
            child: loadError == null
                ? const CircularProgressIndicator(
                    semanticsLabel: 'Loading writing tools',
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(loadError!),
                      TextButton(
                        onPressed: _loadEditor,
                        child: const Text('Reload writing tools'),
                      ),
                    ],
                  ),
          ),
        ),
    ],
  );
}

typedef JournalEditorSnapshot = ({String html, String position});

class JournalEditorUnavailable implements Exception {
  const JournalEditorUnavailable(this.cause);
  final Object cause;

  @override
  String toString() => 'Journal editor unavailable: $cause';
}

Future<JournalEditorSnapshot> readJournalEditorSnapshot(
  WebViewController controller,
) async {
  try {
    final raw = await controller
        .runJavaScriptReturningResult(
          'typeof window.journalSnapshot === "function" ? JSON.stringify(window.journalSnapshot()) : "null"',
        )
        .timeout(const Duration(seconds: 2));
    var decoded = jsonDecode(raw.toString());
    if (decoded is String) decoded = jsonDecode(decoded);
    if (decoded case {
      'html': final String html,
      'position': final Map position,
    }) {
      return (html: html, position: jsonEncode(position));
    }
    throw const FormatException('Missing editor snapshot');
  } on PlatformException catch (error) {
    throw JournalEditorUnavailable(error);
  } on FormatException catch (error) {
    throw JournalEditorUnavailable(error);
  } on TimeoutException catch (error) {
    throw JournalEditorUnavailable(error);
  }
}

Future<String> loadJournalScriptureExpansion(String reference) async {
  final citation = reference.trim();
  final verses = await loadLibraryPopupVerses(citation.replaceAll('—', '–'));
  return [
    for (final verse in verses)
      verse
          .buildSpan(baseStyle: const TextStyle(), redLetterColor: Colors.red)
          .toPlainText(includeSemanticsLabels: false)
          .trim(),
    '',
    '$citation (KJV)',
  ].join('\n');
}

String _js(Object value) => jsonEncode(value).replaceAll('<', r'\u003c');

Map<String, String> journalEditorColors(ColorScheme colors) {
  final surface = colors.surface;
  final dark = surface.computeLuminance() < .18;
  double contrast(Color a, Color b) {
    final first = a.computeLuminance();
    final second = b.computeLuminance();
    return first >= second
        ? (first + .05) / (second + .05)
        : (second + .05) / (first + .05);
  }

  final toolbar = Color.alphaBlend(
    (dark ? Colors.white : Colors.black).withValues(alpha: .055),
    surface,
  );
  final text = contrast(colors.onSurface, toolbar) >= 4.5
      ? colors.onSurface
      : (dark ? Colors.white : Colors.black);
  final accent = contrast(colors.primary, toolbar) >= 4.5
      ? colors.primary
      : text;
  Color tint(double opacity) =>
      Color.alphaBlend(text.withValues(alpha: opacity), surface);
  String hex(Color color) =>
      '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';

  return {
    'scheme': dark ? 'dark' : 'light',
    'paper': hex(surface),
    'toolbar': hex(toolbar),
    'text': hex(text),
    'outline': hex(tint(.60)),
    'hover': hex(tint(.07)),
    'active': hex(tint(.15)),
    'accent': hex(accent),
  };
}

Map<String, Object> _picturePage(JournalDocument note) => {
  'width': note.pageSetup.width,
  'height': note.pageSetup.height,
  'margin': note.pageSetup.margins.points ?? 48,
  if (note.pageSetup.binderGutter > 0) 'gutter': note.pageSetup.binderGutter,
  'edges': ?note.pageSetup.edgeMap,
  if (note.pageSetup.pageNumbers != JournalPageNumbers.none)
    'pageNumbers': note.pageSetup.pageNumbers.name,
  if (note.pageSetup.chapterHeaders) 'chapterHeaders': true,
  if (note.pageSetup.hideFirstNumber) 'hideFirstNumber': true,
  if (note.pageSetup.hideChapterNumbers) 'hideChapterNumbers': true,
  if (note.pageSetup.chapterTitleStyle != emptyPageFieldStyle)
    'chapterTitleStyle': journalPageFieldStyleJson(
      note.pageSetup.chapterTitleStyle,
    ),
  if (note.pageSetup.chapterTitleFormats.isNotEmpty)
    'chapterTitleFormats': note.pageSetup.chapterTitleFormats,
  if (note.pageSetup.headerNumberStyle != emptyPageFieldStyle)
    'headerNumberStyle': journalPageFieldStyleJson(
      note.pageSetup.headerNumberStyle,
    ),
  if (note.pageSetup.footerNumberStyle != emptyPageFieldStyle)
    'footerNumberStyle': journalPageFieldStyleJson(
      note.pageSetup.footerNumberStyle,
    ),
  if (note.pageSetup.headerHtml.isNotEmpty)
    'headerHtml': note.pageSetup.headerHtml,
  if (note.pageSetup.footerHtml.isNotEmpty)
    'footerHtml': note.pageSetup.footerHtml,
};

Future<String> layoutJournalPictures(
  WebViewController? controller,
  String html,
) async {
  if (journalIsCompleteHtml(html)) return html;
  if (!html.contains('data-journal-anchor=') &&
      !html.contains('data-journal-stops=') &&
      !html.contains('data-journal-note=') &&
      !html.contains('data-journal-toc=') &&
      !html.contains('data-journal-section=') &&
      !html.contains('data-journal-page-break=') &&
      !html.contains('data-journal-header-footer') &&
      !html.contains('data-journal-custom-margins'))
    return html;
  if (controller == null)
    throw StateError('Open the Journal editor to lay out the pages.');
  final raw = await controller.runJavaScriptReturningResult(
    'JSON.stringify(window.journalPrintablePages(${_js(html)}))',
  );
  final first = jsonDecode(raw.toString()) as String;
  return first.startsWith('<!doctype html>')
      ? first
      : jsonDecode(first) as String;
}

String journalEditorHtml(
  JournalDocument document, {
  JournalEditorSnapshot? snapshot,
  String editorScript = '',
  String fontCss = '',
  Map<String, String> colors = const {},
  bool dictationAvailable = false,
  bool useEditorContextMenu = false,
}) =>
    '''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; img-src data:; font-src data:; frame-src about:;">
<title>Journal writing tools</title><style>$fontCss</style></head><body>
<script>window.JournalInitial=${_js({'html': snapshot?.html ?? document.html, 'position': snapshot?.position ?? document.position, 'colors': colors, 'page': _picturePage(document), 'dictationAvailable': dictationAvailable, 'useEditorContextMenu': useEditorContextMenu})};</script>
<script>${editorScript.replaceAll('</script', r'<\/script')}</script>
</body></html>''';
