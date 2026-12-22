import 'library_index_store.dart';
import 'library_models.dart';

/// Stub for platforms without `dart:io` file-system access.
class DirectoryLibraryIndexStore implements LibraryIndexStore {
  DirectoryLibraryIndexStore(this.directoryPath);

  final String directoryPath;

  @override
  Future<LibraryIndex?> loadIndex() {
    throw UnsupportedError(
      'DirectoryLibraryIndexStore is unavailable on this runtime platform.',
    );
  }

  @override
  Future<void> saveIndex(LibraryIndex index) {
    throw UnsupportedError(
      'DirectoryLibraryIndexStore is unavailable on this runtime platform.',
    );
  }
}
