import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studybible2/core/widgets/document_view_switch.dart';
import 'package:studybible2/features/pdf/pdf_source_document_store.dart';

void main() {
  test(
    'source links use explicit document IDs and keep different PDFs separate',
    () async {
      SharedPreferences.setMockInitialValues({});
      expect(await PdfSourceDocumentStore.load('/books/One.pdf'), null);
      await PdfSourceDocumentStore.link('/books/One.pdf', 'manuscript-1');
      expect(
        await PdfSourceDocumentStore.load('/books/One.pdf'),
        'manuscript-1',
      );
      expect(await PdfSourceDocumentStore.load('/books/Two.pdf'), null);
    },
  );

  testWidgets('Read and Edit remain visible and busy disables switching', (
    tester,
  ) async {
    var read = 0, edit = 0;
    Widget screen(bool busy) => MaterialApp(
      home: Scaffold(
        body: DocumentViewSwitch(
          mode: DocumentViewMode.read,
          busy: busy,
          onRead: () => read++,
          onEdit: () => edit++,
        ),
      ),
    );
    await tester.pumpWidget(screen(false));
    await tester.tap(find.text('Edit'));
    await tester.tap(find.text('Read'));
    expect(edit, 1);
    expect(read, 1);
    await tester.pumpWidget(screen(true));
    await tester.tap(find.text('Edit'));
    expect(edit, 1);
  });
}
