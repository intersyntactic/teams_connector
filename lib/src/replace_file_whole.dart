/// Writing a file that other programs read while it is replaced.
library;

import 'dart:io';

/// Replaces the file at [path] with [contents] in one step: written to a
/// file beside it, flushed to disk, then renamed over it. A reader sees the
/// old file or the new one, never part of either. On failure the old file
/// is untouched and the half-written one is removed.
void replaceFileWhole(String path, String contents) {
  final beside = File('$path.writing-$pid');
  try {
    beside.writeAsStringSync(contents, flush: true);
    beside.renameSync(path);
  } on FileSystemException {
    if (beside.existsSync()) beside.deleteSync();
    rethrow;
  }
}
