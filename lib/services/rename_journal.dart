import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// One file in a recorded rename: its old path, its new path, and the
/// temporary path it passes through, if any.
typedef JournalMove = ({String from, String to, String? temp});

class RecoveryResult {
  /// True when the app stopped while a rename was running.
  final bool interrupted;

  /// Files moved back from a temporary name to their original name.
  final List<String> restored;

  /// Files still at a temporary name, with the reason they couldn't be
  /// moved back.
  final List<({String tempPath, String originalPath, String reason})> stuck;

  /// Files that got their new name and can still be undone, old path to new
  /// path: the last finished rename, or the finished part of an interrupted
  /// one.
  final Map<String, String> undoable;

  const RecoveryResult({
    this.interrupted = false,
    this.restored = const [],
    this.stuck = const [],
    this.undoable = const {},
  });
}

/// Keeps a record of the current or last rename on disk.
///
/// While a rename runs, the record lists every planned move, so if the app
/// stops part-way (a crash or power cut) the next start can move stranded
/// files back and offer to undo the rest. Once a rename finishes, the record
/// keeps what it did, so it can still be undone after the app restarts.
///
/// Temporary files are the user's real files, never copies, so they are only
/// ever renamed back, never deleted.
class RenameJournal {
  final File file;

  RenameJournal(this.file);

  static Future<RenameJournal> open() async {
    final dir = await getApplicationSupportDirectory();
    return RenameJournal(
      File('${dir.path}${Platform.pathSeparator}rename-journal.json'),
    );
  }

  /// Records a rename that is about to start, before any file moves. Call
  /// again with [tempsDone] once every file that needs a temporary name is
  /// at it: from then on, a file whose temporary name is gone has reached its
  /// new name.
  Future<void> recordRunning(
    List<JournalMove> moves, {
    bool tempsDone = false,
  }) => _write('running', [
    for (final m in moves) {'from': m.from, 'to': m.to, 'temp': m.temp},
  ], tempsDone: tempsDone);

  /// Records a finished rename that can be undone: old path to new path.
  /// With no moves, the record is cleared.
  Future<void> recordDone(Map<String, String> moves) async {
    if (moves.isEmpty) return clear();
    await _write('done', [
      for (final MapEntry(key: from, value: to) in moves.entries)
        {'from': from, 'to': to},
    ]);
  }

  /// Whether the record is of a rename that never finished.
  Future<bool> isRunning() async {
    if (!await file.exists()) return false;
    try {
      final data = jsonDecode(await file.readAsString());
      return data is Map && data['state'] != 'done';
    } on FormatException {
      return false;
    }
  }

  Future<void> clear() async {
    if (await file.exists()) await file.delete();
  }

  Future<void> _write(
    String state,
    List<Map<String, String?>> moves, {
    bool tempsDone = false,
  }) async {
    await file.parent.create(recursive: true);
    await file.writeAsString(
      jsonEncode({'state': state, 'tempsDone': tempsDone, 'moves': moves}),
      flush: true,
    );
  }

  /// Reads the record when the app starts.
  ///
  /// After a finished rename, returns it as [RecoveryResult.undoable]. After
  /// an interrupted one, moves any file still at a temporary name back to its
  /// original name (unless something else has taken that name), and returns
  /// the files that already got their new name as undoable; the record then
  /// keeps only those. Throws [FileSystemException] if the record can't be
  /// read or rewritten.
  Future<RecoveryResult> recover() async {
    if (!await file.exists()) return const RecoveryResult();

    final Object? data;
    try {
      data = jsonDecode(await file.readAsString());
    } on FormatException {
      // A record cut off mid-write: the running record is written before any
      // file moves, so nothing had moved yet.
      await clear();
      return const RecoveryResult();
    }

    final List<JournalMove> moves;
    try {
      moves = _parse(data);
    } on TypeError {
      // Not a record this app wrote; nothing can be recovered from it.
      await clear();
      return const RecoveryResult();
    }
    if (data is Map && data['state'] == 'done') {
      return RecoveryResult(undoable: {for (final m in moves) m.from: m.to});
    }

    final tempsDone = data is Map && data['tempsDone'] == true;
    final restored = <String>[];
    final stuck = <({String tempPath, String originalPath, String reason})>[];
    final undoable = <String, String>{};
    for (final m in moves) {
      final temp = m.temp;
      if (temp != null && await _exists(temp)) {
        // Put it back if its old name is free. If another file in the batch
        // already moved into that name (e.g. half of a swap), finish this
        // move instead: its new name is then free, and both can be undone.
        final String destination;
        if (!await _exists(m.from)) {
          destination = m.from;
        } else if (m.to.isNotEmpty && !await _exists(m.to)) {
          destination = m.to;
        } else {
          stuck.add((
            tempPath: temp,
            originalPath: m.from,
            reason: 'Other files now have its old and new names',
          ));
          continue;
        }
        try {
          await _move(temp, destination);
          if (destination == m.from) {
            restored.add(m.from);
          } else {
            undoable[m.from] = m.to;
          }
        } on FileSystemException catch (e) {
          stuck.add((
            tempPath: temp,
            originalPath: m.from,
            reason: e.osError?.message.trim() ?? e.message,
          ));
        }
      } else if (temp != null) {
        // Its temporary name is gone. Once every temporary move was done,
        // that means it moved on to its new name; before that, it never
        // left its old one. Its old name can't tell: another file in the
        // batch may have moved into it.
        if (tempsDone && m.to.isNotEmpty && await _exists(m.to)) {
          undoable[m.from] = m.to;
        }
      } else if (m.to.isNotEmpty &&
          !await _exists(m.from) &&
          await _exists(m.to)) {
        // It reached its new name before the stop. Nothing else in the batch
        // moves into its old name, so a missing old name means it moved.
        undoable[m.from] = m.to;
      }
    }

    await recordDone(undoable);
    return RecoveryResult(
      interrupted: true,
      restored: restored,
      stuck: stuck,
      undoable: undoable,
    );
  }

  /// Reads the moves from a record. Records from v0.7.5 are a plain map of
  /// temporary path to original path, with no new paths.
  static List<JournalMove> _parse(Object? data) {
    if (data is Map && data['moves'] is List) {
      return [
        for (final m in data['moves'] as List)
          (
            from: m['from'] as String,
            to: m['to'] as String? ?? '',
            temp: m['temp'] as String?,
          ),
      ];
    }
    if (data is Map) {
      return [
        for (final MapEntry(key: temp, value: from) in data.entries)
          (from: from as String, to: '', temp: temp as String),
      ];
    }
    return const [];
  }

  static Future<bool> _exists(String path) async =>
      await FileSystemEntity.type(path, followLinks: false) !=
      FileSystemEntityType.notFound;

  static Future<void> _move(String from, String to) async {
    if (await FileSystemEntity.isDirectory(from)) {
      await Directory(from).rename(to);
    } else {
      await File(from).rename(to);
    }
  }
}
