import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:studybible2/features/journal/presentation/journal_editor.dart';

class _TestSupportPath extends PathProviderPlatform {
  _TestSupportPath(this.path);
  final String path;

  @override
  Future<String> getApplicationSupportPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'expands every verse and refuses a partially invalid reference',
    () async {
      final support = await Directory.systemTemp.createTemp(
        'journal-scripture-',
      );
      final original = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _TestSupportPath(support.path);
      addTearDown(() async {
        PathProviderPlatform.instance = original;
        await support.delete(recursive: true);
      });

      final expanded = await loadJournalScriptureExpansion(
        ' Galatians 1:9–12 ',
      );
      final lines = expanded.split('\n');
      expect(lines, hasLength(6));
      expect(lines[0], startsWith('As we said before'));
      expect(lines[1], startsWith('For do I now persuade men'));
      expect(lines[2], startsWith('But I certify you'));
      expect(lines[3], endsWith('the revelation of Jesus Christ.'));
      expect(lines.last, 'Galatians 1:9–12 (KJV)');

      await expectLater(
        loadJournalScriptureExpansion('Galatians 1:9–12; 1:25'),
        throwsFormatException,
      );
    },
  );
}
