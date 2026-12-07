import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/constants.dart';
import '../models/chat/chat_card.dart';
import '../services/buddy_chat_service.dart';
import '../utils/json_values.dart';
import '../utils/logger.dart';
import 'auth_provider.dart';

const _log = AppLogger('ChatCardResults');

/// What the user did with a card, not yet reported to core: the card's id,
/// its new state and the entry's id. Never the entry itself.
class PendingCardResult {
  const PendingCardResult({
    required this.id,
    required this.state,
    required this.entryId,
  });

  final String id;
  final ChatCardState state;
  final String? entryId;

  Map<String, dynamic> toJson() => {
    'id': id,
    'state': state.name,
    'entry_id': entryId,
  };

  /// [json] as a result; null when it is not one.
  static PendingCardResult? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final entryId = json['entry_id'];
    final state = lookupWire(
      ChatCardState.values,
      (s) => s.name,
      json['state'],
    );
    if (id is! String ||
        state == null ||
        state == ChatCardState.proposed ||
        (entryId != null && entryId is! String)) {
      return null;
    }
    return PendingCardResult(id: id, state: state, entryId: entryId as String?);
  }

  @override
  bool operator ==(Object other) =>
      other is PendingCardResult &&
      other.id == id &&
      other.state == state &&
      other.entryId == entryId;

  @override
  int get hashCode => Object.hash(id, state, entryId);
}

/// The card results that wait to be reported (`POST /cards/{id}` failed,
/// mostly offline), per user on this device. [flush] reports them (the
/// chat's open does); [shownAs] puts them over the cards core still has
/// as proposed.
class ChatCardResults {
  ChatCardResults(this.ref);

  final Ref ref;

  /// The waiting results as read or written last, for [shownAs].
  List<PendingCardResult> _known = const [];

  String? get _key {
    final userId = ref.read(currentUserIdProvider);
    return userId == null
        ? null
        : '${AppConstants.keyChatCardResultsPrefix}$userId';
  }

  /// Whether core's answer [e] settles a result: the card is not the
  /// user's, or no longer proposed. Nothing to report again.
  static bool isSettled(ChatException e) =>
      e.code == 'not_found' || e.code == 'already_resolved';

  /// The results waiting for the signed-in user.
  Future<List<PendingCardResult>> pending() async {
    try {
      final key = _key;
      if (key == null) return const [];
      final prefs = await SharedPreferences.getInstance();
      return _known = _read(prefs, key);
    } catch (e) {
      _log.warn('card results not read (${e.runtimeType})');
      return _known;
    }
  }

  /// Keeps [result] to report later, in place of one of its card's.
  Future<void> put(PendingCardResult result) => _change(
    (items) => [
      for (final i in items)
        if (i.id != result.id) i,
      result,
    ],
  );

  /// Forgets [result], once core took it or found it settled; one that
  /// replaced it meanwhile stays.
  Future<void> settle(PendingCardResult result) => _change(
    (items) => [
      for (final i in items)
        if (i != result) i,
    ],
  );

  /// Reports every waiting result, in order. One that core takes, that is
  /// settled there ([isSettled]) or that core refuses as malformed (400:
  /// it would be refused forever), is dropped ([settle]); another failure
  /// leaves it waiting, and without a connection the rest waits too.
  /// Never throws.
  Future<void> flush() async {
    final service = ref.read(buddyChatServiceProvider);
    for (final result in await pending()) {
      try {
        await service.resolveCard(
          result.id,
          result.state,
          entryId: result.entryId,
        );
      } on ChatException catch (e) {
        if (e.status == 400) {
          _log.warn('card result refused, dropped (${e.code})');
        } else if (!isSettled(e)) {
          _log.warn('card result still waits (${e.code})');
          if (e.code == ChatException.network) return;
          continue;
        }
      }
      await settle(result);
    }
  }

  /// [cards] with the waiting results over them, where core has not
  /// caught up: a card core still has as proposed shows what the user did;
  /// one it has as saved or changed shows a waiting `dismissed` (an undo).
  /// Any other card shows as core has it.
  List<ChatCard> shownAs(List<ChatCard> cards) {
    if (_known.isEmpty) return cards;
    final byId = {for (final r in _known) r.id: r};
    return [
      for (final card in cards)
        switch (byId[card.id]) {
          final r? when _isAhead(card.state, r.state) => card.copyWith(
            state: r.state,
            entryId: r.entryId,
          ),
          _ => card,
        },
    ];
  }

  /// Whether a waiting [result] is newer than core's [server] state.
  static bool _isAhead(ChatCardState server, ChatCardState result) =>
      switch (server) {
        ChatCardState.proposed => true,
        ChatCardState.saved ||
        ChatCardState.changed => result == ChatCardState.dismissed,
        ChatCardState.dismissed => false,
      };

  Future<void> _change(
    List<PendingCardResult> Function(List<PendingCardResult>) change,
  ) async {
    try {
      final key = _key;
      if (key == null) return;
      final prefs = await SharedPreferences.getInstance();
      // Read, change and write in one go: nothing runs in between.
      final items = _known = change(_read(prefs, key));
      if (items.isEmpty) {
        await prefs.remove(key);
      } else {
        await prefs.setString(
          key,
          jsonEncode([for (final i in items) i.toJson()]),
        );
      }
    } catch (e) {
      _log.warn('card results not written (${e.runtimeType})');
    }
  }

  static List<PendingCardResult> _read(SharedPreferences prefs, String key) {
    final raw = prefs.getString(key);
    if (raw == null) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return [for (final item in list) ?PendingCardResult.tryParse(item)];
    } on FormatException {
      return const [];
    }
  }
}

final chatCardResultsProvider = Provider<ChatCardResults>((ref) {
  ref.watch(currentUserIdProvider);
  return ChatCardResults(ref);
});
