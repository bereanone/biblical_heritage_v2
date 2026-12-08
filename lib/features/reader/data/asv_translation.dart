import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

/// eBible.org's public-domain American Standard Version (1901), VPL edition.
class AsvTranslation {
  AsvTranslation._(this._verses);

  static final instance = AsvTranslationStore();

  static const source = 'https://ebible.org/Scriptures/eng-asv_vpl.zip';
  static const _textName = 'eng-asv_vpl.txt';
  static const _textSha256 =
      '8924ef74086d572425b1e335f531c7c529a561969e5c851e456b84c2ce6ad858';
  static const _bookCodes =
      'GEN EXO LEV NUM DEU JOS JDG RUT 1SA 2SA 1KI 2KI 1CH 2CH EZR NEH EST '
      'JOB PSA PRO ECC SOL ISA JER LAM EZE DAN HOS JOE AMO OBA JON MIC NAH '
      'HAB ZEP HAG ZEC MAL MAT MAR LUK JOH ACT ROM 1CO 2CO GAL EPH PHI COL '
      '1TH 2TH 1TI 2TI TIT PHM HEB JAM 1PE 2PE 1JO 2JO 3JO JUD REV';
  static final _bookNumbers = {
    for (final (index, code) in _bookCodes.split(' ').indexed) code: index + 1,
  };
  static final _line = RegExp(r'^([A-Z0-9]{3}) ([0-9]+):([0-9]+) (.*)$');

  final Map<(int, int, int), String> _verses;

  String? verse(int book, int chapter, int verse) =>
      _verses[(book, chapter, verse)];

  static AsvTranslation _parse(List<int> bytes) {
    if (sha256.convert(bytes).toString() != _textSha256) {
      throw const FormatException(
        'The ASV download did not match this edition.',
      );
    }
    final verses = <(int, int, int), String>{};
    for (final line in const LineSplitter().convert(utf8.decode(bytes))) {
      final match = _line.firstMatch(line);
      final book = _bookNumbers[match?.group(1)];
      if (match == null || book == null) {
        throw const FormatException('Unrecognized ASV verse.');
      }
      final address = (book, int.parse(match[2]!), int.parse(match[3]!));
      if (verses.containsKey(address)) {
        throw const FormatException('Duplicate ASV verse.');
      }
      verses[address] = match[4]!.trim();
    }
    if (verses.length != 31102) {
      throw const FormatException('Incomplete ASV edition.');
    }
    return AsvTranslation._(verses);
  }

  static File _cache(Directory directory) =>
      File('${directory.path}/asv-1901-v1.txt');

  static Future<AsvTranslation?> _read(Directory directory) async {
    final file = _cache(directory);
    if (!await file.exists() || await file.length() > 5 * 1024 * 1024) {
      return null;
    }
    try {
      final bytes = await file.readAsBytes();
      return await Isolate.run(() => _parse(bytes));
    } on FormatException {
      return null;
    }
  }

  static Future<AsvTranslation> _download(Directory directory) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final request = await client.getUrl(Uri.parse(source));
      final response = await request.close().timeout(
        const Duration(seconds: 30),
      );
      if (response.statusCode != HttpStatus.ok) {
        throw const HttpException(
          'eBible.org could not provide the ASV edition.',
        );
      }
      const maxDownload = 6 * 1024 * 1024;
      final download = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 30))) {
        if (download.length + chunk.length > maxDownload) {
          throw const FormatException(
            'The ASV download was larger than expected.',
          );
        }
        download.addAll(chunk);
      }
      final (bytes, edition) = await Isolate.run(() {
        final zip = ZipDecoder().decodeBytes(download);
        final entry = zip.findFile(_textName);
        if (entry == null || entry.size > 5 * 1024 * 1024) {
          throw const FormatException('The ASV archive is incomplete.');
        }
        final bytes = entry.content;
        return (bytes, _parse(bytes));
      });
      await directory.create(recursive: true);
      final cache = _cache(directory);
      final pending = File('${cache.path}.download');
      try {
        await pending.writeAsBytes(bytes, flush: true);
        await pending.rename(cache.path);
      } finally {
        if (await pending.exists()) await pending.delete();
      }
      return edition;
    } finally {
      client.close(force: true);
    }
  }
}

class AsvTranslationStore {
  AsvTranslationStore({Future<Directory> Function()? directory})
    : _directory = directory ?? _translationDirectory;

  final Future<Directory> Function() _directory;
  AsvTranslation? _edition;
  Future<AsvTranslation>? _downloading;

  static Future<Directory> _translationDirectory() async {
    final support = await getApplicationSupportDirectory();
    return Directory('${support.path}/Bible Translations');
  }

  Future<AsvTranslation?> load() async =>
      _edition ??= await AsvTranslation._read(await _directory());

  Future<AsvTranslation> download() async {
    final previous = _downloading;
    if (previous != null) return previous;
    final download = _download();
    _downloading = download;
    try {
      return await download;
    } finally {
      _downloading = null;
    }
  }

  Future<AsvTranslation> _download() async =>
      await load() ??
      (_edition = await AsvTranslation._download(await _directory()));
}
