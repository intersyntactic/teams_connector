/// Writing a file that other programs read while it is replaced.
library;

import 'dart:io';

/// Replaces the file at [path] with [contents] in one step: written to a
/// file beside it, flushed to disk, then renamed over it. A reader sees the
/// old file or the new one, never part of either. On failure the old file
/// is untouched and the half-written one is removed.
///
/// The file is made owner-writable and group-readable before the rename,
/// with [makeOwnerWritableGroupReadable], so its mode never depends on the
/// writer's umask.
///
/// A writer killed before its rename leaves its file beside, so any left
/// by an earlier writer are removed first. If one was still writing, its
/// rename then fails and the target keeps whichever whole file it had.
void replaceFileWhole(
  String path,
  String contents, {
  void Function(String path) makeOwnerWritableGroupReadable =
      chmodOwnerWritableGroupReadable,
}) {
  final target = File(path);
  final name = target.uri.pathSegments.last;
  final leftBehind = RegExp('^${RegExp.escape(name)}\\.writing-\\d+\$');
  for (final entry in target.parent.listSync(followLinks: false)) {
    if (entry is File && leftBehind.hasMatch(entry.uri.pathSegments.last)) {
      try {
        entry.deleteSync();
      } on FileSystemException {
        // Gone already, or not ours to remove: either way not this write's.
      }
    }
  }
  final beside = File('$path.writing-$pid');
  try {
    beside.writeAsStringSync(contents, flush: true);
    makeOwnerWritableGroupReadable(beside.path);
    beside.renameSync(path);
  } on FileSystemException {
    if (beside.existsSync()) beside.deleteSync();
    rethrow;
  }
}

/// Sets the file at [path] to mode 0640 with `chmod`, since `dart:io` can't
/// set a mode. Throws a [FileSystemException] when `chmod` fails.
void chmodOwnerWritableGroupReadable(String path) {
  final result = Process.runSync('/bin/chmod', ['0640', path]);
  if (result.exitCode != 0) {
    throw FileSystemException('chmod 0640 failed: ${result.stderr}', path);
  }
}
