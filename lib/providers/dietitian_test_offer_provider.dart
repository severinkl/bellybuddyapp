import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/dietitian_test_offer.dart';
import '../services/dietitian_test_offer_service.dart';
import '../utils/error_copy.dart';
import '../utils/function_exception_utils.dart';
import '../utils/logger.dart';
import '../utils/retry_helper.dart';
import 'auth_provider.dart';
import 'tolerance_test_provider.dart';

const _log = AppLogger('DietitianTestOffer');

/// The open test offer of the user's dietitian, or null (none, signed out,
/// or the fetch failed: no card then). Accepting starts the normal test
/// and refreshes it; declining drops the offer.
class DietitianTestOfferNotifier extends AsyncNotifier<DietitianTestOffer?> {
  @override
  Future<DietitianTestOffer?> build() async {
    if (ref.watch(currentUserIdProvider) == null) return null;
    try {
      final offers = await ref.read(dietitianTestOfferServiceProvider).fetch();
      return offers.firstOrNull;
    } catch (e) {
      _log.error('loading the offer failed: ${e.runtimeType}');
      return null;
    }
  }

  /// Answers the shown offer; null on success, else core's German message
  /// (or a generic one). A refusal by core (4xx) reloads, as the offer may
  /// be gone.
  Future<String?> answer({required bool accept}) async {
    final offer = state.value;
    if (offer == null) return null;
    try {
      await ref
          .read(dietitianTestOfferServiceProvider)
          .answer(offer.id, accept: accept);
    } on FunctionException catch (e) {
      _log.error('answer failed: status ${e.status}');
      if (e.status >= 400 && e.status < 500) ref.invalidateSelf();
      return e.errorMessage(orMessage: true) ?? ErrorCopy.generic;
    } catch (e) {
      _log.error('answer failed: ${e.runtimeType}');
      return ErrorCopy.generic;
    }
    state = const AsyncData(null);
    if (accept) await ref.read(toleranceTestActionsProvider).refresh();
    return null;
  }
}

final dietitianTestOfferProvider =
    AsyncNotifierProvider<DietitianTestOfferNotifier, DietitianTestOffer?>(
      DietitianTestOfferNotifier.new,
      retry: noRetry,
    );
