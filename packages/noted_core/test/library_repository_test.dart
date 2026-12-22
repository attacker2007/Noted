import 'dart:io';

import 'package:noted_core/noted_core.dart';

typedef _AsyncTestFn = Future<void> Function();

Future<void> main() async {
  final tests = <String, _AsyncTestFn>{
    'cold start seeds sample workspace and reloads identically from disk':
        _testColdStartAndDiskReload,
    'notebook create, rename, reorder, and delete persist across reload':
        _testNotebookOrganizationAndDelete,
    'note create, rename, reorder, move, and tags persist across reload':
        _testNoteOrganizationAndTags,
    'page add, reorder, delete, and last-page guard persist in .noted':
        _testPageOperationsAndGuard,
    'trash, restore (original & fallback), permanent delete, and empty trash':
        _testTrashAndRestoreLifecycle,
    'local search matches title, tag, notebook title, filters, and trash':
        _testLocalSearch,
  };

  var passed = 0;
  var failed = 0;

  for (final entry in tests.entries) {
    try {
      await entry.value();
      stdout.writeln('PASS: ${entry.key}');
      passed++;
    } catch (error, stackTrace) {
      stderr.writeln('FAIL: ${entry.key}');
      stderr.writeln('  $error');
      stderr.writeln('  ${stackTrace.toString().split('\n').first}');
      failed++;
    }
  }

  stdout.writeln('');
  stdout.writeln('Summary: $passed passed, $failed failed.');
  if (failed > 0) {
    exit(1);
  }
}

Future<void> _withTempDir(Future<void> Function(Directory dir) body) async {
  final dir = Directory.systemTemp.createTempSync('noted_m3_library_test_');
  try {
    await body(dir);
  } finally {
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  }
}

Future<void> _testColdStartAndDiskReload() async {
  await _withTempDir((dir) async {
    final repo1 = LocalLibraryRepository.directory(dir.path);
    await repo1.initialize(seedSampleIfEmpty: true);

    _expect(repo1.isInitialized, 'repo1 initialized');
    _expect(repo1.loadWarnings.isEmpty, 'no warnings on seed');
    _expect(repo1.notebooks.length == 2, '2 seeded notebooks');
    _expect(repo1.allActiveNotes.length == 2, '2 seeded notes');

    _expect(File('${dir.path}/library.json').existsSync(), 'library.json exists');
    _expect(
      !File('${dir.path}/library.json.tmp').existsSync(),
      'no leftover library.json.tmp',
    );
    _expect(
      File('${dir.path}/notes/note-sample-001.noted').existsSync(),
      'seeded .noted archive exists',
    );

    final repo2 = LocalLibraryRepository.directory(dir.path);
    await repo2.initialize(seedSampleIfEmpty: false);

    _expect(repo2.loadWarnings.isEmpty, 'no warnings on disk reload');
    _expect(
      _listEquals(repo1.notebooks, repo2.notebooks),
      'notebooks match identically after reload',
    );
    _expect(
      repo2.noteById('note-sample-001') == repo1.noteById('note-sample-001'),
      'sample note and strokes match identically after reload',
    );
  });
}

Future<void> _testNotebookOrganizationAndDelete() async {
  await _withTempDir((dir) async {
    var tick = 0;
    DateTime clock() =>
        DateTime.utc(2026, 12, 22, 15, 0, tick++);

    final repo = LocalLibraryRepository.directory(dir.path, clock: clock);
    await repo.initialize(seedSampleIfEmpty: false);

    final nbA = await repo.createNotebook('Alpha');
    final nbB = await repo.createNotebook('Beta');
    await repo.renameNotebook(nbA.id, 'Alpha Renamed');
    await repo.reorderNotebooks(1, 0);

    final noteInBeta = await repo.createNote(notebookId: nbB.id, title: 'Keep Me');
    await repo.deleteNotebook(nbB.id, moveNotesToTrash: true);

    final reloaded = LocalLibraryRepository.directory(dir.path, clock: clock);
    await reloaded.initialize(seedSampleIfEmpty: false);

    _expect(reloaded.notebooks.length == 1, '1 notebook remains');
    _expect(reloaded.notebooks.first.title == 'Alpha Renamed', 'rename persisted');
    _expect(reloaded.noteById(noteInBeta.id) == null, 'deleted nb note not active');
    _expect(reloaded.trashedNotes.length == 1, 'note moved to trash');
    _expect(reloaded.trashedNotes.first.noteId == noteInBeta.id, 'correct trashed id');
  });
}

Future<void> _testNoteOrganizationAndTags() async {
  await _withTempDir((dir) async {
    var tick = 0;
    DateTime clock() => DateTime.utc(2026, 12, 22, 15, 10, tick++);

    final repo = LocalLibraryRepository.directory(dir.path, clock: clock);
    await repo.initialize(seedSampleIfEmpty: false);

    final nb1 = await repo.createNotebook('Work');
    final nb2 = await repo.createNotebook('Personal');

    final n1 = await repo.createNote(notebookId: nb1.id, title: 'First');
    final n2 = await repo.createNote(notebookId: nb1.id, title: 'Second');
    await repo.reorderNotesInNotebook(nb1.id, 1, 0);
    await repo.renameNote(n1.id, 'First Edited');

    await repo.setNoteTags(n1.id, <String>['Meeting', 'meeting', '  Urgent ', '']);
    await repo.addNoteTag(n1.id, 'Q4');
    await repo.removeNoteTag(n1.id, 'URGENT');

    await repo.moveNoteToNotebook(n2.id, nb2.id);

    final reloaded = LocalLibraryRepository.directory(dir.path, clock: clock);
    await reloaded.initialize(seedSampleIfEmpty: false);

    final rNb1 = reloaded.notebookById(nb1.id)!;
    final rNb2 = reloaded.notebookById(nb2.id)!;
    _expect(rNb1.noteIds.length == 1 && rNb1.noteIds.first == n1.id, 'n1 in nb1');
    _expect(rNb2.noteIds.length == 1 && rNb2.noteIds.first == n2.id, 'n2 moved to nb2');

    final rN1 = reloaded.noteById(n1.id)!;
    _expect(rN1.title == 'First Edited', 'note rename persisted');
    _expect(
      _listEquals(rN1.tags, const <String>['Meeting', 'Q4']),
      'tags normalized, deduplicated, added, and removed cleanly',
    );
    _expect(
      reloaded.noteById(n2.id)!.notebookId == nb2.id,
      'moved note notebookId updated inside .noted archive',
    );
  });
}

Future<void> _testPageOperationsAndGuard() async {
  await _withTempDir((dir) async {
    var tick = 0;
    DateTime clock() => DateTime.utc(2026, 12, 22, 15, 20, tick++);

    final repo = LocalLibraryRepository.directory(dir.path, clock: clock);
    await repo.initialize(seedSampleIfEmpty: false);
    final nb = await repo.createNotebook('Pages');
    var note = await repo.createNote(
      notebookId: nb.id,
      title: 'Multi-page',
      backgroundType: PageBackgroundType.blank,
    );

    final p0Id = note.pages[0].id;
    note = await repo.addPage(note.id, backgroundType: PageBackgroundType.grid);
    final p1Id = note.pages[1].id;
    note = await repo.addPage(note.id, backgroundType: PageBackgroundType.dot);
    final p2Id = note.pages[2].id;

    // Move p2 (index 2) to front (index 0)
    note = await repo.reorderPages(note.id, 2, 0);
    _expect(note.pages[0].id == p2Id && note.pages[0].index == 0, 'p2 at index 0');
    _expect(note.pages[1].id == p0Id && note.pages[1].index == 1, 'p0 at index 1');
    _expect(note.pages[2].id == p1Id && note.pages[2].index == 2, 'p1 at index 2');

    // Delete middle page
    note = await repo.deletePage(note.id, 1);
    _expect(note.pages.length == 2, '2 pages remain');
    _expect(note.pages[0].index == 0 && note.pages[1].index == 1, 'indices contiguous');

    // Reload from disk
    final reloaded = LocalLibraryRepository.directory(dir.path, clock: clock);
    await reloaded.initialize(seedSampleIfEmpty: false);
    final rNote = reloaded.noteById(note.id)!;
    _expect(rNote == note, 'page edits persisted in .noted archive');

    // Delete until 1 page left, then assert guard throws StateError
    await reloaded.deletePage(note.id, 1);
    var threw = false;
    try {
      await reloaded.deletePage(note.id, 0);
    } on StateError {
      threw = true;
    }
    _expect(threw, 'deleting last remaining page throws StateError');
  });
}

Future<void> _testTrashAndRestoreLifecycle() async {
  await _withTempDir((dir) async {
    var tick = 0;
    DateTime clock() => DateTime.utc(2026, 12, 22, 15, 30, tick++);

    final repo = LocalLibraryRepository.directory(dir.path, clock: clock);
    await repo.initialize(seedSampleIfEmpty: false);

    final nb = await repo.createNotebook('Journal');
    final n1 = await repo.createNote(notebookId: nb.id, title: 'Day 1');
    final n2 = await repo.createNote(notebookId: nb.id, title: 'Day 2');

    // Move n1 to trash & restore to original notebook
    await repo.moveNoteToTrash(n1.id);
    _expect(repo.noteById(n1.id) == null, 'n1 hidden from active notes');
    _expect(repo.trashedNotes.length == 1, '1 item in trash');

    final restored1 = await repo.restoreNoteFromTrash(n1.id);
    _expect(restored1.notebookId == nb.id, 'restored to original notebook');
    _expect(repo.trashedNotes.isEmpty, 'trash empty after restore');

    // Move n2 to trash, delete its original notebook, restore with fallback
    await repo.moveNoteToTrash(n2.id);
    await repo.deleteNotebook(nb.id, moveNotesToTrash: true);
    _expect(repo.notebooks.isEmpty, 'no notebooks remain');

    final restored2 = await repo.restoreNoteFromTrash(
      n2.id,
      restoredNotebookTitle: 'Recovered',
    );
    _expect(repo.notebooks.length == 1, 'fallback notebook created');
    _expect(repo.notebooks.first.title == 'Recovered', 'fallback title used');
    _expect(
      restored2.notebookId == repo.notebooks.first.id,
      'restored note assigned to fallback notebook',
    );

    // Permanent delete removes .noted file from disk
    final n1Path = '${dir.path}/notes/${n1.id}.noted';
    _expect(File(n1Path).existsSync(), 'n1 .noted file exists before delete');
    await repo.permanentlyDeleteNote(n1.id);
    _expect(!File(n1Path).existsSync(), 'n1 .noted file removed on delete');

    // Empty trash deletes remaining trashed .noted files
    final n2Path = '${dir.path}/notes/${n2.id}.noted';
    await repo.moveNoteToTrash(n2.id);
    await repo.emptyTrash();
    _expect(repo.trashedNotes.isEmpty, 'trash empty');
    _expect(!File(n2Path).existsSync(), 'n2 .noted file removed by emptyTrash');
  });
}

Future<void> _testLocalSearch() async {
  final repo = LocalLibraryRepository.memory();
  await repo.initialize(seedSampleIfEmpty: false);

  final nbPhysics = await repo.createNotebook('Physics Notes');
  final nbIdeas = await repo.createNotebook('Ideas');

  final n1 = await repo.createNote(notebookId: nbPhysics.id, title: 'Optics Lab');
  await repo.setNoteTags(n1.id, <String>['Exam', 'Lenses']);

  final n2 = await repo.createNote(notebookId: nbIdeas.id, title: 'App Sketch');
  await repo.setNoteTags(n2.id, <String>['Design', 'exam']);

  final n3 = await repo.createNote(notebookId: nbIdeas.id, title: 'Old Draft');
  await repo.setNoteTags(n3.id, <String>['Exam']);
  await repo.moveNoteToTrash(n3.id);

  // Title match
  final byTitle = repo.searchNotes(const LibrarySearchQuery(text: 'optics'));
  _expect(byTitle.length == 1 && byTitle.first.id == n1.id, 'title match');

  // Tag match (case-insensitive)
  final byTag = repo.searchNotes(const LibrarySearchQuery(tag: 'EXAM'));
  _expect(byTag.length == 2, 'exact tag match excludes trash');

  // Notebook title match
  final byNbTitle = repo.searchNotes(const LibrarySearchQuery(text: 'physics'));
  _expect(byNbTitle.length == 1 && byNbTitle.first.id == n1.id, 'notebook title match');

  // Notebook-scoped search
  final scoped = repo.searchNotes(
    LibrarySearchQuery(notebookId: nbIdeas.id, text: 'design'),
  );
  _expect(scoped.length == 1 && scoped.first.id == n2.id, 'scoped search');

  // Include trashed
  final trashedMatches = repo.searchNotes(
    const LibrarySearchQuery(tag: 'exam', includeTrashed: true),
  );
  _expect(
    trashedMatches.length == 1 && trashedMatches.first.id == n3.id,
    'trash search returns only trashed matches',
  );

  // Sorted unique tags
  final allTags = repo.listAllTags();
  _expect(allTags.length == 3, '3 unique active tags');
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

void _expect(bool condition, String message) {
  if (!condition) {
    throw StateError('Assertion failed: $message');
  }
}
