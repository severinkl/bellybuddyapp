import 'dart:async';

import 'package:belly_buddy/providers/dictation_provider.dart';
import 'package:belly_buddy/providers/outbox_provider.dart';
import 'package:belly_buddy/providers/outbox_triggers_provider.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'helpers/ambient_animations.dart';
import 'helpers/dictation_fakes.dart';

/// Every test runs with the ambient animations held still (see
/// [disableAmbientAnimationsForTests]), the German date formats loaded and
/// no outbox on the device (the documents directory never answers in a
/// widget test; outbox tests override `outboxRootProvider`), no
/// connectivity changes and wifi when asked (never the platform channel;
/// the triggers' test overrides `connectivityChangesProvider`) and a
/// dictation that is unavailable (tests that dictate override
/// `dictationServiceProvider`).
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  disableAmbientAnimationsForTests();
  resolveOutboxRoot = () async => null;
  connectivityChanges = () => const Stream.empty();
  currentConnectivity = () async => const [ConnectivityResult.wifi];
  makeDictationService = () => FakeDictationService(isAvailable: false);
  await initializeDateFormatting('de_DE');
  await testMain();
}
