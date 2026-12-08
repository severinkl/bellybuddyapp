import 'package:freezed_annotation/freezed_annotation.dart';

import '../../config/constants.dart';
import '../../services/relief/relief_content.dart';
import '../../utils/drink_helpers.dart';
import '../../utils/json_values.dart';
import '../../utils/wall_clock.dart';
import '../diary_entry.dart';
import 'chat_json.dart';

part 'chat_card.freezed.dart';
part 'chat_card.g.dart';

enum ChatCardKind {
  meal,
  drink,
  toilet,
  @JsonValue('gut_feeling')
  gutFeeling,
  note,
  change,
  delete,
  reminder,
  relief;

  /// The entry kind an entry card of this kind proposes; null for the
  /// other cards.
  ChatEntryKind? get entryKind => switch (this) {
    meal => ChatEntryKind.meal,
    drink => ChatEntryKind.drink,
    toilet => ChatEntryKind.toilet,
    gutFeeling => ChatEntryKind.gutFeeling,
    note => ChatEntryKind.note,
    change || delete || reminder || relief => null,
  };
}

enum ChatCardState { proposed, saved, dismissed, changed }

/// The entry kinds a `change` or `delete` card is about.
enum ChatEntryKind {
  meal('meal'),
  drink('drink'),
  toilet('toilet'),
  gutFeeling('gut_feeling'),
  note('note');

  const ChatEntryKind(this.wire);

  /// The contract's name.
  final String wire;

  /// The kind named [json]; null for anything else.
  static ChatEntryKind? fromWire(Object? json) =>
      lookupWire(values, (k) => k.wire, json);

  /// The diary's type of this kind.
  DiaryEntryType get diaryType => switch (this) {
    meal => DiaryEntryType.meal,
    drink => DiaryEntryType.drink,
    toilet => DiaryEntryType.toilet,
    gutFeeling => DiaryEntryType.gutFeeling,
    note => DiaryEntryType.note,
  };
}

/// A proposal the Buddy shows under its reply (contract `Card`). Its
/// [payload] stays the wire map; [proposal] reads it for its [kind].
@freezed
abstract class ChatCard with _$ChatCard {
  const ChatCard._();

  const factory ChatCard({
    required String id,
    @JsonKey(name: 'message_id') required String messageId,

    /// Cards of one proposal share it (several entry cards show as one
    /// list).
    @JsonKey(name: 'group_id') required String groupId,
    required ChatCardKind kind,
    required ChatCardState state,
    required Map<String, dynamic> payload,
    @JsonKey(name: 'entry_id') String? entryId,
  }) = _ChatCard;

  factory ChatCard.fromJson(Map<String, dynamic> json) =>
      _$ChatCardFromJson(json);

  /// [json] as a card; null when it is not one: a field missing or wrongly
  /// typed, an unknown kind or state, or a payload its kind's reader
  /// rejects. Such a card is skipped, never shown half.
  static ChatCard? tryParse(Object? json) {
    final card = tryParseJson(json, ChatCard.fromJson);
    if (card == null) return null;
    final proposal = ChatProposal.tryParse(card.kind, card.payload);
    if (proposal == null) return null;
    _proposals[card] = proposal;
    return card;
  }

  /// The typed [payload], read once per card. Every card from [tryParse]
  /// has one; a card built by hand with a payload its kind's reader
  /// rejects throws here.
  ChatProposal get proposal =>
      _proposals[this] ??= ChatProposal.tryParse(kind, payload)!;

  /// [proposal] by card instance (outside the card: equality and JSON stay
  /// as they are).
  static final _proposals = Expando<ChatProposal>('ChatCard.proposal');
}

/// The typed payload of a [ChatCard], one reader per [ChatCardKind]. The
/// readers are strict about the contract's fields (missing or wrongly typed:
/// no proposal) and ignore fields they do not know.
sealed class ChatProposal {
  const ChatProposal();

  /// [payload] read for [kind]; null when it does not fit.
  static ChatProposal? tryParse(
    ChatCardKind kind,
    Map<String, dynamic> payload,
  ) => switch (kind) {
    ChatCardKind.meal => MealProposal.tryParse(payload),
    ChatCardKind.drink => DrinkProposal.tryParse(payload),
    ChatCardKind.toilet => ToiletProposal.tryParse(payload),
    ChatCardKind.gutFeeling => GutFeelingProposal.tryParse(payload),
    ChatCardKind.note => NoteProposal.tryParse(payload),
    ChatCardKind.change => ChangeProposal.tryParse(payload),
    ChatCardKind.delete => DeleteProposal.tryParse(payload),
    ChatCardKind.reminder => ReminderProposal.tryParse(payload),
    ChatCardKind.relief => ReliefLink.tryParse(payload),
  };
}

/// A proposed diary entry: the payload of an entry card, and the `before`
/// and `after` of a change or delete card.
sealed class EntryProposal extends ChatProposal {
  const EntryProposal({required this.trackedAt});

  /// When it happened: local wall-clock time (see `utils/wall_clock.dart`).
  final DateTime trackedAt;

  /// [payload] read in the shape of [kind]; null when it does not fit.
  /// [lenient]: an entry as stored, whose older values may lie outside
  /// today's ranges (a stool type 6 or 7, a meal without ingredients):
  /// scales, a note's text and a meal's ingredients are taken as they are.
  /// Where they matter they are checked field by field
  /// ([ChangeProposal.tryParse]).
  static EntryProposal? tryParse(
    ChatEntryKind kind,
    Object? payload, {
    bool lenient = false,
  }) => switch (kind) {
    ChatEntryKind.meal => MealProposal.tryParse(payload, lenient: lenient),
    ChatEntryKind.drink => DrinkProposal.tryParse(payload, lenient: lenient),
    ChatEntryKind.toilet => ToiletProposal.tryParse(payload, lenient: lenient),
    ChatEntryKind.gutFeeling => GutFeelingProposal.tryParse(
      payload,
      lenient: lenient,
    ),
    ChatEntryKind.note => NoteProposal.tryParse(payload, lenient: lenient),
  };
}

class MealProposalIngredient {
  const MealProposalIngredient({required this.name, required this.fodmaps});

  final String name;

  /// German labels of the flagged FODMAP groups; empty when none.
  final List<String> fodmaps;
}

class MealProposal extends EntryProposal {
  const MealProposal({
    required this.title,
    required this.ingredients,
    required super.trackedAt,
    required this.hasPhoto,
  });

  final String title;
  final List<MealProposalIngredient> ingredients;

  /// The meal comes from the photo of the same message; the app attaches
  /// the photo it still holds.
  final bool hasPhoto;

  /// Null also without ingredients or with a blank title: the meal
  /// tracker saves no such meal.
  static MealProposal? tryParse(Object? payload, {bool lenient = false}) =>
      _read(payload, lenient: lenient, (p) {
        final ingredients = [
          for (final item in p.get<List<dynamic>>('ingredients'))
            _readIngredient(_Payload.of(item)),
        ];
        if (!p.lenient && ingredients.isEmpty) {
          throw const FormatException('no ingredients');
        }
        final title = p.get<String>('title');
        if (!p.lenient && !validTitle(title)) {
          throw const FormatException('blank title');
        }
        return MealProposal(
          title: title,
          ingredients: ingredients,
          trackedAt: p.wallClock('tracked_at'),
          hasPhoto: p.get<bool>('has_photo'),
        );
      });

  /// Whether [title] is one a meal may have: not blank.
  static bool validTitle(String title) => title.trim().isNotEmpty;

  static MealProposalIngredient _readIngredient(_Payload p) =>
      MealProposalIngredient(
        name: p.get<String>('name'),
        fodmaps: p.strings('fodmaps'),
      );
}

class DrinkProposal extends EntryProposal {
  const DrinkProposal({
    required this.drinkId,
    required this.drinkName,
    required this.amountMl,
    required super.trackedAt,
  });

  /// Null for a drink the app does not have yet: saving the card adds
  /// [drinkName] to the user's own drinks ([isNew]).
  final String? drinkId;
  final String drinkName;
  final int amountMl;

  /// The drink is not in the app yet.
  bool get isNew => drinkId == null;

  /// Null also for an amount the drink tracker refuses
  /// ([DrinkHelpers.isValidAmount]), unless [lenient] (an entry as stored).
  static DrinkProposal? tryParse(Object? payload, {bool lenient = false}) =>
      _read(payload, lenient: lenient, (p) {
        final amountMl = p.get<int>('amount_ml');
        if (!p.lenient && !DrinkHelpers.isValidAmount(amountMl)) {
          throw const FormatException('amount_ml');
        }
        return DrinkProposal(
          drinkId: p.opt<String>('drink_id'),
          drinkName: p.get<String>('drink_name'),
          amountMl: amountMl,
          trackedAt: p.wallClock('tracked_at'),
        );
      });
}

class ToiletProposal extends EntryProposal {
  const ToiletProposal({
    required this.stoolType,
    required this.notes,
    required super.trackedAt,
  });

  /// The app's consistency step, 1 (sehr hart) to 5 (flüssig).
  final int stoolType;
  final String? notes;

  static ToiletProposal? tryParse(Object? payload, {bool lenient = false}) =>
      _read(
        payload,
        lenient: lenient,
        (p) => ToiletProposal(
          stoolType: p.scale('stool_type', max: 5),
          notes: p.opt<String>('notes'),
          trackedAt: p.wallClock('tracked_at'),
        ),
      );
}

class GutFeelingProposal extends EntryProposal {
  const GutFeelingProposal({
    required this.bloating,
    required this.gas,
    required this.cramps,
    required this.fullness,
    required this.stress,
    required this.happiness,
    required this.energy,
    required this.focus,
    required this.bodyFeel,
    required this.notes,
    required super.trackedAt,
  });

  /// 1 to 5 (the app's sliders).
  final int bloating;
  final int gas;
  final int cramps;
  final int fullness;

  /// 1 to 5, or null.
  final int? stress;
  final int? happiness;
  final int? energy;
  final int? focus;
  final int? bodyFeel;
  final String? notes;

  /// The top of every gut feeling scale.
  static const _gutMax = 5;

  static GutFeelingProposal? tryParse(
    Object? payload, {
    bool lenient = false,
  }) => _read(
    payload,
    lenient: lenient,
    (p) => GutFeelingProposal(
      bloating: p.scale('bloating', max: _gutMax),
      gas: p.scale('gas', max: _gutMax),
      cramps: p.scale('cramps', max: _gutMax),
      fullness: p.scale('fullness', max: _gutMax),
      stress: p.optScale('stress', max: _gutMax),
      happiness: p.optScale('happiness', max: _gutMax),
      energy: p.optScale('energy', max: _gutMax),
      focus: p.optScale('focus', max: _gutMax),
      bodyFeel: p.optScale('body_feel', max: _gutMax),
      notes: p.opt<String>('notes'),
      trackedAt: p.wallClock('tracked_at'),
    ),
  );
}

class NoteProposal extends EntryProposal {
  const NoteProposal({required this.text, required super.trackedAt});

  /// Trimmed: not blank, at most [AppConstants.noteEntryMaxLength]
  /// characters (the table's rule).
  final String text;

  static NoteProposal? tryParse(Object? payload, {bool lenient = false}) =>
      _read(payload, lenient: lenient, (p) {
        final text = p.get<String>('text').trim();
        if (!p.lenient &&
            (text.isEmpty ||
                text.runes.length > AppConstants.noteEntryMaxLength)) {
          throw const FormatException('bad text');
        }
        return NoteProposal(text: text, trackedAt: p.wallClock('tracked_at'));
      });
}

/// A field of an entry a [ChangeProposal] can change.
enum EntryField {
  title,
  ingredients,
  drink,
  amount,
  stoolType,
  bloating,
  gas,
  cramps,
  fullness,
  stress,
  happiness,
  energy,
  focus,
  bodyFeel,
  notes,
  text,
  trackedAt,
}

/// A change to an existing entry: [before] and [after] in the shape of
/// [entryKind], both read leniently; the fields that differ must hold as
/// in a new proposal (see [tryParse]).
class ChangeProposal extends ChatProposal {
  const ChangeProposal({
    required this.entryKind,
    required this.entryId,
    required this.before,
    required this.after,
  });

  final ChatEntryKind entryKind;
  final String entryId;
  final EntryProposal before;
  final EntryProposal after;

  /// The fields in which [before] and [after] differ, in the order a card
  /// shows them (the time last): what applying the change writes. A meal's
  /// ingredients count by their names (the FODMAP labels are display), a
  /// drink by its id; a note that is blank counts as none; a meal's
  /// `has_photo` never.
  List<EntryField> get changed {
    final b = before;
    final a = after;
    return [
      ...switch ((b, a)) {
        (final MealProposal b, final MealProposal a) => [
          if (a.title != b.title) EntryField.title,
          if (!_sameNames(a.ingredients, b.ingredients)) EntryField.ingredients,
        ],
        (final DrinkProposal b, final DrinkProposal a) => [
          if (a.drinkId != b.drinkId) EntryField.drink,
          if (a.amountMl != b.amountMl) EntryField.amount,
        ],
        (final ToiletProposal b, final ToiletProposal a) => [
          if (a.stoolType != b.stoolType) EntryField.stoolType,
          if (noteText(a.notes) != noteText(b.notes)) EntryField.notes,
        ],
        (final GutFeelingProposal b, final GutFeelingProposal a) => [
          if (a.bloating != b.bloating) EntryField.bloating,
          if (a.gas != b.gas) EntryField.gas,
          if (a.cramps != b.cramps) EntryField.cramps,
          if (a.fullness != b.fullness) EntryField.fullness,
          if (a.stress != b.stress) EntryField.stress,
          if (a.happiness != b.happiness) EntryField.happiness,
          if (a.energy != b.energy) EntryField.energy,
          if (a.focus != b.focus) EntryField.focus,
          if (a.bodyFeel != b.bodyFeel) EntryField.bodyFeel,
          if (noteText(a.notes) != noteText(b.notes)) EntryField.notes,
        ],
        (final NoteProposal b, final NoteProposal a) => [
          if (a.text != b.text) EntryField.text,
        ],
        // The reader gives both the shape of entry_kind.
        _ => const <EntryField>[],
      },
      if (a.trackedAt != b.trackedAt) EntryField.trackedAt,
    ];
  }

  static bool _sameNames(
    List<MealProposalIngredient> a,
    List<MealProposalIngredient> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].name != b[i].name) return false;
    }
    return true;
  }

  /// Notes as a change compares and writes them: trimmed, null when blank.
  static String? noteText(String? text) {
    final t = text?.trim();
    return t == null || t.isEmpty ? null : t;
  }

  /// Null also when nothing differs: a change that changes nothing.
  ///
  /// Both sides are read leniently (core lays the changed fields over the
  /// stored entry, so an unchanged field carries the stored value, an older
  /// one included); the fields that differ, which applying writes, must
  /// hold as in a new proposal ([_validAfter]).
  static ChangeProposal? tryParse(Object? payload) => _read(payload, (p) {
    final kind = p.entryKind('entry_kind');
    final change = ChangeProposal(
      entryKind: kind,
      entryId: p.get<String>('entry_id'),
      before: p.entry(kind, 'before'),
      after: p.entry(kind, 'after'),
    );
    final changed = change.changed;
    if (changed.isEmpty) throw const FormatException('no change');
    for (final field in changed) {
      if (!_validAfter(field, change.after)) {
        throw FormatException('bad ${field.name}');
      }
    }
    return change;
  });

  /// Whether [after]'s [field] holds as in a new proposal of its kind.
  static bool _validAfter(EntryField field, EntryProposal after) {
    bool scale(int? v, {bool optional = false}) =>
        v == null ? optional : v >= 1 && v <= _scaleMax;
    return switch ((field, after)) {
      (EntryField.ingredients, final MealProposal a) =>
        a.ingredients.isNotEmpty,
      (EntryField.title, final MealProposal a) => MealProposal.validTitle(
        a.title,
      ),
      (EntryField.amount, final DrinkProposal a) => DrinkHelpers.isValidAmount(
        a.amountMl,
      ),
      (EntryField.stoolType, final ToiletProposal a) => scale(a.stoolType),
      (EntryField.bloating, final GutFeelingProposal a) => scale(a.bloating),
      (EntryField.gas, final GutFeelingProposal a) => scale(a.gas),
      (EntryField.cramps, final GutFeelingProposal a) => scale(a.cramps),
      (EntryField.fullness, final GutFeelingProposal a) => scale(a.fullness),
      (EntryField.stress, final GutFeelingProposal a) => scale(
        a.stress,
        optional: true,
      ),
      (EntryField.happiness, final GutFeelingProposal a) => scale(
        a.happiness,
        optional: true,
      ),
      (EntryField.energy, final GutFeelingProposal a) => scale(
        a.energy,
        optional: true,
      ),
      (EntryField.focus, final GutFeelingProposal a) => scale(
        a.focus,
        optional: true,
      ),
      (EntryField.bodyFeel, final GutFeelingProposal a) => scale(
        a.bodyFeel,
        optional: true,
      ),
      (EntryField.text, final NoteProposal a) =>
        a.text.isNotEmpty &&
            a.text.runes.length <= AppConstants.noteEntryMaxLength,
      _ => true,
    };
  }

  /// The top of the stool type and gut feeling scales.
  static const _scaleMax = 5;
}

/// Deleting an existing entry; [before] is the entry in the shape of
/// [entryKind], for display only (read leniently).
class DeleteProposal extends ChatProposal {
  const DeleteProposal({
    required this.entryKind,
    required this.entryId,
    required this.before,
  });

  final ChatEntryKind entryKind;
  final String entryId;
  final EntryProposal before;

  static DeleteProposal? tryParse(Object? payload) => _read(payload, (p) {
    final kind = p.entryKind('entry_kind');
    return DeleteProposal(
      entryKind: kind,
      entryId: p.get<String>('entry_id'),
      before: p.entry(kind, 'before'),
    );
  });
}

class ReminderProposal extends ChatProposal {
  const ReminderProposal({required this.remindAt, required this.text});

  /// A real instant.
  final DateTime remindAt;
  final String text;

  static ReminderProposal? tryParse(Object? payload) => _read(
    payload,
    (p) => ReminderProposal(
      remindAt: p.instant('remind_at'),
      text: p.get<String>('text'),
    ),
  );
}

/// A link to one of the app's relief exercises.
class ReliefLink extends ChatProposal {
  const ReliefLink({required this.exerciseId});

  /// The id of an exercise in `reliefExercises`.
  final String exerciseId;

  static ReliefLink? tryParse(Object? payload) => _read(payload, (p) {
    final id = p.get<String>('exercise_id');
    if (exerciseIn(reliefExercises, id) == null) {
      throw const FormatException('unknown exercise');
    }
    return ReliefLink(exerciseId: id);
  });
}

/// [read] applied to [payload]; null when [payload] is not a JSON object or
/// [read] finds a field missing or wrongly typed. [lenient]: see
/// [_Payload.lenient].
T? _read<T>(
  Object? payload,
  T Function(_Payload) read, {
  bool lenient = false,
}) {
  try {
    return read(_Payload.of(payload, lenient: lenient));
  } on FormatException {
    return null;
  }
}

/// Strict field access on a payload map: every miss is a
/// [FormatException].
class _Payload {
  const _Payload(this._json, {this.lenient = false});

  factory _Payload.of(Object? json, {bool lenient = false}) {
    if (json is! Map) throw const FormatException('not an object');
    return _Payload(json, lenient: lenient);
  }

  final Map<dynamic, dynamic> _json;

  /// Ranges are not checked: a stored entry, read for display.
  final bool lenient;

  /// The required field [key], of type [T].
  T get<T extends Object>(String key) {
    final value = _json[key];
    if (value is T) return value;
    throw FormatException('bad $key');
  }

  /// The nullable field [key]: null when missing or null, else of type [T].
  T? opt<T extends Object>(String key) {
    final value = _json[key];
    if (value == null || value is T) return value as T?;
    throw FormatException('bad $key');
  }

  /// A required scale from 1 to [max].
  int scale(String key, {required int max}) {
    final value = get<int>(key);
    if (!lenient && (value < 1 || value > max)) {
      throw FormatException('bad $key');
    }
    return value;
  }

  /// A nullable scale from 1 to [max]: null when missing or null.
  int? optScale(String key, {required int max}) =>
      _json[key] == null ? null : scale(key, max: max);

  List<String> strings(String key) => [
    for (final item in get<List<dynamic>>(key))
      item is String ? item : throw FormatException('bad $key'),
  ];

  DateTime wallClock(String key) => wallClockFromWire(get<String>(key));

  DateTime instant(String key) => DateTime.parse(get<String>(key));

  ChatEntryKind entryKind(String key) =>
      ChatEntryKind.fromWire(_json[key]) ?? (throw FormatException('bad $key'));

  /// The stored entry [key] in the shape of [kind], read leniently.
  EntryProposal entry(ChatEntryKind kind, String key) =>
      EntryProposal.tryParse(kind, _json[key], lenient: true) ??
      (throw FormatException('bad $key'));
}
