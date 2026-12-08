part of 'journal_word_document.dart';

void _configureJournalWordSection(
  DocxDocumentBuilder document,
  JournalPageSetup pageSetup,
  bool forPdf,
  int chapterHeadingLevel,
) {
  if (!pageSetup.isDefault) {
    final fallback = pageSetup.margins.points ?? 72;
    document.section(
      pageSize: switch (pageSetup.paper) {
        JournalPaper.letter => DocxPageSize.letter,
        JournalPaper.a4 => DocxPageSize.a4,
        JournalPaper.legal => DocxPageSize.legal,
      },
      orientation: pageSetup.landscape
          ? DocxPageOrientation.landscape
          : DocxPageOrientation.portrait,
      header: _wordHeader(pageSetup, forPdf, chapterHeadingLevel),
      footer: _wordFooter(pageSetup, forPdf),
      marginTop: ((pageSetup.edges?.top ?? fallback) * 20).round(),
      marginRight: ((pageSetup.edges?.right ?? fallback) * 20).round(),
      marginBottom: ((pageSetup.edges?.bottom ?? fallback) * 20).round(),
      marginLeft: ((pageSetup.edges?.left ?? fallback) * 20).round(),
    );
  }
}

DocxHeader? _wordHeader(
  JournalPageSetup pageSetup,
  bool forPdf,
  int chapterHeadingLevel,
) {
  if (!pageSetup.chapterHeaders &&
      !pageSetup.pageNumbers.inHeader &&
      pageSetup.headerHtml.isEmpty)
    return null;
  return DocxHeader(
    children: [
      ..._pageTextBlocks(pageSetup.headerHtml, forPdf: forPdf),
      if (pageSetup.chapterHeaders || pageSetup.pageNumbers.inHeader)
        DocxParagraph(
          align: pageSetup.chapterHeaders ? DocxAlign.left : DocxAlign.center,
          children: [
            if (pageSetup.chapterHeaders)
              _ChapterTitleField(chapterHeadingLevel),
            if (pageSetup.chapterHeaders && pageSetup.pageNumbers.inHeader)
              const DocxTab(),
            if (pageSetup.pageNumbers.inHeader) const DocxPageNumber(),
          ],
        ),
    ],
  );
}

DocxFooter? _wordFooter(JournalPageSetup pageSetup, bool forPdf) {
  if (!pageSetup.pageNumbers.inFooter && pageSetup.footerHtml.isEmpty) {
    return null;
  }
  return DocxFooter(
    children: [
      ..._pageTextBlocks(pageSetup.footerHtml, forPdf: forPdf),
      if (pageSetup.pageNumbers.inFooter)
        const DocxParagraph(
          align: DocxAlign.center,
          children: [DocxPageNumber()],
        ),
    ],
  );
}

void _addJournalWordDecorativeFonts(
  DocxDocumentBuilder document,
  Uint8List? explora,
  Uint8List? almendraDisplay,
) {
  if (explora != null) document.addFont('Explora', explora);
  if (almendraDisplay != null) {
    document.addFont('Almendra Display', almendraDisplay);
  }
}
