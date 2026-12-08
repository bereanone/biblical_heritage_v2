import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';

import '../../reader/presentation/note_image_clipboard.dart';
import '../../reader/presentation/study_export_clipboard.dart';
import '../data/journal_group_clipboard.dart';
import '../data/journal_image.dart';
import 'journal_webview.dart';

/// Copy, cut and paste between the writing page and the system clipboard.
///
/// The page asks with a `paste` or `copy` message; the answer goes back
/// through `window.finishJournalPaste` and `window.finishJournalCut`.
class JournalEditorClipboard {
  JournalEditorClipboard({
    required this.controller,
    required this.isReady,
    required this.documentId,
    required this.say,
  });

  final WebViewController controller;

  /// Whether the editor is still showing and its page loaded.
  final bool Function() isReady;

  /// The document now in the editor.
  final String Function() documentId;

  /// Whether the page that asked is still the one showing: set when a
  /// paste starts (the page asks for one paste at a time).
  bool Function() isLive = () => false;

  /// Shows a short message, for a copy that failed.
  final void Function(String message) say;

  /// Handles a clipboard message from the page; false when [message] is
  /// not one.
  bool handle(Map<String, dynamic> message, {required bool ready}) {
    if (message['paste'] case final int id when ready) {
      unawaited(
        paste(
          id,
          plain: message['plain'] == true,
          words: message['find'] == true,
        ),
      );
      return true;
    }
    if (message['copy'] case final Map<String, dynamic> copy) {
      unawaited(this.copy(copy));
      return true;
    }
    if (message['copyFailed'] case final String reason) {
      // The clipboard still holds whatever was copied before; say so.
      say('Nothing was copied. $reason');
      return true;
    }
    return false;
  }

  /// Reads the clipboard for paste [id]. [words] is a paste into the find
  /// or replace box, which takes only text: a picture on the clipboard is
  /// passed over for the text beside it.
  Future<void> paste(int id, {bool plain = false, bool words = false}) async {
    final document = documentId();
    final live = isLive = () => isReady() && documentId() == document;
    Future<bool> deliver(String kind, Object value) async {
      if (!live()) return true;
      final result = await controller.runJavaScriptReturningResult(
        'window.finishJournalPaste($id, ${_js(kind)}, ${_js(value)})',
      );
      return result == true || result == 'true';
    }

    try {
      if (plain) return await _pastePlain(deliver);
      if (await _pasteHtml(deliver) || !isLive()) return;
      if (words) return await _pasteWords(deliver);
      if (await _pasteImage(deliver) || !isLive()) return;
      await _pastePlain(
        deliver,
        empty: 'Copy a picture or text, then paste it here.',
      );
    } catch (error) {
      if (!isLive()) return;
      try {
        await deliver(
          'notice',
          error is FormatException
              ? error.message
              : 'Could not paste from the clipboard. Copy the picture or '
                    'text and try again.',
        );
      } on PlatformException {
        // The WebView can close while the clipboard is being read.
      }
    }
  }

  Future<void> _pastePlain(
    _Deliver deliver, {
    String empty = 'The clipboard has no plain text to paste.',
  }) async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (text != null && text.isNotEmpty) {
      await deliver('text', text);
    } else {
      await deliver('notice', empty);
    }
  }

  Future<bool> _pasteHtml(_Deliver deliver) async {
    String? html;
    try {
      html = await const MethodChannel(
        'studybible/rich_clipboard',
      ).invokeMethod<String>('readHtml');
    } on MissingPluginException {
      // Some platforms provide only Flutter's text clipboard.
    }
    if (!isLive() || html == null || html.trim().isEmpty) return false;
    return deliver('html', html);
  }

  Future<void> _pasteWords(_Deliver deliver) async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (!isLive()) return;
    if (text != null && text.isNotEmpty) {
      await deliver('text', text);
    } else {
      await deliver(
        'notice',
        'The clipboard holds no words (a picture or screenshot may have '
            'replaced them). Copy the text again, then Paste.',
      );
    }
  }

  Future<bool> _pasteImage(_Deliver deliver) async {
    final bytes = await NoteImageClipboard.read();
    if (!isLive() || bytes == null || bytes.isEmpty) return false;
    await deliver('image', await compute(prepareJournalImage, bytes));
    return true;
  }

  /// Puts the page's copied selection on the clipboard; for a cut, then
  /// tells the page to remove it.
  Future<void> copy(Map<String, dynamic> copy) async {
    final text = copy['text'] as String?;
    final html = copy['html'] as String?;
    final cutToken = copy['token'] as int?;
    if (text == null || html == null) return;
    try {
      // A picture group is flattened to one PNG. Put the picture itself on
      // the clipboard, never the "[Copied picture group]" placeholder text.
      final groupPng = journalGroupCopyPng(html);
      if (groupPng != null) {
        await copyStudyExport(text: '', html: html, png: groupPng);
      } else if (copy['plain'] == true) {
        await Clipboard.setData(ClipboardData(text: text));
      } else {
        await copyStudyExport(text: text, html: html);
      }
      if (isReady() && cutToken != null) {
        await controller.runJavaScript('window.finishJournalCut($cutToken)');
      }
    } catch (_) {
      say('Could not copy the selection.');
    }
  }
}

typedef _Deliver = Future<bool> Function(String kind, Object value);

String _js(Object value) => jsonEncode(value).replaceAll('<', r'<');
