import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studybible2/core/bootstrap/publisher_content.dart';
import 'package:studybible2/features/library/presentation/optional_content_actions.dart';

class _Bundle extends CachingAssetBundle {
  _Bundle(this.index);
  final Map<String, Object> index;
  @override
  Future<ByteData> load(String key) async {
    if (key != PublisherContent.indexKey) {
      throw StateError('A core start must not read $key');
    }
    return ByteData.sublistView(
      Uint8List.fromList(utf8.encode(jsonEncode(index))),
    );
  }
}

void main() {
  test('a core build starts with no network and no book media', () async {
    final content = PublisherContent(_Bundle({'schema': 1, 'mode': 'core'}));
    await content.prepare((_) {});
    expect(content.coreOnly, isTrue);
    expect(content.optionalMode, isTrue, reason: 'skips bundled-library setup');
    expect(content.optionalDownload, isNull, reason: 'nothing is fetched');

    final full = PublisherContent(_Bundle({'schema': 1, 'mode': 'bundled'}));
    await full.prepare((_) {});
    expect(full.coreOnly, isFalse);
    expect(full.optionalMode, isFalse);
  });

  testWidgets('core builds show the three optional Get actions', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: OptionalContentActions(show: true)),
      ),
    );
    for (final label in ['Get Top Shelf', 'Get Ellen White', 'Get Pioneers']) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: OptionalContentActions(show: false)),
      ),
    );
    expect(find.text('Get Top Shelf'), findsNothing);
  });
}
