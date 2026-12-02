import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/home_widget/home_widget_data.dart';
import '../services/home_widget/home_widget_sync.dart';
import 'buddy_provider.dart';
import 'today_provider.dart';

/// Keeps the home-screen widget in step with the Buddy: pushes
/// [HomeWidgetData] whenever the Buddy's status settles to new data (a new
/// entry refreshes it, so does a new day) and on sign-out. Equal data is
/// not pushed twice, nor a status evaluated for another day. Watched once
/// by the app.
final homeWidgetUpdaterProvider = Provider<void>((ref) {
  HomeWidgetData? last;
  void push(BuddyStatus? status) {
    final today = ref.read(todayProvider);
    // Evaluated before midnight: its „today" is yesterday. The new day's
    // evaluation follows.
    final day = status?.day;
    if (day != null && day != today) return;
    final data = HomeWidgetData.from(status, today);
    if (data == last) return;
    last = data;
    ref.read(homeWidgetSyncProvider).push(data);
  }

  ref.listen(buddyProvider, (_, next) {
    if (next.isLoading || next.hasError) return;
    push(next.value);
  }, fireImmediately: true);
});
