import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/dietitian_test_offer.dart';
import 'edge_function_service.dart';

/// Core's `tolerance-test-offers`: the open offers of the user's
/// dietitians (GET) and the answer to one (POST).
class DietitianTestOfferService {
  DietitianTestOfferService(this._functions);

  final EdgeFunctionService _functions;

  static const _function = 'tolerance-test-offers';

  /// The open offers, the newest first as core sends them. Failures
  /// (offline, 403) are rethrown.
  Future<List<DietitianTestOffer>> fetch() async =>
      DietitianTestOffer.listFromJson(
        await _functions.invoke(_function, method: HttpMethod.get),
      );

  /// Accepts ([accept]) or declines the offer [id]. A [FunctionException]
  /// carries core's German `error` for a refusal (409: a test is active).
  Future<void> answer(String id, {required bool accept}) async {
    await _functions.invoke(
      _function,
      body: {'id': id, 'answer': accept ? 'accept' : 'decline'},
    );
  }
}

final dietitianTestOfferServiceProvider = Provider<DietitianTestOfferService>(
  (ref) => DietitianTestOfferService(ref.watch(edgeFunctionServiceProvider)),
);
