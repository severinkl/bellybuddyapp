import 'dart:async';

import 'package:belly_buddy/services/dictation_service.dart';

/// A [DictationService] the test drives: [say] speaks a transcript,
/// [finish] ends the session as the recogniser's timeout does.
class FakeDictationService implements DictationService {
  FakeDictationService({this.isAvailable = true, this.isPermitted = true});

  /// What [available] answers; with [isPermitted] false that is a denial.
  bool isAvailable;
  bool isPermitted;

  int availableCalls = 0;
  int listens = 0;
  int stops = 0;
  String? lastLocale;
  StreamController<String>? _session;

  bool get listening => _session?.hasListener ?? false;

  @override
  Future<bool> available() async {
    availableCalls++;
    return isAvailable;
  }

  @override
  Future<bool> permitted() async => isPermitted;

  @override
  Stream<String> listen({String? localeId}) {
    listens++;
    lastLocale = localeId;
    final session = StreamController<String>();
    _session = session;
    return session.stream;
  }

  @override
  Future<void> stop() async {
    stops++;
  }

  /// The recogniser's transcript so far.
  void say(String transcript) => _session?.add(transcript);

  /// The session ends (the recogniser's own timeout, or after `stop`).
  Future<void> finish() async {
    final session = _session;
    _session = null;
    await session?.close();
  }

  /// The session fails (no match, network).
  void fail() => _session?.addError(StateError('no match'));
}
