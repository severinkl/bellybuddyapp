import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../repositories/entry_repository.dart';
import '../utils/date_format_utils.dart';
import 'auth_provider.dart';
import 'buddy_provider.dart';
import 'diary_provider.dart';

/// The user's latest local day with an entry, today or before (a share
/// shows nothing logged for after today), and its entries.
typedef SharePreviewDay = ({DateTime day, List<DiaryEntry> entries});

/// The day „So sieht es deine Berater:in" shows: the latest one with an
/// entry of any kind, read with the app's own queries (the latest entry
/// before tomorrow, then the Tagebuch's day). Null without any entry or
/// signed out.
final sharePreviewDayProvider = FutureProvider.autoDispose<SharePreviewDay?>((
  ref,
) async {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return null;
  final today = startOfDay(ref.read(buddyClockProvider)());
  final latest = await ref
      .read(entryRepositoryProvider)
      .fetchLatestBefore(
        userId: userId,
        before: addDays(today, 1),
        withToilet: true,
      );
  if (!ref.mounted) return null;
  final at = latest.latest;
  if (at == null) return null;
  final day = startOfDay(at);
  final entries = await ref.read(diaryEntriesProvider(day).future);
  return (day: day, entries: entries);
});
