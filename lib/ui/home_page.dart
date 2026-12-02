import 'dart:developer';
import 'dart:io';

import 'package:bulk_renamer/services/file_list.dart';
import 'package:bulk_renamer/services/file_renaming.dart';
import 'package:bulk_renamer/services/rename_journal.dart';
import 'package:bulk_renamer/services/rule_persistence.dart';
import 'package:bulk_renamer/services/update_checker.dart';
import 'package:bulk_renamer/ui/file_handler.dart';
import 'package:bulk_renamer/ui/renaming_rules.dart';
import 'package:bulk_renamer/models/rule.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class MyHomePage extends StatefulWidget {
  const MyHomePage({super.key, required this.title});

  final String title;

  @override
  State<MyHomePage> createState() => _MyHomePageState();
}

class _MyHomePageState extends State<MyHomePage> {
  double _splitRatio = 0.45;
  final List<Rule> _rules = [];
  final List<DropItem> _files = [];
  bool _renaming = false;

  /// What the last rename did (old path to new path), so it can be undone.
  /// Kept in memory only.
  Map<String, String>? _lastRename;

  /// The preview of what renaming would do. Recalculated only when files or
  /// rules change, not on every rebuild (e.g. while dragging the splitter).
  RenamePlan _plan = const RenamePlan([], caseInsensitive: false);

  /// Applies [change] to the files or rules and refreshes the preview.
  void _update([VoidCallback? change]) {
    setState(() {
      change?.call();
      _plan = FileRenamingService.plan(
        _files.map((f) => f.path).toList(),
        _rules,
      );
    });
  }

  /// Records temporary names during a rename, for crash recovery. Null if
  /// it couldn't be opened, in which case renames run without it.
  RenameJournal? _journal;

  /// True when the rules file couldn't be read and couldn't be backed up, so
  /// saving would destroy the only copy of the unreadable rules.
  bool _rulesFileAtRisk = false;

  @override
  void initState() {
    super.initState();
    _startUp();
  }

  Future<void> _startUp() async {
    await _recoverInterruptedRename();
    await _loadRules();
  }

  /// Reads the rename record: makes the last rename undoable again, and
  /// after a rename that was interrupted (e.g. by a crash) reports what was
  /// put back and offers to undo the files that were already renamed.
  Future<void> _recoverInterruptedRename() async {
    final RecoveryResult result;
    try {
      _journal = await RenameJournal.open();
      result = await _journal!.recover();
    } on Exception catch (e, s) {
      log(
        'Rename recovery failed',
        name: 'MyHomePage',
        error: e,
        stackTrace: s,
      );
      return;
    }
    if (!mounted) return;
    setState(() {
      _lastRename = result.undoable.isEmpty ? null : result.undoable;
    });
    if (!result.interrupted) return;

    final renamed = result.undoable.length;
    final undo = await _showFailures(
      result.stuck.isEmpty
          ? "The last rename was interrupted"
          : "An interrupted rename left files behind",
      [
        for (final path in result.restored)
          RenameFailure(path, "Moved back to its original name"),
        for (final stuck in result.stuck)
          RenameFailure(
            stuck.tempPath,
            "Couldn't move back to \"${stuck.originalPath}\": "
            "${stuck.reason}. Rename it by hand.",
          ),
      ],
      footer: renamed == 0
          ? "The app stopped before the rename finished. No file had its "
                "new name yet, so nothing else needs undoing."
          : "The app stopped before the rename finished. $renamed file(s) "
                "already have their new name. Undo puts them back, or keep "
                "them and undo later from the menu.",
      confirmLabel: renamed == 0 ? null : "Undo $renamed file(s)",
    );
    if (undo) await _undoRename();
  }

  Future<void> _loadRules() async {
    final result = await RulePersistence.load();
    final rulesPath = await RulePersistence.currentPath();
    if (!mounted) return;
    _rulesFileAtRisk = result.hasProblems && result.backupPath == null;
    _update(
      () => _rules
        ..clear()
        ..addAll(result.rules),
    );

    if (!result.hasProblems) return;
    final what = result.unreadable
        ? "Your saved rules couldn't be read."
        : "${result.skipped} saved rule(s) couldn't be read and were left out.";
    final backup = result.backupPath != null
        ? "The original file was backed up to:\n${result.backupPath}"
        : "The original file could not be backed up. You'll be asked "
              "before it is overwritten, so you can copy it somewhere safe "
              "first:\n$rulesPath";
    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Problem loading saved rules"),
        content: SelectableText("$what\n\n$backup"),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text("OK"),
          ),
        ],
      ),
    );
  }

  Future<void> _saveRules() async {
    if (_rulesFileAtRisk && !await _confirmOverwriteRulesFile()) return;
    final saved = await RulePersistence.save(_rules);
    if (!saved && mounted) {
      _showMessage(
        "Couldn't save rules. Check the rules file location in Settings.",
      );
    }
  }

  /// Asks before replacing a rules file that couldn't be read or backed up.
  Future<bool> _confirmOverwriteRulesFile() async {
    final path = await RulePersistence.currentPath();
    if (!mounted) return false;
    final overwrite = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Overwrite unreadable rules file?"),
        content: SelectableText(
          "Your saved rules file couldn't be read or backed up. Saving now "
          "will replace it, and any rules in it will be lost.\n\n"
          "To keep it, copy it somewhere safe first:\n$path",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text("Don't save"),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text("Overwrite"),
          ),
        ],
      ),
    );
    if (overwrite == true) {
      _rulesFileAtRisk = false;
      return true;
    }
    if (mounted) {
      _showMessage("Rules not saved. They'll be lost when you close the app.");
    }
    return false;
  }

  void _onRulesChanged() {
    _update();
    _saveRules();
  }

  Future<void> _clearSavedRules() async {
    if (_rules.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Clear saved rules?"),
        content: Text(
          "Remove all ${_rules.length} rule(s)? This can't be undone.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text("Cancel"),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text("Clear"),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _update(_rules.clear);
    await _saveRules();
  }

  Future<void> _showSettings() async {
    final currentPath = await RulePersistence.currentPath();

    if (!mounted) return;
    final pathController = TextEditingController(text: currentPath);

    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Settings"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "Rules file location",
              style: TextStyle(fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: pathController,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      isDense: true,
                      labelText: "Path",
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  onPressed: () async {
                    // A file URI on desktop platforms.
                    final picked = await FilePicker.pickDirectory();
                    final dir = picked?.toFilePath();
                    if (dir != null) {
                      pathController.text =
                          '$dir${Platform.pathSeparator}settings.json';
                    }
                  },
                  icon: const Icon(Icons.folder_open, size: 18),
                  label: const Text("Browse"),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text("Cancel"),
          ),
          FilledButton(
            onPressed: () async {
              final newPath = pathController.text.trim();
              if (newPath.isEmpty) return;
              final bool usedExisting;
              try {
                usedExisting = await RulePersistence.setPath(newPath);
              } on FileSystemException catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        "Couldn't move rules there: ${e.osError?.message ?? e.message}",
                      ),
                    ),
                  );
                }
                return;
              }
              if (context.mounted) Navigator.of(context).pop();
              if (usedExisting) {
                _showMessage("Loaded the rules file found at the new location");
                await _loadRules();
              }
            },
            child: const Text("Save"),
          ),
        ],
      ),
    );
    pathController.dispose();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _renameFiles() async {
    if (_renaming) return;
    if (_files.isEmpty || _rules.isEmpty) {
      _showMessage("Add files and rules before renaming");
      return;
    }

    final plan = FileRenamingService.plan(
      _files.map((f) => f.path).toList(),
      _rules,
    );
    if (plan.hasProblems) {
      _showMessage(
        "${plan.problems.length} file(s) can't be renamed. "
        "Hover the marked names in the preview for details.",
      );
      return;
    }
    final count = plan.changes.length;
    if (count == 0) {
      _showMessage("The rules don't change any file names");
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Rename files?"),
        content: Text(
          "Rename $count file(s) as shown in the preview? "
          "You can undo this until you rename again or close the app.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text("Cancel"),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text("Rename"),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _renaming = true);
    final RenameResult result;
    try {
      result = await FileRenamingService.execute(plan, journal: _journal);
    } finally {
      if (mounted) setState(() => _renaming = false);
    }
    if (!mounted) return;

    // Keep only the files that failed, so they can be fixed and retried.
    final failedPaths = result.failures.map((f) => f.path).toSet();
    _update(() {
      _files.removeWhere((f) => !failedPaths.contains(f.path));
      _lastRename = result.moves.isEmpty ? null : result.moves;
    });

    if (result.failures.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Renamed ${result.renamed} file(s)"),
          action: SnackBarAction(label: "Undo", onPressed: _undoRename),
        ),
      );
      return;
    }
    await _showFailures(
      "Renamed ${result.renamed} file(s), ${result.failed} failed",
      result.failures,
    );
  }

  /// Puts the files from the last rename back to their old names.
  Future<void> _undoRename() async {
    final moves = _lastRename;
    if (moves == null || _renaming) return;

    final plan = FileRenamingService.planUndo(moves);
    if (plan.hasProblems) {
      await _showFailures(
        "Can't undo the last rename",
        [
          for (final e in plan.problems)
            RenameFailure(
              e.oldPath,
              "Can't go back to \"${e.newName}\": "
              "${e.problem}",
            ),
        ],
        footer: "Nothing was changed. Resolve these and try again.",
      );
      return;
    }

    setState(() => _renaming = true);
    final RenameResult result;
    try {
      result = await FileRenamingService.execute(plan, journal: _journal);
    } finally {
      if (mounted) setState(() => _renaming = false);
    }
    if (!mounted) return;

    // Restored files go back in the list so the rules can be adjusted and
    // run again. Files that couldn't be restored stay undoable.
    _update(() {
      addNewFiles(_files, [
        for (final path in result.moves.values) DropItemFile(path),
      ]);
      final remaining = {
        for (final MapEntry(key: oldPath, value: newPath) in moves.entries)
          if (!result.moves.containsKey(newPath)) oldPath: newPath,
      };
      _lastRename = remaining.isEmpty ? null : remaining;
    });
    // The record now describes the undo itself; point it back at what can
    // still be undone, so that survives a restart too.
    await _saveUndoRecord(_lastRename ?? const {});

    if (result.failures.isEmpty) {
      _showMessage("Restored ${result.renamed} file(s) to their old names");
      return;
    }
    await _showFailures(
      "Restored ${result.renamed} file(s), ${result.failed} failed",
      result.failures,
    );
  }

  /// Saves what can still be undone to the rename record.
  Future<void> _saveUndoRecord(Map<String, String> moves) async {
    final journal = _journal;
    if (journal == null) return;
    try {
      // A record of a rename that never finished must stay, so the next
      // start can still move its stranded files back.
      if (await journal.isRunning()) return;
      await journal.recordDone(moves);
    } on FileSystemException catch (e, s) {
      log(
        'Could not save the undo record',
        name: 'MyHomePage',
        error: e,
        stackTrace: s,
      );
    }
  }

  /// Lists files with a message each. With [confirmLabel], the dialog also
  /// offers that action and returns whether it was chosen.
  Future<bool> _showFailures(
    String title,
    List<RenameFailure> failures, {
    String? footer,
    String? confirmLabel,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 500,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final failure in failures)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.error_outline),
                  title: Text(failure.path),
                  subtitle: Text(failure.message),
                ),
              if (footer != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(footer),
                ),
            ],
          ),
        ),
        actions: [
          if (confirmLabel != null) ...[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text("Keep"),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(confirmLabel),
            ),
          ] else
            FilledButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text("OK"),
            ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _checkForUpdates() async {
    final UpdateInfo? found;
    try {
      found = await UpdateChecker.check();
    } on UpdateCheckException catch (e) {
      if (mounted) _showMessage("Couldn't check for updates. $e");
      return;
    }
    if (!mounted) return;

    if (found == null) {
      _showMessage("You're up to date");
      return;
    }
    final update = found;

    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text("Update v${update.latestVersion} Available"),
        content: SingleChildScrollView(
          child: Text(
            update.releaseNotes.isEmpty
                ? "A new version is available."
                : update.releaseNotes,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text("Later"),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.of(context).pop();
              await launchUrl(
                Uri.parse(update.downloadUrl),
                mode: LaunchMode.externalApplication,
              );
            },
            child: const Text("Download"),
          ),
        ],
      ),
    );
  }

  static const _splitterHeight = 22.0;

  Widget _splitter(double available) {
    final colors = Theme.of(context).colorScheme;
    return GestureDetector(
      onVerticalDragUpdate: (details) {
        if (available <= 0) return;
        setState(() {
          _splitRatio = (_splitRatio + details.delta.dy / available).clamp(
            0.15,
            0.85,
          );
        });
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeUpDown,
        child: SizedBox(
          height: _splitterHeight,
          child: Center(
            child: Container(
              height: 6,
              decoration: BoxDecoration(
                color: colors.outlineVariant,
                borderRadius: BorderRadius.circular(3),
              ),
              child: Center(
                child: Container(
                  width: 40,
                  height: 2,
                  decoration: BoxDecoration(
                    color: colors.outline,
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        title: Text(widget.title),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            onSelected: (v) => switch (v) {
              'undo' => _undoRename(),
              'updates' => _checkForUpdates(),
              'clear' => _clearSavedRules(),
              'settings' => _showSettings(),
              _ => null,
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'undo',
                enabled: _lastRename != null && !_renaming,
                child: Row(
                  children: [
                    const Icon(Icons.undo, size: 20),
                    const SizedBox(width: 12),
                    const Text("Undo Last Rename"),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              PopupMenuItem(
                value: 'updates',
                child: Row(
                  children: [
                    const Icon(Icons.update, size: 20),
                    const SizedBox(width: 12),
                    const Text("Check for Updates"),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'clear',
                child: Row(
                  children: [
                    const Icon(Icons.delete_sweep, size: 20),
                    const SizedBox(width: 12),
                    const Text("Clear Saved Rules"),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              PopupMenuItem(
                value: 'settings',
                child: Row(
                  children: [
                    const Icon(Icons.settings, size: 20),
                    const SizedBox(width: 12),
                    const Text("Settings"),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          children: [
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                onPressed: _files.isNotEmpty && _rules.isNotEmpty && !_renaming
                    ? _renameFiles
                    : null,
                icon: const Icon(Icons.edit, size: 20),
                label: const Text("Rename File(s)"),
              ),
            ),
            const SizedBox(height: 4),
            // The rules and files panels share whatever height is left,
            // split by the draggable divider.
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final available = (constraints.maxHeight - _splitterHeight)
                      .clamp(0.0, double.infinity);
                  return Column(
                    children: [
                      SizedBox(
                        height: available * _splitRatio,
                        child: RenamingRules(
                          rules: _rules,
                          onChanged: _onRulesChanged,
                        ),
                      ),
                      _splitter(available),
                      Expanded(
                        child: FileHandler(
                          plan: _plan,
                          files: _files,
                          onChanged: _update,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
