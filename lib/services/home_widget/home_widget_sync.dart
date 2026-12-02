import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';

import '../../utils/logger.dart';
import 'home_widget_data.dart';

/// Hands [HomeWidgetData] to the home-screen widgets and asks them to
/// redraw. Never throws: a widget that can't be reached only stays stale.
abstract interface class HomeWidgetSync {
  Future<void> push(HomeWidgetData data);
}

/// [HomeWidgetSync] through the `home_widget` plugin (the App Group
/// `group.com.bellybuddy.bellyBuddy` on iOS, SharedPreferences on Android).
class HomeWidgetPluginSync implements HomeWidgetSync {
  static const appGroupId = 'group.com.bellybuddy.bellyBuddy';
  static const iOSName = 'BellyBuddyWidget';
  static const androidName = 'BellyBuddyWidgetProvider';

  static const _log = AppLogger('HomeWidgetSync');

  bool _grouped = false;

  /// Writes [data] and redraws the widget, unless the store already holds
  /// it (an earlier launch pushed the same) or holds nothing and [data] is
  /// empty (signed out, never signed in on this device).
  @override
  Future<void> push(HomeWidgetData data) async {
    try {
      if (!_grouped) {
        await HomeWidget.setAppGroupId(appGroupId);
        _grouped = true;
      }
      final next = data.toStore();
      final keys = next.keys.toList();
      final stored = await Future.wait([
        for (final k in keys) HomeWidget.getWidgetData<Object>(k),
      ]);
      final unchanged = [
        for (var i = 0; i < keys.length; i++) stored[i] == next[keys[i]],
      ].every((same) => same);
      final neverStored = stored.every((v) => v == null);
      if (unchanged || (neverStored && data.isEmpty)) return;
      await Future.wait([
        for (final e in next.entries)
          HomeWidget.saveWidgetData<Object>(e.key, e.value),
      ]);
      await HomeWidget.updateWidget(iOSName: iOSName, androidName: androidName);
    } catch (e, st) {
      _log.error('Updating the home-screen widget failed', e, st);
    }
  }
}

final homeWidgetSyncProvider = Provider<HomeWidgetSync>(
  (ref) => HomeWidgetPluginSync(),
);
