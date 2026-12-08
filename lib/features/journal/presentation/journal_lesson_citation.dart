/// Lesson citation text helpers, kept apart from the lesson view so that view
/// stays within its code-health budget.
library;

/// A leading "and" or "see (also)" in a split lesson citation.
final lessonCitationPrefix = RegExp(
  r'^(?:and\s+|see(?:\s+also)?\s+)',
  caseSensitive: false,
);

// A comma or "and" that starts a new book, e.g. ", 2 Peter" or ", and Genesis".
// A verse list (", 28") or a translation tag (", NKJV") is not a new book.
final _bookBoundary = RegExp(
  r'\s*(?:,\s*(?:and\s+)?|\s+and\s+)(?=(?:[1-3]\s*)?[A-Z][a-z])',
);

/// Lessons list passages from different books with commas ("Hebrews 11:7,
/// 2 Peter 2:5, and Genesis 6:9"), while the shared Bible popup separates
/// passages with semicolons. Without this the whole list fails to resolve and
/// the popup can only show the lesson's stored text, whose verses cannot be
/// opened in the Bible reader.
String lessonPopupCitation(String reference) =>
    reference.trim().replaceAll(_bookBoundary, '; ');
