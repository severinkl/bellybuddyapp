import 'dart:io';
import 'dart:typed_data';

import '../../models/diary_entry.dart';
import '../../repositories/entry_repository.dart';
import '../../utils/coalesced_runner.dart';
import '../../utils/logger.dart';
import 'entry_writer.dart';
import 'outbox.dart';
import 'outbox_item.dart';

/// Sends the signed-in user's outbox to the server, in queue order.
///
/// Per item: its photo is uploaded first and the path kept in the item
/// (the photo file dropped), then the row is inserted, changed or deleted,
/// then the item is removed. A replayed insert overwrites a row with its
/// id (an earlier try may have arrived before edits coalesced into it). A
/// network failure ends the run there (the item stays, nothing counted);
/// any other error counts an attempt on the item and the run goes on with
/// the next. Items keep being retried; after
/// [warnAfterAttempts] failed attempts that is logged once (type, kind of
/// write and the count, never content).
///
/// Single flight: a [flush] while one runs joins it and asks for exactly
/// one more pass afterwards (it may bring an item the running pass did not
/// see); it completes when that pass is done ([CoalescedRunner], keyed by
/// the user). Only the outbox of the user signed in is read, and a pass
/// stops as soon as another user is signed in.
class OutboxRunner {
  static const _log = AppLogger('OutboxRunner');
  static const warnAfterAttempts = 5;

  OutboxRunner({
    required EntryRepository repo,
    required PhotoUpload upload,
    required Future<Outbox?> Function() outbox,
    required String? Function() currentUserId,
    required Future<void> Function() onChanged,
    required void Function(List<OutboxItem> sent) onSent,
    Duration uploadTimeout = photoUploadTimeout,
  }) : _uploadTimeout = uploadTimeout,
       _repo = repo,
       _upload = upload,
       _outbox = outbox,
       _currentUserId = currentUserId,
       _onChanged = onChanged,
       _onSent = onSent;

  final EntryRepository _repo;
  final PhotoUpload _upload;
  final Duration _uploadTimeout;
  final Future<Outbox?> Function() _outbox;
  final String? Function() _currentUserId;

  /// After a pass that changed the outbox ([Outbox.revision]).
  final Future<void> Function() _onChanged;

  /// After a pass that sent something, with the items it sent; before
  /// [_onChanged], so what shows the queued entries holds them as sent
  /// before they leave the queue.
  final void Function(List<OutboxItem> sent) _onSent;

  final _runs = CoalescedRunner();

  Future<void> flush() async {
    final outbox = await _outbox();
    if (outbox == null) return;
    await _runs.run(() => _pass(outbox), key: outbox.userId);
  }

  Future<void> _pass(Outbox outbox) async {
    final revision = outbox.revision;
    final sent = <OutboxItem>[];
    try {
      for (final queued in await outbox.items()) {
        if (_currentUserId() != outbox.userId) break;
        outbox.beginSend(queued.id);
        // Read again once marked: a write coalesced since the list was read
        // is in it, and every later one knows the item is on its way.
        final item = await outbox.item(queued.id);
        if (item == null) {
          outbox.endSend(queued.id);
          continue;
        }
        try {
          final done = await _send(outbox, item);
          if (done != null) sent.add(done);
        } catch (e) {
          if (isNetworkFailure(e)) {
            _log.debug('offline, stopped');
            break;
          }
          await _failed(outbox, item, e);
        } finally {
          outbox.endSend(item.id);
        }
      }
    } finally {
      try {
        if (sent.isNotEmpty) {
          _log.debug('sent ${_counts(sent)}');
          _onSent(sent);
        }
      } finally {
        if (outbox.revision != revision) await _onChanged();
      }
    }
  }

  /// Sends [item]; returns it as sent, or null when its photo changed or
  /// it went meanwhile (left for the pass the change asked for), or another
  /// user signed in while its photo uploaded (left queued).
  Future<OutboxItem?> _send(Outbox outbox, OutboxItem item) async {
    var current = item;
    final photoPath = item.photoPath;
    if (photoPath != null) {
      final Uint8List bytes;
      try {
        bytes = await File(photoPath).readAsBytes();
      } on FileSystemException {
        // Replaced or deleted meanwhile; otherwise the photo is lost.
        if ((await outbox.item(item.id))?.photoPath != photoPath) return null;
        rethrow;
      }
      final url = await _upload(
        outbox.userId,
        bytes,
        item.uploadExt,
      ).timeout(_uploadTimeout);
      final updated = await outbox.setImageUrl(
        item.id,
        url,
        uploadedPath: photoPath,
      );
      if (updated == null) return null;
      current = updated;
      // Another user signed in while it uploaded: the row waits for its own
      // user, and the pass stops at its next item.
      if (_currentUserId() != outbox.userId) return null;
    }
    try {
      await EntryWriter.send(
        _repo,
        outbox.userId,
        current.type,
        current.op,
        current.id,
        current.row,
        replay: true,
      );
    } catch (e) {
      // The row may have arrived, only its answer lost.
      if (isNetworkFailure(e)) {
        await outbox.markTried(current.id);
      }
      rethrow;
    }
    await outbox.markSent(current);
    return current;
  }

  Future<void> _failed(Outbox outbox, OutboxItem item, Object error) async {
    await outbox.bumpAttempts(item.id);
    final attempts = item.attempts + 1;
    if (attempts == warnAfterAttempts) {
      _log.warn(
        '${item.type.name} ${item.op.name} failed $attempts attempts '
        '(${error.runtimeType})',
      );
    }
  }

  static String _counts(List<OutboxItem> items) {
    final counts = <DiaryEntryType, int>{};
    for (final i in items) {
      counts[i.type] = (counts[i.type] ?? 0) + 1;
    }
    return counts.entries.map((e) => '${e.key.name}: ${e.value}').join(', ');
  }
}
