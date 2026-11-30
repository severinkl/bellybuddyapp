import 'dart:async';

import 'package:belly_buddy/providers/outbox_provider.dart';
import 'package:belly_buddy/providers/outbox_triggers_provider.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'helpers/ambient_animations.dart';

/// Every test runs with the ambient animations held still (see
/// [disableAmbientAnimationsForTests]), the German date formats loaded and
/// no outbox on the device (the documents directory never answers in a
/// widget test; outbox tests override `outboxRootProvider`) and no
/// connectivity changes (never the platform channel; the triggers' test
/// overrides `connectivityChangesProvider`).
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  disableAmbientAnimationsForTests();
  resolveOutboxRoot = () async => null;
  connectivityChanges = () => const Stream.empty();
  await initializeDateFormatting('de_DE');
  await testMain();
}
