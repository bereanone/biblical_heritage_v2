import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum PdfReadingLayout { continuous, horizontal, facing }

class PdfReadingState {
  const PdfReadingState({
    this.page = 1,
    this.bookmarks = const [],
    this.layout = PdfReadingLayout.continuous,
  });
  final int page;
  final List<int> bookmarks;
  final PdfReadingLayout layout;

  factory PdfReadingState.decode(String? value) {
    try {
      final data = jsonDecode(value ?? '{}') as Map<String, dynamic>;
      final pages =
          ((data['bookmarks'] as List?) ?? const [])
              .whereType<int>()
              .where((n) => n > 0)
              .toSet()
              .toList()
            ..sort();
      return PdfReadingState(
        page: data['page'] is int && data['page'] > 0 ? data['page'] : 1,
        bookmarks: pages,
        layout: PdfReadingLayout.values.firstWhere(
          (v) => v.name == data['layout'],
          orElse: () => PdfReadingLayout.continuous,
        ),
      );
    } catch (_) {
      return const PdfReadingState();
    }
  }
  String encode() =>
      jsonEncode({'page': page, 'bookmarks': bookmarks, 'layout': layout.name});

  PdfReadingState forPageCount(int count) => PdfReadingState(
    page: count > 0 ? page.clamp(1, count) : 1,
    bookmarks: bookmarks.where((p) => p <= count).toList(),
    layout: layout,
  );
}

/// Reader preferences are separate from the original PDF and Journal notes.
class PdfReadingStore {
  PdfReadingStore(String path)
    : key = 'pdf_reader_v1_${sha256.convert(utf8.encode(path))}';
  final String key;
  Future<void> _pending = Future.value();
  Future<PdfReadingState> load() async => PdfReadingState.decode(
    (await SharedPreferences.getInstance()).getString(key),
  );
  Future<void> save(PdfReadingState state) {
    final encoded = state.encode();
    _pending = _pending.catchError((Object _) {}).then((_) async {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(key, encoded)) {
        throw StateError('Could not save PDF reading position.');
      }
    });
    return _pending;
  }
}
