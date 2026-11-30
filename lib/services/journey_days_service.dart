import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../providers/core_providers.dart';
import '../utils/logger.dart';

/// The signed-in user's journey day as core counts it: distinct wall-clock
/// days (`tracked_at::date`) with any meal, Bauchgefühl, drink or Klo entry,
/// all time (core `public.journey_days`, migration 0035; RLS: own rows
/// only).
class JourneyDaysService {
  JourneyDaysService(this._client);

  final SupabaseClient _client;

  static const _log = AppLogger('JourneyDays');

  /// `POST /rest/v1/rpc/journey_days` with `{}`; null when unknown: the
  /// function is not deployed yet (PGRST202 / 404, quietly), offline, or any
  /// other failure (logged as a warning). Never throws.
  Future<int?> fetch() async {
    try {
      final value = await _client.rpc<dynamic>(
        'journey_days',
        params: const <String, dynamic>{},
      );
      return value is num ? value.toInt() : null;
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST202' || e.code == '404') {
        _log.debug('journey_days not available yet');
      } else {
        _log.warn('journey_days failed: ${e.code} ${e.message}');
      }
      return null;
    } catch (e) {
      _log.warn('journey_days failed: $e');
      return null;
    }
  }
}

final journeyDaysServiceProvider = Provider<JourneyDaysService>(
  (ref) => JourneyDaysService(ref.watch(supabaseClientProvider)),
);
