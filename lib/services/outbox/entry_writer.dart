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

/// A photo to upload with a write, and its file extension.
typedef _Photo = ({Uint8List bytes, String ext});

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
  /// upload is done (not when the photo waits in the outbox). [display] is
  /// kept with a queued write to show it ([OutboxItem.display]), never
  /// sent.
  Future<WriteResult> upsert(
    DiaryEntryType type,
    Map<String, dynamic> row, {
    Uint8List? photo,
    String? photoExt,
    void Function(String url)? onUploaded,
    Map<String, dynamic> display = const {},
  }) => _write(
    type,
    OutboxOp.upsert,
    row['id'] as String,
    row,
    photo: _photo(photo, photoExt),
    onUploaded: onUploaded,
    display: display,
  );

  /// Changes the fields in [row] of entry [id]; a [photo], [onUploaded]
  /// and [display] as in [upsert].
  Future<WriteResult> update(
    DiaryEntryType type,
    String id,
    Map<String, dynamic> row, {
    Uint8List? photo,
    String? photoExt,
    void Function(String url)? onUploaded,
    Map<String, dynamic> display = const {},
  }) => _write(
    type,
    OutboxOp.update,
    id,
    row,
    photo: _photo(photo, photoExt),
    onUploaded: onUploaded,
    display: display,
  );

  Future<WriteResult> delete(DiaryEntryType type, String id) =>
      _write(type, OutboxOp.delete, id, const {});

  static _Photo? _photo(Uint8List? bytes, String? ext) =>
      bytes == null ? null : (bytes: bytes, ext: ext ?? defaultPhotoExt);

  Future<WriteResult> _write(
    DiaryEntryType type,
    OutboxOp op,
    String id,
    Map<String, dynamic> row, {
    _Photo? photo,
    void Function(String url)? onUploaded,
    Map<String, dynamic> display = const {},
  }) async {
    final userId = _userId;
    if (userId == null) throw StateError('entry write without a user');
    if (await _isQueued(id)) {
      final result = await _queue(
        userId,
        type,
        op,
        id,
        row,
        photo: photo,
        display: display,
      );
      // Sent: a delete cancelled an insert that never left the phone.
      if (result == WriteResult.queued) _requestFlush();
      if (result != null) return result;
    }
    var sendRow = row;
    if (photo != null) {
      final String url;
      try {
        url = await _upload(
          userId,
          photo.bytes,
          photo.ext,
        ).timeout(_uploadTimeout);
      } catch (e) {
        if (isNetworkFailure(e)) {
          final result = await _queue(
            userId,
            type,
            op,
            id,
            row,
            photo: photo,
            display: display,
          );
          if (result != null) return result;
        }
        rethrow;
      }
      onUploaded?.call(url);
      sendRow = {...row, 'image_url': url};
    }
    try {
      await send(_repo, userId, type, op, id, sendRow);
      return WriteResult.sent;
    } catch (e) {
      if (isNetworkFailure(e)) {
        final result = await _queue(
          userId,
          type,
          op,
          id,
          sendRow,
          display: display,
          // The row may have arrived, only its answer lost.
          tried: op == OutboxOp.upsert,
        );
        if (result != null) return result;
      }
      rethrow;
    }
  }

  /// Adds the write of [userId] to the outbox: [WriteResult.queued], or
  /// [WriteResult.sent] when it left nothing to send (a delete cancelled
  /// an insert that never left the phone). Null when the outbox did not
  /// take it: there is none (no documents directory, as in tests), it is
  /// another user's (signed in meanwhile) or it was cleared.
  Future<WriteResult?> _queue(
    String userId,
    DiaryEntryType type,
    OutboxOp op,
    String id,
    Map<String, dynamic> row, {
    _Photo? photo,
    Map<String, dynamic> display = const {},
    bool tried = false,
  }) async {
    final outbox = await _outbox();
    if (outbox == null || outbox.userId != userId) return null;
    final queued = await outbox.add(
      OutboxItem(
        id: id,
        type: type,
        op: op,
        row: Map.of(row),
        display: display,
        photoExt: photo?.ext,
        queuedAt: DateTime.now().toUtc(),
        tried: tried,
      ),
      photo: photo?.bytes,
    );
    await _onQueued();
    if (queued) return WriteResult.queued;
    return op == OutboxOp.delete ? WriteResult.sent : null;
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
    OutboxOp.upsert => repo.insertEntry(
      entryTableFor[type.name]!,
      {...row, 'id': id},
      userId: userId,
      overwrite: replay,
    ),
    OutboxOp.update => repo.updateEntry(
      entryTableFor[type.name]!,
      id,
      Map.of(row),
    ),
    OutboxOp.delete => repo.deleteByType(type.name, id),
  };
}
