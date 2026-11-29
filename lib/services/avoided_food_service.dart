import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/avoided_food.dart';
import '../models/tolerance_test.dart';
import '../providers/core_providers.dart';
import '../utils/logger.dart';

class AvoidedFoodService {
  final SupabaseClient _client;

  AvoidedFoodService(this._client);

  static const _log = AppLogger('AvoidedFoodService');

  static const _columns =
      'id, subject_kind, subject_key, subject_name, source, test_id, '
      'created_at';

  /// The user's avoid list, newest first.
  Future<List<Map<String, dynamic>>> fetch(String userId) async {
    try {
      return await _client
          .from('avoided_foods')
          .select(_columns)
          .eq('user_id', userId)
          .order('created_at', ascending: false);
    } catch (e, st) {
      _log.error('fetch failed', e, st);
      rethrow;
    }
  }

  /// Adds the subject; null when the user avoids it already (the server
  /// ignores the duplicate and returns no row). Refused with a 42501
  /// PostgrestException until the user accepted the newer privacy policy.
  Future<Map<String, dynamic>?> add({
    required String userId,
    required TestSubject subject,
    required AvoidSource source,
    String? testId,
  }) async {
    try {
      final rows = await _client
          .from('avoided_foods')
          .upsert(
            {
              'user_id': userId,
              'subject_kind': subject.kind,
              'subject_key': subject.key,
              'subject_name': subject.name,
              'source': source.db,
              'test_id': testId,
            },
            onConflict: 'user_id,subject_kind,subject_key',
            ignoreDuplicates: true,
          )
          .select(_columns);
      return rows.isEmpty ? null : rows.first;
    } catch (e, st) {
      _log.error('add failed', e, st);
      rethrow;
    }
  }

  Future<void> delete(String id) async {
    try {
      await _client.from('avoided_foods').delete().eq('id', id);
    } catch (e, st) {
      _log.error('delete failed', e, st);
      rethrow;
    }
  }
}

final avoidedFoodServiceProvider = Provider<AvoidedFoodService>(
  (ref) => AvoidedFoodService(ref.watch(supabaseClientProvider)),
);
