import 'dart:convert';
import 'dart:io';

/// Writes [json] to [file] atomically: into a `.tmp` beside it (flushed),
/// then renamed over it, so a crash leaves the old file or the new one.
Future<void> writeJsonAtomic(File file, Object? json) async {
  final tmp = File('${file.path}.tmp');
  await tmp.writeAsString(jsonEncode(json), flush: true);
  await tmp.rename(file.path);
}

/// Deletes the file at [path], if there is one.
Future<void> deleteIfExists(String? path) async {
  if (path == null) return;
  final file = File(path);
  if (await file.exists()) await file.delete();
}
