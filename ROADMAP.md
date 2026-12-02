# Roadmap

Known issues and planned work for Bulk Renamer. Tick items off as they land,
and add new ones under the right priority.

Last reviewed: 2026-12-02 (v0.7.6).

## Release and distribution

- [x] **Release v0.7.6 with working Linux and macOS downloads.**
  The v0.7.5 Linux and macOS zips had lost their file permissions. v0.7.6
  zips on each build runner, so the apps start again.
- [x] **Sign the Windows installer with the project's own certificate.**
  Releases are signed with the self-signed certificate in the
  `MSIX_CERTIFICATE` secrets; see [docs/RELEASING.md](docs/RELEASING.md).
  The first release signed with it changes the publisher, so its notes must
  tell users to uninstall the old version first.
- [ ] **Use a certificate Windows trusts out of the box.**
  The certificate is self-signed, so users must trust it before the installer
  will install. A code-signing provider or Azure Trusted Signing would remove
  that step, at a cost.
- [x] **Release a portable Windows version.**
  Each release includes `BulkRenamer-Windows-Portable.zip`: the built app
  without the installer, which runs without installing or trusting a
  certificate.
- [ ] **Keep settings next to the app in the portable version.**
  The portable version still saves its rules file to the user's Documents
  folder (and other data to the usual app data folders), so it leaves files
  behind on each PC it runs on.
- [x] **Shrink the macOS download.**
  Only `bulk_renamer.app` is zipped now, not the whole Release folder
  (~210 MB with debug symbols).
- [x] **Add release notes.**
  An annotated tag's message becomes the release notes, followed by GitHub's
  generated changes. v0.7.5's notes were written by hand.
- [x] **Delete tags that never produced a release.**
  v0.7.0–v0.7.4 were removed; the tags now match the releases.

## Reliability

- [x] **Undo after an app restart.**
  The rename journal keeps the last finished rename, so Undo Last Rename
  still works after the app is closed and reopened.
- [x] **Recover a batch interrupted mid-way, not just stranded files.**
  The journal records the whole batch before anything moves. After a crash,
  the next start moves stranded files back and offers to undo the files
  that already got their new name (or keep them and undo later).
- [x] **Show progress for large folder drops.**
  A "Finding files…" dialog with a live count and Cancel appears when a
  drop takes longer than a moment. Cancelling adds nothing. There's still
  no upper limit on how many files can be added.

## User interface

- [ ] **Fix rule form rows that overflow at larger text sizes.**
  Rows in the Insert and Clean Up forms overflow by about 40–60 px under the
  wide test font. They fit with normal fonts at normal size, but may
  overflow with a large system text scale. Let them wrap, and remove the
  text-scale workaround in `test/add_rule_dialog_test.dart`.
- [ ] **Count positions in user-perceived characters.**
  Positions in Delete, Insert and Serialize now count Unicode code points,
  so emoji aren't split. Characters built from several code points, such as
  some accented letters, flags and family emoji, still count as more than
  one.

## Testing

- [ ] **Add integration tests for the main flow.** *(Next session.)*
  Drag-and-drop, the file picker and a full rename are only tested in
  pieces. An `integration_test` run on Windows would cover them end to end.

## Maintenance

- [x] **Update dependencies.**
  `file_picker` 13 (the settings folder picker now uses `pickDirectory()`),
  `desktop_drop` 0.8.4 and patch updates to the rest.
- [ ] **Update `desktop_drop` to 0.9.** *(Blocked.)*
  0.9 needs `cross_file` 0.4, but every `file_picker` release (13.4.1 and
  older) still needs `cross_file` 0.3, so the two can't be installed
  together. Wait for a `file_picker` release on `cross_file` 0.4. The
  update is a migration: `onDragDone` becomes `onDrop`, dropped items are
  typed (files, folders, text, URLs), `DropItem` is no longer a file and
  `DropItemFile` is gone, and only items with a `localPath` are real files
  on disk. Plan: keep the file list as plain paths instead of `DropItem`s,
  and skip dropped items that have no `localPath`.
- [x] **Bring AGENTS.md up to date.**
- [x] **Stop tracking `.serena/`.** It's local tool configuration; it's now
  in `.gitignore`.
- [x] **Trim the remaining template comments in `pubspec.yaml`.**

## Parked

- **Manually test the latest features on Linux and macOS.** No access to
  either platform at the moment. Folder drops, undo, crash recovery and the
  rules-file overwrite warning are covered by automated tests, and the
  Linux and macOS builds pass CI, but neither app has been run.

## Not planned

- **Sign and notarise the macOS app.** It needs a Mac and an Apple developer
  account, so the macOS build stays unsigned and macOS warns when it's first
  opened.
