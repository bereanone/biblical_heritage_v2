import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:studybible2/core/bootstrap/sandbox_bootstrap.dart';
import 'package:studybible2/core/database/study_bible_database.dart';
import 'package:studybible2/features/reader/presentation/viewer_markup_span_builder.dart';
import 'package:studybible2/features/reader/presentation/viewer_strongs_repository.dart';

class _SupportPath extends PathProviderPlatform {
  _SupportPath(this.path);
  final String path;

  @override
  Future<String> getApplicationSupportPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Bible asset upgrade resolves exact Greek, Hebrew and Aramaic forms',
    () async {
      final support = await Directory.systemTemp.createTemp(
        'scrivener-upgrade-',
      );
      final previousPaths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _SupportPath(support.path);
      addTearDown(() async {
        PathProviderPlatform.instance = previousPaths;
        await support.delete(recursive: true);
      });

      SandboxBootstrap.ensureSqfliteInitializedOnce();
      final biblePath = await SandboxBootstrap.bibleDatabasePath();
      await Directory('${support.path}/databases').create();
      final userFile = File('${support.path}/databases/user.db');
      await userFile.writeAsString('personal data');
      final old = await openDatabase(biblePath, singleInstance: false);
      await old.execute('PRAGMA user_version = 20261005');
      await old.close();

      const repository = ViewerStrongsRepository();
      final presentSubjunctive = await repository.loadVerseWords(
        blockId: 29066,
        phraseIndex: 8,
        strongsId: 'G2097',
      );
      final aorist = await repository.loadVerseWords(
        blockId: 29066,
        phraseIndex: 12,
        strongsId: 'G2097',
      );
      final database = await StudyBibleDatabase.instance.bible;
      final row = (await database.query(
        'bible_blocks',
        columns: ['html', 'plain_text'],
        where: 'id = ?',
        whereArgs: [29067],
      )).single;
      final segments = parseViewerMarkupSegments(
        html: row['html'] as String,
        fallbackText: row['plain_text'] as String,
        baseStyle: const TextStyle(),
        redLetterColor: Colors.red,
      );
      final displayedText = segments.map((segment) => segment.text).join();
      final phraseOffset = displayedText.indexOf('preach any other gospel');
      expect(phraseOffset, isNonNegative);
      final phrase = viewerMappedPhraseAtTextOffset(segments, phraseOffset)!;
      expect(phrase.text, 'preach any other gospel');
      final presentIndicative = await repository.loadVerseWords(
        blockId: 29067,
        phraseIndex: phrase.tokenIndex,
        strongsId: phrase.strongs.single,
      );
      expect(presentSubjunctive.single.form, 'εὐαγγελίζηται');
      expect(aorist.single.form, 'εὐηγγελισάμεθα');
      expect(presentIndicative.single.form, 'εὐαγγελίζεται');
      expect(
        presentIndicative.single.grammar,
        contains('Present Middle Indicative'),
      );
      final beginning = await repository.loadVerseWords(
        blockId: 1,
        phraseIndex: 1,
        strongsId: 'H7225',
      );
      expect(beginning.single.form, 'בְּרֵאשִׁית');
      expect(beginning.single.grammar, startsWith('Hebrew: Preposition'));

      final servants = await repository.loadVerseWords(
        blockId: 21763,
        phraseIndex: 9,
        strongsId: 'H5649',
      );
      expect(servants.single.grammar, startsWith('Aramaic:'));
      expect(servants.single.form, 'לעבדיך');
      expect(servants.single.reading, 'לְעַבְדָךְ');

      final verseMap = await database.rawQuery('''
        SELECT source_ref, alignment
        FROM hebrew_block_verses
        JOIN hebrew_verses USING (source_id)
        JOIN bible_blocks ON bible_blocks.id = hebrew_block_verses.block_id
        WHERE book_number = 1 AND chapter = 31 AND block_index = 55
        ''');
      expect(verseMap.single, {'source_ref': 'Gen.32.1', 'alignment': 'full'});
      final fullStrong = await repository.loadStrongHebrewEntry('H7225');
      expect(fullStrong?.definition, contains('time, order or rank'));
      expect(fullStrong?.renderings, contains('first(-fruits'));
      final reshith = await repository.loadBdbEntry('H7225');
      expect(reshith?.articleId, 'BDB08829');
      expect(reshith?.additionalArticles, isEmpty);
      expect(reshith?.parts.where((part) => part.blockId == 1), isNotEmpty);
      final hesed = await repository.loadBdbEntry('H2617');
      expect(hesed?.text, contains('goodness, kindness'));
      expect(
        hesed?.additionalArticles.single.text,
        contains('shame, reproach'),
      );
      expect(await userFile.readAsString(), 'personal data');
      expect(await File('$biblePath.next').exists(), isFalse);
      expect(
        await repository.loadVerseWords(
          blockId: 29067,
          phraseIndex: 9,
          strongsId: 'G3056',
        ),
        isEmpty,
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
