import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../utils/logger.dart';

/// The phone's own speech recognition. Nothing of it is recorded, stored or
/// logged by the app: the platform handles the audio.
abstract class DictationService {
  /// The locale dictation falls back to when the device has no German one.
  static const fallbackLocale = 'de_DE';

  /// Whether dictation can run: initialises the recogniser, so the FIRST
  /// call may ask for the microphone and speech permissions. Call it only
  /// when the user asked for dictation. False when the permission is
  /// missing or the device has no recogniser.
  Future<bool> available();

  /// Whether the permissions are granted. Never prompts: tells a denial
  /// from a device without recogniser after [available] said false.
  Future<bool> permitted();

  /// Listens until [stop], the recogniser's own timeout or an error, and
  /// emits the whole transcript of this session so far (partial and final
  /// results alike; each replaces the one before). The stream ends then;
  /// recogniser errors end it quietly. After a successful [available].
  /// [localeId] defaults to the device's German locale, else
  /// [fallbackLocale].
  Stream<String> listen({String? localeId});

  Future<void> stop();
}

/// The recogniser underneath [SpeechDictationService]: the few calls it
/// needs of the platform, so a test can hold each one open.
abstract class SpeechEngine {
  /// Initialises (may prompt); [onStatus] gets `listening`, `done`, ...,
  /// [onError] the error code.
  Future<bool> initialize({
    required void Function(String status) onStatus,
    required void Function(String code) onError,
  });

  Future<bool> hasPermission();

  /// The device's German locale, null when it has none.
  Future<String?> germanLocale();

  /// Starts a session; the returned future completes once it runs.
  Future<void> listen({
    required void Function(String transcript) onTranscript,
    required String localeId,
  });

  Future<void> stop();
}

/// [SpeechEngine] on the `speech_to_text` package.
class PackageSpeechEngine implements SpeechEngine {
  PackageSpeechEngine([SpeechToText? speech])
    : _speech = speech ?? SpeechToText();

  final SpeechToText _speech;

  @override
  Future<bool> initialize({
    required void Function(String status) onStatus,
    required void Function(String code) onError,
  }) => _speech.initialize(
    onStatus: onStatus,
    onError: (SpeechRecognitionError e) => onError(e.errorMsg),
  );

  @override
  Future<bool> hasPermission() => _speech.hasPermission;

  @override
  Future<String?> germanLocale() async {
    final system = await _speech.systemLocale();
    if (system != null && system.localeId.toLowerCase().startsWith('de')) {
      return system.localeId;
    }
    for (final l in await _speech.locales()) {
      if (l.localeId.toLowerCase().startsWith('de')) return l.localeId;
    }
    return null;
  }

  @override
  Future<void> listen({
    required void Function(String transcript) onTranscript,
    required String localeId,
  }) => _speech.listen(
    onResult: (SpeechRecognitionResult r) => onTranscript(r.recognizedWords),
    listenOptions: SpeechListenOptions(
      partialResults: true,
      listenMode: ListenMode.dictation,
      cancelOnError: true,
      localeId: localeId,
    ),
  );

  @override
  Future<void> stop() => _speech.stop();
}

/// One listen session: its stream and how far it got.
class _Session {
  _Session() {
    stream.onCancel = () => abandoned = true;
  }

  final stream = StreamController<String>();

  /// Nobody listens to [stream] any more: its `done` may end it even
  /// without its `listening`.
  bool abandoned = false;

  /// `speech.listen` was called (so `stop` has something to stop).
  bool listenCalled = false;

  /// `stop` came before `speech.listen` has completed: stop it once it has.
  bool stopRequested = false;

  /// The recogniser reported `listening` for this session: a `done` before
  /// that belongs to an earlier one.
  bool sawListening = false;
}

/// [DictationService] on a [SpeechEngine]. A [stop] that comes before the
/// recogniser runs cancels the start, so the microphone never opens after
/// it.
class SpeechDictationService implements DictationService {
  SpeechDictationService([SpeechEngine? engine])
    : _engine = engine ?? PackageSpeechEngine();

  static const _log = AppLogger('Dictation');

  final SpeechEngine _engine;
  _Session? _session;

  /// Whether a session is open (not ended yet).
  @visibleForTesting
  bool get hasSession => _session != null;

  @override
  Future<bool> available() async {
    try {
      return await _engine.initialize(
        onStatus: _onStatus,
        onError: (code) {
          // The error code only: never what was said.
          _log.warn('Recogniser error: $code');
          _end();
        },
      );
    } catch (e) {
      _log.warn('Dictation not available (${e.runtimeType})');
      return false;
    }
  }

  @override
  Future<bool> permitted() async {
    try {
      return await _engine.hasPermission();
    } catch (_) {
      return false;
    }
  }

  @override
  Stream<String> listen({String? localeId}) {
    _end();
    final session = _Session();
    _session = session;
    unawaited(_start(session, localeId));
    return session.stream.stream;
  }

  Future<void> _start(_Session session, String? id) async {
    try {
      final locale = id ?? await _germanLocale();
      // Stopped (or replaced) while the locale was looked up: never start.
      if (!identical(_session, session)) return;
      session.listenCalled = true;
      await _engine.listen(
        localeId: locale,
        onTranscript: (text) {
          if (identical(_session, session) && !session.stream.isClosed) {
            session.stream.add(text);
          }
        },
      );
      // Stopped while `listen` was starting: it runs now, so stop it;
      // unless a newer session runs meanwhile (that one is not stopped).
      if (session.stopRequested && identical(_session, session)) {
        await _engine.stop();
      }
    } catch (e) {
      _log.warn('Listening failed (${e.runtimeType})');
      if (identical(_session, session)) _end();
    }
  }

  Future<String> _germanLocale() async {
    try {
      return await _engine.germanLocale() ?? DictationService.fallbackLocale;
    } catch (_) {
      return DictationService.fallbackLocale;
    }
  }

  void _onStatus(String status) {
    final session = _session;
    if (session == null) return;
    if (status == 'listening') session.sawListening = true;
    // `done` is the platform's last word: all results are delivered. One
    // before this session's `listening` is an earlier session's, unless
    // nobody listens to this one any more (nothing to lose by ending it).
    if (status == 'done' && (session.sawListening || session.abandoned)) {
      _end();
    }
  }

  void _end() {
    final session = _session;
    _session = null;
    if (session != null && !session.stream.isClosed) {
      unawaited(session.stream.close());
    }
  }

  @override
  Future<void> stop() async {
    final session = _session;
    if (session != null && !session.listenCalled) {
      // Nothing runs yet: cancel the start.
      _end();
      return;
    }
    // Running (or starting): the final result arrives, then `done`.
    session?.stopRequested = true;
    try {
      await _engine.stop();
    } catch (_) {}
  }
}
