import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../providers/core_providers.dart';
import '../utils/logger.dart';

/// Low-level CRUD operations for diary entry tables.
class EntryCrudService {
  static const _log = AppLogger('EntryCrudService');

  final SupabaseClient _client;
  EntryCrudService(this._client);

  /// Inserts the row under its client `id`; a row with that id already
  /// there is left as it is (an insert tried again whose first try
  /// arrived), or with [overwrite] gets the row's fields (the outbox's
  /// replay, which may carry edits made since).
  Future<void> insert(
    String table,
    Map<String, dynamic> data, {
    required String userId,
    bool overwrite = false,
  }) async {
    data['user_id'] = userId;
    data.remove('created_at');
    try {
      await _client
          .from(table)
          .upsert(data, onConflict: 'id', ignoreDuplicates: !overwrite);
    } catch (e, st) {
      _log.error('insert into $table failed', e, st);
      rethrow;
    }
  }

  Future<void> update(
    String table,
    String id,
    Map<String, dynamic> data,
  ) async {
    data.remove('id');
    data.remove('user_id');
    data.remove('created_at');
    try {
      await _client.from(table).update(data).eq('id', id);
    } catch (e, st) {
      _log.error('update $table/$id failed', e, st);
      rethrow;
    }
  }

  Future<void> delete(String table, String id) async {
    try {
      await _client.from(table).delete().eq('id', id);
    } catch (e, st) {
      _log.error('delete $table/$id failed', e, st);
      rethrow;
    }
  }

  Future<void> deleteByType(String type, String id) async {
    final table = switch (type) {
      'meal' => 'meal_entries',
      'toilet' => 'toilet_entries',
      'gutFeeling' => 'gut_feeling_entries',
      'drink' => 'drink_entries',
      _ => throw ArgumentError('Unknown entry type: $type'),
    };
    await delete(table, id);
  }
}

final entryCrudServiceProvider = Provider<EntryCrudService>(
  (ref) => EntryCrudService(ref.watch(supabaseClientProvider)),
);
