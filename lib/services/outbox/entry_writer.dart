import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthRetryableFetchException;

import '../../models/diary_entry.dart';
import '../../repositories/entry_repository.dart';
import 'outbox.dart';
import 'outbox_item.dart';

/// Whether a save reached the server or waits in the outbox.
enum WriteResult { sent, queued }

/// Uploads a meal photo for [userId]; returns its storage path.
typedef PhotoUpload =
    Future<String> Function(String userId, Uint8List bytes, String extension);

/// How long a photo upload may take before it counts as a network failure
/// (the storage client has no timeout of its own).
const photoUploadTimeout = Duration(seconds: 60);

/// Whether [error] means the server could not be reached (no answer), as
/// opposed to an answer saying no. The supabase packages let these through
/// unwrapped (checked: postgrest 2.9, storage_client 2.8; gotrue wraps its
/// own fetch failures, and a failed token refresh, as
/// [AuthRetryableFetchException]).
bool isNetworkFailure(Object error) =>
    error is SocketException ||
    error is ClientException ||
    error is TimeoutException ||
    error is AuthRetryableFetchException;

/// Whether a write that failed on the network with [error] may still have
/// reached the server. Only a failed host lookup (no network at all: the
/// http client fails on it before any request leaves) surely did not.
bool mayHaveArrived(Object error) =>
    !(error is SocketException &&
        error.message.startsWith('Failed host lookup'));

/// Every entry write (insert, edit, delete) of the signed-in user. It tries
/// the server first; when the server cannot be reached the write goes into
/// the [Outbox] and is sent later ([WriteResult.queued]). Any other error
/// is rethrown unchanged.
///
/// A write for an entry that still waits in the outbox goes there too
/// (coalesced with it) and asks for a flush: the server does not have that
/// row yet.
class EntryWriter {
  EntryWriter({
    required EntryRepository repo,
    required PhotoUpload upload,
    required String? userId,
    required Future<Outbox?> Function() outbox,
    required Future<bool> Function(String id) isQueued,
    required Future<void> Function() onQueued,
    required void Function() requestFlush,
    Duration uploadTimeout = photoUploadTimeout,
  }) : _uploadTimeout = uploadTimeout,
       _repo = repo,
       _upload = upload,
       _userId = userId,
       _outbox = outbox,
       _isQueued = isQueued,
       _onQueued = onQueued,
       _requestFlush = requestFlush;

  final EntryRepository _repo;
  final PhotoUpload _upload;
  final String? _userId;
  final Future<Outbox?> Function() _outbox;
  final Future<bool> Function(String id) _isQueued;
  final Future<void> Function() _onQueued;
  final void Function() _requestFlush;
  final Duration _uploadTimeout;

  /// Inserts [row] under its client `id`. A [photo] is uploaded first and
  /// its path set as `image_url`; [onUploaded] gets that path once the
  /// upload is done (not when the photo waits in the outbox).
  Future<WriteResult> upsert(
    DiaryEntryType type,
    Map<String, dynamic> row, {
    Uint8List? photo,
    String? photoExt,
    void Function(String url)? onUploaded,
  }) => _write(
    type,
    OutboxOp.upsert,
    row['id'] as String,
    row,
    photo: photo,
    photoExt: photoExt,
    onUploaded: onUploaded,
  );

  /// Changes the fields in [row] of entry [id]; a [photo] and [onUploaded]
  /// as in [upsert].
  Future<WriteResult> update(
    DiaryEntryType type,
    String id,
    Map<String, dynamic> row, {
    Uint8List? photo,
    String? photoExt,
    void Function(String url)? onUploaded,
  }) => _write(
    type,
    OutboxOp.update,
    id,
    row,
    photo: photo,
    photoExt: photoExt,
    onUploaded: onUploaded,
  );

  Future<WriteResult> delete(DiaryEntryType type, String id) =>
      _write(type, OutboxOp.delete, id, const {});

  Future<WriteResult> _write(
    DiaryEntryType type,
    OutboxOp op,
    String id,
    Map<String, dynamic> row, {
    Uint8List? photo,
    String? photoExt,
    void Function(String url)? onUploaded,
  }) async {
    final userId = _userId;
    if (userId == null) throw StateError('entry write without a user');
    final ext = photoExt ?? 'jpg';
    if (await _isQueued(id) &&
        await _queue(userId, type, op, id, row, photo: photo, photoExt: ext)) {
      _requestFlush();
      return WriteResult.queued;
    }
    var sendRow = row;
    var sent = false;
    try {
      if (photo != null) {
        final url = await _upload(userId, photo, ext).timeout(_uploadTimeout);
        onUploaded?.call(url);
        sendRow = {...row, 'image_url': url};
        photo = null;
      }
      sent = true;
      await send(_repo, userId, type, op, id, sendRow);
      return WriteResult.sent;
    } catch (e) {
      if (!isNetworkFailure(e) ||
          !await _queue(
            userId,
            type,
            op,
            id,
            sendRow,
            photo: photo,
            photoExt: ext,
            // The row may have arrived, only its answer lost.
            tried: sent && op == OutboxOp.upsert && mayHaveArrived(e),
          )) {
        rethrow;
      }
      return WriteResult.queued;
    }
  }

  /// Adds the write of [userId] to the outbox; false when there is none (no
  /// documents directory, as in tests) or it is another user's (signed in
  /// meanwhile).
  Future<bool> _queue(
    String userId,
    DiaryEntryType type,
    OutboxOp op,
    String id,
    Map<String, dynamic> row, {
    Uint8List? photo,
    String? photoExt,
    bool tried = false,
  }) async {
    final outbox = await _outbox();
    if (outbox == null || outbox.userId != userId) return false;
    await outbox.add(
      OutboxItem(
        id: id,
        type: type,
        op: op,
        row: Map.of(row),
        photoExt: photo != null ? photoExt : null,
        queuedAt: DateTime.now().toUtc(),
        tried: tried,
      ),
      photo: photo,
    );
    await _onQueued();
    return true;
  }

  /// Sends one write to the server. The repository strips fields from the
  /// map it gets, so it gets a copy. A [replay] of an insert overwrites a
  /// row with its id: an earlier try may have arrived (its answer lost)
  /// before edits were coalesced into the queued insert.
  static Future<void> send(
    EntryRepository repo,
    String userId,
    DiaryEntryType type,
    OutboxOp op,
    String id,
    Map<String, dynamic> row, {
    bool replay = false,
  }) => switch (op) {
    OutboxOp.upsert when replay => repo.insertEntry(
      entryTableFor[type.name]!,
      {...row, 'id': id},
      userId: userId,
      overwrite: true,
    ),
    OutboxOp.upsert => repo.insertEntry(entryTableFor[type.name]!, {
      ...row,
      'id': id,
    }, userId: userId),
    OutboxOp.update => repo.updateEntry(
      entryTableFor[type.name]!,
      id,
      Map.of(row),
    ),
    OutboxOp.delete => repo.deleteByType(type.name, id),
  };
}
