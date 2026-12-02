import 'dart:io';

class FileListing {
  /// Paths of the files to rename.
  final List<String> files;

  /// Folders that could not be read, so their files are missing.
  final List<String> unreadableFolders;

  /// True when the search was cancelled; [files] is then incomplete.
  final bool cancelled;

  const FileListing(
    this.files,
    this.unreadableFolders, {
    this.cancelled = false,
  });
}

class FileListingService {
  /// Turns dropped or picked [paths] into the files to rename. Files are
  /// kept as-is; folders are replaced by every file inside them, at any
  /// depth. Folders themselves are never included, and links to folders are
  /// not followed, so a link can't pull in files from elsewhere or loop.
  ///
  /// [onProgress] is called with the number of files found so far, and the
  /// search stops early once [isCancelled] returns true.
  static Future<FileListing> expand(
    Iterable<String> paths, {
    void Function(int found)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final files = <String>[];
    final unreadable = <String>[];
    bool cancelled() => isCancelled?.call() ?? false;

    void add(String path) {
      files.add(path);
      onProgress?.call(files.length);
    }

    Future<void> walk(Directory dir) async {
      final List<FileSystemEntity> entries;
      try {
        entries = await dir.list(followLinks: false).toList();
      } on FileSystemException {
        unreadable.add(dir.path);
        return;
      }
      for (final entry in entries) {
        if (cancelled()) return;
        switch (entry) {
          case Directory():
            await walk(entry);
          case File():
            add(entry.path);
          case Link():
            // A link to a file is renamed like a file; links to folders
            // are skipped.
            if (await FileSystemEntity.isFile(entry.path)) {
              add(entry.path);
            }
          default:
            break;
        }
      }
    }

    for (final path in paths) {
      if (cancelled()) break;
      if (await FileSystemEntity.isDirectory(path)) {
        await walk(Directory(path));
      } else {
        add(path);
      }
    }
    return FileListing(files, unreadable, cancelled: cancelled());
  }
}
