import 'journal_document_file.dart';
import 'journal_repository.dart';

/// Collects the note and its related records for a portable file save.
Future<JournalDocumentFile> journalDocumentSnapshot(
  JournalRepository repository,
  JournalDocument note,
) async => JournalDocumentFile(
  title: note.title,
  html: note.html,
  position: note.position,
  pageSetup: note.pageSetup,
  links: await repository.contexts(note.id),
  annotations: await repository.lessonAnnotations(note.id),
);
