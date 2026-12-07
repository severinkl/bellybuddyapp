import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/dictation_service.dart';

/// Makes the app's [DictationService]. The test root's
/// `flutter_test_config.dart` swaps it for a fake that is unavailable, so
/// no test reaches the speech platform; a test that needs dictation
/// overrides [dictationServiceProvider]. Never change it in app code.
@visibleForTesting
DictationService Function() makeDictationService = SpeechDictationService.new;

final dictationServiceProvider = Provider<DictationService>(
  (ref) => makeDictationService(),
);

/// Where dictation stands. [unavailable]: the device cannot recognise
/// speech (the mic button goes). [denied]: the user said no to the
/// microphone or speech recognition.
enum DictationState { idle, listening, unavailable, denied }

/// The text the field shows while dictating: [base] (what stood in the
/// field when listening began) stays in front, one space between it and
/// the [transcript] unless it is empty or ends in whitespace.
String dictationText(String base, String transcript) {
  if (transcript.isEmpty) return base;
  final spaced = base.isEmpty || base.trimRight().length != base.length;
  return spaced ? base + transcript : '$base $transcript';
}

/// Toggles listening on the [DictationService]. Permission is asked only
/// by the first [start]. Nothing is kept of what was said: each transcript
/// goes to the caller and nowhere else.
class DictationNotifier extends Notifier<DictationState> {
  /// After a graceful [stop], how long the final result may take.
  static const finalWait = Duration(seconds: 3);

  StreamSubscription<String>? _sub;
  Timer? _finalTimer;
  bool _starting = false;
  late DictationService _service;

  /// Counts sessions, so a late answer of an older one is ignored.
  int _session = 0;

  @override
  DictationState build() {
    final service = _service = ref.read(dictationServiceProvider);
    ref.onDispose(() {
      _drop();
      unawaited(service.stop());
    });
    return DictationState.idle;
  }

  /// Whether a session still delivers (listening, or its final result is
  /// awaited after a graceful stop).
  bool get active => _sub != null;

  /// Starts listening; [onTranscript] gets the session's whole transcript
  /// each time it changes. Does nothing while listening or when the device
  /// cannot dictate. Asks for the permissions on the first call.
  Future<void> start(void Function(String transcript) onTranscript) async {
    if (_starting ||
        state == DictationState.listening ||
        state == DictationState.unavailable) {
      return;
    }
    _starting = true;
    // A denial is told again, so it needs a change of state to show.
    if (state == DictationState.denied) state = DictationState.idle;
    final service = _service;
    _drop();
    final session = ++_session;
    try {
      final ok = await service.available();
      if (session != _session) return;
      if (!ok) {
        final permitted = await service.permitted();
        if (session != _session) return;
        state = permitted ? DictationState.unavailable : DictationState.denied;
        return;
      }
      void ended() {
        if (session != _session) return;
        _drop();
        state = DictationState.idle;
      }

      _sub = service.listen().listen(
        (text) {
          if (session == _session) onTranscript(text);
        },
        onError: (Object _) => ended(),
        onDone: ended,
      );
      state = DictationState.listening;
    } catch (_) {
      if (session == _session) state = DictationState.unavailable;
    } finally {
      _starting = false;
    }
  }

  /// Ends listening. Graceful ([finalResult]: the user tapped the button):
  /// the recogniser's last result still arrives. Else (sending, editing,
  /// leaving) nothing more comes of this session.
  void stop({bool finalResult = false}) {
    // The screen's own dispose may come after the scope's.
    if (!ref.mounted) return;
    if (_starting) _session++;
    final wasListening = state == DictationState.listening;
    if (!finalResult) _drop();
    if (finalResult && _sub != null) {
      _finalTimer?.cancel();
      _finalTimer = Timer(finalWait, _drop);
    }
    if (wasListening) state = DictationState.idle;
    unawaited(_service.stop());
  }

  void _drop() {
    _finalTimer?.cancel();
    _finalTimer = null;
    unawaited(_sub?.cancel());
    _sub = null;
  }
}

final dictationProvider = NotifierProvider<DictationNotifier, DictationState>(
  DictationNotifier.new,
);
