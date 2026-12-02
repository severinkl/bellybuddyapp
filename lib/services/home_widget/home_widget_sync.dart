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

  /// Pushes run one after another, so a slow one can't overwrite a newer.
  Future<void> _tail = Future<void>.value();

  /// What this session last wrote (or found stored); null before the first
  /// push read the store.
  Map<String, Object?>? _stored;

  /// Writes [data] and redraws the widget, unless the store already holds
  /// it (an earlier push or launch wrote the same) or holds nothing and
  /// [data] is empty (signed out, never signed in on this device).
  @override
  Future<void> push(HomeWidgetData data) =>
      _tail = _tail.then((_) => _push(data));

  Future<void> _push(HomeWidgetData data) async {
    try {
      if (!_grouped) {
        await HomeWidget.setAppGroupId(appGroupId);
        _grouped = true;
      }
      final next = data.toStore();
      final stored = _stored ??= await _read(next.keys);
      final unchanged = next.entries.every((e) => stored[e.key] == e.value);
      final neverStored = stored.values.every((v) => v == null);
      if (unchanged || (neverStored && data.isEmpty)) return;
      await Future.wait([
        for (final e in next.entries)
          HomeWidget.saveWidgetData<Object>(e.key, e.value),
      ]);
      _stored = next;
      await HomeWidget.updateWidget(iOSName: iOSName, androidName: androidName);
    } catch (e, st) {
      _stored = null; // Unknown now: read again next time.
      _log.error('Updating the home-screen widget failed', e, st);
    }
  }

  Future<Map<String, Object?>> _read(Iterable<String> keys) async {
    final list = keys.toList();
    final values = await Future.wait([
      for (final k in list) HomeWidget.getWidgetData<Object>(k),
    ]);
    return {for (var i = 0; i < list.length; i++) list[i]: values[i]};
  }
}

final homeWidgetSyncProvider = Provider<HomeWidgetSync>(
  (ref) => HomeWidgetPluginSync(),
);
