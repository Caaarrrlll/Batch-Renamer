import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bulk_renamer/models/rule.dart';
import 'package:bulk_renamer/services/file_renaming.dart';
import 'package:bulk_renamer/services/rename_journal.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late RenameJournal journal;
  final sep = Platform.pathSeparator;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('bulk_renamer_journal');
    journal = RenameJournal(File('${dir.path}${sep}journal.json'));
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  String path(String name) => '${dir.path}$sep$name';

  String create(String name, [String? content]) =>
      (File(path(name))..writeAsStringSync(content ?? name)).path;

  String read(String name) => File(path(name)).readAsStringSync();

  List<String> names() =>
      dir
          .listSync()
          .map((e) => e.path.split(sep).last)
          .where((n) => n != 'journal.json')
          .toList()
        ..sort();

  // Swapping a.txt and b.txt needs temporary names.
  const swap = [
    FindReplaceRule(find: 'a', replace: 'x'),
    FindReplaceRule(find: 'b', replace: 'a'),
    FindReplaceRule(find: 'x', replace: 'b'),
  ];

  group('recover', () {
    test('does nothing without a record', () async {
      final result = await journal.recover();

      expect(result.interrupted, isFalse);
      expect(result.undoable, isEmpty);
    });

    test('offers to undo the last finished rename', () async {
      await journal.recordDone({path('a.txt'): path('x_a.txt')});

      final result = await journal.recover();

      expect(result.interrupted, isFalse);
      expect(result.undoable, {path('a.txt'): path('x_a.txt')});
      // Kept, so it can still be undone after the next restart.
      expect(journal.file.existsSync(), isTrue);
    });

    test('sorts out a rename interrupted part-way', () async {
      // a.txt was moved to a temporary name, b.txt got its new name, and
      // c.txt hadn't been touched when the app stopped.
      final temp = create('a.txt.bulk-renamer-1-0.tmp', 'original a');
      create('new_b.txt', 'original b');
      create('c.txt');
      await journal.recordRunning([
        (from: path('a.txt'), to: path('b.txt'), temp: temp),
        (from: path('b.txt'), to: path('new_b.txt'), temp: null),
        (from: path('c.txt'), to: path('new_c.txt'), temp: null),
      ]);

      final result = await journal.recover();

      expect(result.interrupted, isTrue);
      expect(result.restored, [path('a.txt')]);
      expect(result.stuck, isEmpty);
      expect(result.undoable, {path('b.txt'): path('new_b.txt')});
      expect(names(), ['a.txt', 'c.txt', 'new_b.txt']);
      expect(read('a.txt'), 'original a');
    });

    test('keeps only the undoable part after an interruption', () async {
      create('new_b.txt');
      await journal.recordRunning([
        (from: path('b.txt'), to: path('new_b.txt'), temp: null),
      ]);

      await journal.recover();
      final again = await journal.recover();

      expect(again.interrupted, isFalse);
      expect(again.undoable, {path('b.txt'): path('new_b.txt')});
    });

    test('finishes the move when its old name has been taken', () async {
      final temp = create('a.txt.bulk-renamer-1-0.tmp', 'original a');
      create('a.txt', 'newer file');
      await journal.recordRunning([
        (from: path('a.txt'), to: path('b.txt'), temp: temp),
      ]);

      final result = await journal.recover();

      expect(result.stuck, isEmpty);
      expect(result.undoable, {path('a.txt'): path('b.txt')});
      expect(read('a.txt'), 'newer file');
      expect(read('b.txt'), 'original a');
    });

    test('never overwrites files that took both names', () async {
      final temp = create('a.txt.bulk-renamer-1-0.tmp', 'original a');
      create('a.txt', 'newer file');
      create('b.txt', 'another file');
      await journal.recordRunning([
        (from: path('a.txt'), to: path('b.txt'), temp: temp),
      ]);

      final result = await journal.recover();

      expect(result.stuck.single.tempPath, temp);
      expect(read('a.txt'), 'newer file');
      expect(read('b.txt'), 'another file');
      expect(File(temp).readAsStringSync(), 'original a');
    });

    test('recovers records written by v0.7.5', () async {
      final temp = create('a.txt.bulk-renamer-1-0.tmp', 'original a');
      journal.file.writeAsStringSync(jsonEncode({temp: path('a.txt')}));

      final result = await journal.recover();

      expect(result.restored, [path('a.txt')]);
      expect(read('a.txt'), 'original a');
    });

    test('treats a half-written record as nothing to recover', () async {
      journal.file.writeAsStringSync('{"state": "runn');

      final result = await journal.recover();

      expect(result.interrupted, isFalse);
      expect(journal.file.existsSync(), isFalse);
    });

    test('ignores a record in an unknown shape', () async {
      journal.file.writeAsStringSync('{"moves": [{"from": 1}]}');

      final result = await journal.recover();

      expect(result.interrupted, isFalse);
      expect(journal.file.existsSync(), isFalse);
    });
  });

  test('recovers from the app being killed at any point of a rename', () async {
    // a.txt and b.txt swap names (via temporary names) and c.txt becomes
    // z.txt. Each round freezes the rename before one more file move, as if
    // the app were killed there, then restarts: recovery, then undo.
    final newName = {'a.txt': 'b.txt', 'b.txt': 'a.txt', 'c.txt': 'z.txt'};
    final rules = [...swap, const FindReplaceRule(find: 'c', replace: 'z')];
    var stops = 0;

    addTearDown(() => FileRenamingService.beforeEachMove = null);
    for (var stopAt = 0; ; stopAt++) {
      for (final f in dir.listSync()) {
        f.deleteSync();
      }
      final paths = [for (final name in newName.keys) create(name)];
      final plan = FileRenamingService.plan(paths, rules);
      expect(plan.hasProblems, isFalse);

      var moves = 0;
      final frozen = Completer<bool>();
      FileRenamingService.beforeEachMove = () {
        if (moves++ != stopAt) return Future.value();
        frozen.complete(true);
        return Completer<void>().future; // Never resumes: the app is gone.
      };
      final finished = FileRenamingService.execute(plan, journal: journal);
      unawaited(finished.then((_) => frozen.complete(false)));
      if (!await frozen.future) break; // Ran to the end: every point tested.
      FileRenamingService.beforeEachMove = null;
      stops++;

      // Restart: a new journal on the same file, as at app start.
      final result = await RenameJournal(journal.file).recover();

      final now = {
        for (final f in dir.listSync().whereType<File>())
          if (f.path != journal.file.path)
            f.path.split(sep).last: f.readAsStringSync(),
      };
      final reason = 'killed before move ${stopAt + 1}';
      expect(result.stuck, isEmpty, reason: reason);
      expect(now.values.toList()..sort(), newName.keys, reason: reason);
      for (final MapEntry(key: name, value: original) in now.entries) {
        // Every file is at its old name or its new one, never lost.
        expect([original, newName[original]], contains(name), reason: reason);
        if (name != original) {
          expect(result.undoable[path(original)], path(name), reason: reason);
        }
      }

      // Undo whatever was renamed: everything is back where it started.
      final undo = await FileRenamingService.execute(
        FileRenamingService.planUndo(result.undoable),
      );
      expect(undo.failures, isEmpty, reason: reason);
      for (final name in newName.keys) {
        expect(read(name), name, reason: reason);
      }
    }
    // 2 moves to temporary names, then 3 moves to new names.
    expect(stops, 5);
  });

  group('record', () {
    test('an empty finished rename clears the record', () async {
      await journal.recordDone({path('a.txt'): path('b.txt')});
      await journal.recordDone({});

      expect(journal.file.existsSync(), isFalse);
    });

    test('knows when a rename is still running', () async {
      expect(await journal.isRunning(), isFalse);
      await journal.recordRunning([
        (from: path('a.txt'), to: path('b.txt'), temp: null),
      ]);
      expect(await journal.isRunning(), isTrue);
      await journal.recordDone({path('a.txt'): path('b.txt')});
      expect(await journal.isRunning(), isFalse);
    });
  });

  group('rename with a journal', () {
    test('keeps a finished rename for undo after a restart', () async {
      final a = create('a.txt');
      final result = await FileRenamingService.execute(
        FileRenamingService.plan([a], [const InsertRule(insertText: 'x_')]),
        journal: journal,
      );

      // A new journal on the same file, as after a restart.
      final afterRestart = RenameJournal(journal.file);
      final recovered = await afterRestart.recover();
      expect(recovered.undoable, result.moves);

      await FileRenamingService.execute(
        FileRenamingService.planUndo(recovered.undoable),
      );
      expect(names(), ['a.txt']);
    });

    test('records swaps that needed temporary names', () async {
      final a = create('a.txt');
      final b = create('b.txt');

      final result = await FileRenamingService.execute(
        FileRenamingService.plan([a, b], swap),
        journal: journal,
      );

      expect(result.failures, isEmpty);
      expect(read('a.txt'), 'b.txt');
      expect(await journal.isRunning(), isFalse);
      expect((await journal.recover()).undoable, result.moves);
    });

    test('does not start a swap if the record cannot be written', () async {
      final a = create('a.txt');
      final b = create('b.txt');
      final blocker = create('blocker');
      final unwritable = RenameJournal(File('$blocker${sep}journal.json'));

      final result = await FileRenamingService.execute(
        FileRenamingService.plan([a, b], swap),
        journal: unwritable,
      );

      expect(result.renamed, 0);
      expect(result.failures, hasLength(2));
      expect(read('a.txt'), 'a.txt');
      expect(read('b.txt'), 'b.txt');
    });

    test('renames without temporary names even if the record fails', () async {
      final a = create('a.txt');
      final blocker = create('blocker');
      final unwritable = RenameJournal(File('$blocker${sep}journal.json'));

      final result = await FileRenamingService.execute(
        FileRenamingService.plan([a], [const InsertRule(insertText: 'x_')]),
        journal: unwritable,
      );

      expect(result.renamed, 1);
      expect(names(), ['blocker', 'x_a.txt']);
    });
  });
}
