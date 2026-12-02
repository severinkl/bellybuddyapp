# Home-screen Widget (Stage 2) Implementation Plan

> Refines Tasks W1–W4 of `2026-12-01-streak-cheeky-buddy.md` against the code of 2026-12-02 (develop after v1.12.0).

**Goal:** A 2×2 home-screen widget on iOS and Android: the Buddy (hungry / content / asleep), the flame (lit / ember) with the streak count, „+" opens „Eintragen", the rest opens Home.

**Spec:** `docs/superpowers/specs/2026-12-01-streak-cheeky-buddy-design.md` (Widget row).

## Global Constraints

- App Group `group.com.bellybuddy.bellyBuddy` (already set up in the Apple account, with both App IDs). Extension target `BellyBuddyWidget`, bundle id `com.bellybuddy.bellyBuddy.BellyBuddyWidget`, team `CA978ZD6VZ`.
- Release signing is manual: profiles „Belly Buddy App Store" (app) and „Belly Buddy Widget App Store" (extension); CI secrets `IOS_PROVISIONING_PROFILE_BASE64` and `IOS_WIDGET_PROVISIONING_PROFILE_BASE64`.
- `home_widget` ^0.10.0. German strings. AppTheme/AppConstants rules for Dart. `dart format`, `flutter analyze` clean.

## Design change against the old plan

The old plan pushed the Buddy's mood. The mood depends on the clock (need meters drain, night starts at 22:00), so a pushed mood goes stale while the app sleeps. The app therefore pushes facts and the widget derives the look at render time:

- `streak` (int), `countedDay` (`yyyy-MM-dd` of the last day with an entry or a saved day, or empty), `awakeFrom` / `nightFrom` (minutes, from `DayParts`).
- Widget: `lit = countedDay == today`. Streak shown = `streak` when `countedDay` is today or yesterday, else 0. Buddy = content when lit; else asleep before `awakeFrom` or from `nightFrom`; else hungry.
- The iOS timeline has entries at the next `awakeFrom`, `nightFrom` and midnight; Android sets an exact-free `AlarmManager` update at the next of those.

## Review Focus

1. Signed out → the widget shows the Buddy asleep and no streak (`streak` 0, empty day).
2. App not opened for 3 days → widget shows 0, unlit, hungry/asleep by time.
3. `/widget/log` cold start while signed out → normal auth gate, no crash.
4. Release build archives with the extension signed by its own manual profile.

### Task W1: Widget data from the app

Files: `pubspec.yaml`, `lib/services/home_widget/home_widget_data.dart`, `lib/services/home_widget/home_widget_sync.dart`, `lib/providers/home_widget_provider.dart`, wired in `lib/app.dart`; tests under `test/services/home_widget/` and `test/providers/`.

- `HomeWidgetData({required int streak, required DateTime? countedDay})`, `static HomeWidgetData from(BuddyStatus? s, DateTime today)` (countedDay = today when `todayCounted`, else yesterday when `streak > 0` — a running streak not counted today ends yesterday — else null), `Map<String, Object> toStore()`.
- `widgetBuddyAt(HomeWidgetData d, DateTime now)` → `WidgetBuddy { hungry, content, asleep }` and `widgetStreakAt` — the same rules the native code uses, documented and tested in Dart as the reference.
- `HomeWidgetSync` interface + `HomeWidgetPluginSync` (setAppGroupId, saveWidgetData per key, updateWidget(iOSName: 'BellyBuddyWidget', androidName: 'BellyBuddyWidgetProvider')); failures logged, never thrown.
- `homeWidgetSyncProvider` listens to `buddyProvider` and pushes on each value change (dedup equal data).

### Task W2: Buddy images

`test/tools/render_widget_buddies_test.dart` (skipped unless `RENDER_WIDGET_BUDDIES=1`) renders hungry / happy / asleep via `BuddyPainter` to PNG (480 px) into `ios/BellyBuddyWidget/Assets.xcassets/buddy_*.imageset` and `android/app/src/main/res/drawable-nodpi/widget_buddy_*.png`.

### Task W3: iOS extension

`ios/BellyBuddyWidget/` (SwiftUI `.systemSmall`, `containerBackground`), entitlements on both targets, target added to `Runner.xcodeproj` (embedded in Runner), Release manual signing, `ExportOptions.plist` maps both ids, `deploy.yml` installs both profiles.

### Task W4: Android widget

`BellyBuddyWidgetProvider.kt` (`HomeWidgetProvider`), layout, info xml (2×2, `updatePeriodMillis` 0), manifest receiver, `AlarmManager` (inexact `set`) for the next boundary.

### Task W5: Deep links

URL scheme `bellybuddy` on both platforms; `home_widget` launch URI → `/dashboard` and, for `log`, a one-shot `pendingLogSheetProvider` that the shell consumes to open `showLogSheet` for now.
