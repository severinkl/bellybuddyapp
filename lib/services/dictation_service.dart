import 'dart:async';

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

/// [DictationService] on the `speech_to_text` package.
class SpeechDictationService implements DictationService {
  SpeechDictationService([SpeechToText? speech])
    : _speech = speech ?? SpeechToText();

  static const _log = AppLogger('Dictation');

  final SpeechToText _speech;
  StreamController<String>? _session;

  @override
  Future<bool> available() async {
    try {
      return await _speech.initialize(
        onStatus: _onStatus,
        onError: (e) {
          // The error code only: never what was said.
          _log.warn('Recogniser error: ${e.errorMsg}');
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
      return await _speech.hasPermission;
    } catch (_) {
      return false;
    }
  }

  @override
  Stream<String> listen({String? localeId}) {
    _end();
    final session = StreamController<String>();
    _session = session;
    unawaited(_start(session, localeId));
    return session.stream;
  }

  Future<void> _start(StreamController<String> session, String? id) async {
    try {
      final locale = id ?? await _germanLocale();
      if (!identical(_session, session)) return;
      await _speech.listen(
        onResult: (SpeechRecognitionResult r) {
          if (identical(_session, session) && !session.isClosed) {
            session.add(r.recognizedWords);
          }
        },
        listenOptions: SpeechListenOptions(
          partialResults: true,
          listenMode: ListenMode.dictation,
          cancelOnError: true,
          localeId: locale,
        ),
      );
    } catch (e) {
      _log.warn('Listening failed (${e.runtimeType})');
      if (identical(_session, session)) _end();
    }
  }

  Future<String> _germanLocale() async {
    try {
      final system = await _speech.systemLocale();
      if (system != null && system.localeId.toLowerCase().startsWith('de')) {
        return system.localeId;
      }
      for (final l in await _speech.locales()) {
        if (l.localeId.toLowerCase().startsWith('de')) return l.localeId;
      }
    } catch (_) {}
    return DictationService.fallbackLocale;
  }

  /// `done` is the platform's last word: all results are delivered.
  void _onStatus(String status) {
    if (status == SpeechToText.doneStatus) _end();
  }

  void _end() {
    final session = _session;
    _session = null;
    if (session != null && !session.isClosed) unawaited(session.close());
  }

  @override
  Future<void> stop() async {
    // The final result arrives before `done`: leave the stream to that.
    try {
      await _speech.stop();
    } catch (_) {}
  }
}
