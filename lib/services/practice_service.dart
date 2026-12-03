import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/practice_info.dart';
import 'edge_function_service.dart';

/// Core's `my-dietitians` (POST, body `{}`): the practice that accompanies the user.
class PracticeService {
  PracticeService(this._functions);

  final EdgeFunctionService _functions;

  static const _function = 'my-dietitians';

  /// The practice of the user's dietitian; null without one (or without a
  /// readable practice). Failures (offline, 403) are rethrown.
  Future<PracticeInfo?> fetch() async =>
      practiceFromAnswer(await _functions.invoke(_function, body: const {}));

  /// The practice of the first dietitian in core's answer
  /// `{dietitians: [{..., practice: {...}}]}` that has a readable one
  /// (oldest connection first).
  static PracticeInfo? practiceFromAnswer(Map<String, dynamic> json) {
    final list = json['dietitians'];
    if (list is! List) return null;
    for (final d in list) {
      final p = d is Map ? PracticeInfo.tryParse(d['practice']) : null;
      if (p != null) return p;
    }
    return null;
  }
}

final practiceServiceProvider = Provider<PracticeService>(
  (ref) => PracticeService(ref.watch(edgeFunctionServiceProvider)),
);
