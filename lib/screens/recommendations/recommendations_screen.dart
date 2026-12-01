import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../utils/error_copy.dart';
import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../models/recommendation.dart';
import '../../providers/plus_provider.dart';
import '../../providers/profile_provider.dart';
import '../../providers/recipe_collection_provider.dart';
import '../../providers/recommendation_index_provider.dart';
import '../../providers/recommendation_provider.dart';
import '../../router/navigation_extensions.dart';
import '../../services/haptic_service.dart';
import '../../services/plus/plus_copy.dart';
import '../../utils/page_controller_utils.dart';
import '../../widgets/common/bb_async_state.dart';
import '../../widgets/common/mascot_image.dart';
import '../../widgets/common/plus_locked_card.dart';
import '../../widgets/common/weekly_tips_switch.dart';
import 'widgets/recommendation_card.dart';
import 'widgets/recommendation_feedback_view.dart';
import 'widgets/recommendation_summary_card.dart';
import '../../widgets/common/bottom_inset_padding.dart';

class RecommendationsScreen extends ConsumerStatefulWidget {
  const RecommendationsScreen({super.key});

  static const emptyStateRefreshKey = Key(
    'recommendations_empty_refresh_button',
  );
  static const previousRecommendationKey = Key('recommendations_previous');
  static const nextRecommendationKey = Key('recommendations_next');
  static Key dotKey(int i) => Key('recommendations_dot_$i');

  @override
  ConsumerState<RecommendationsScreen> createState() =>
      _RecommendationsScreenState();
}

class _RecommendationsScreenState extends ConsumerState<RecommendationsScreen> {
  /// Eagerly constructed in initState (before the PageView mounts) so the
  /// scroll position attaches cleanly on first layout. Creating a
  /// `PageController` during the parent's build and handing it to a
  /// same-build PageView leaves the scroll position in a transitional
  /// state that blocks gesture input until a programmatic page change
  /// forces a re-settle — which presents as "swipe doesn't work until I
  /// tap a chevron once" at cold start.
  late final PageController _controller;

  /// The id of the latest recommendation the controller is currently anchored
  /// to. When a refresh brings a new latest in at index 0, this changes and
  /// we decide whether to re-anchor (see [_maybeAnchor]).
  String? _anchoredLatestId;

  /// The list length at the time of the last anchor. Used to detect whether
  /// the user was sitting on the previous latest when a new one arrives.
  int? _anchoredLength;

  @override
  void initState() {
    super.initState();
    _controller = PageController();
    Future.microtask(() async {
      await ref.read(recommendationProvider.notifier).fetchRecommendations();
      if (!mounted) return;
      // From now on a set that arrives while they are open (a push) is seen
      // too, also one without tips: each newest set once, so a failing mark
      // isn't retried in a loop.
      _markedNewestId = _newestId(ref.read(recommendationProvider));
      ref.listenManual<String?>(recommendationProvider.select(_newestId), (
        _,
        id,
      ) {
        if (id == null || id == _markedNewestId) return;
        _markedNewestId = id;
        unawaited(_markSeen());
      });
      await _markSeen();
    });
  }

  /// The newest set [_markSeen] was called for.
  String? _markedNewestId;

  /// The id of the newest loaded set, with or without tips.
  static String? _newestId(AsyncValue<List<Recommendation>> sets) =>
      sets.value?.firstOrNull?.id;

  /// Marks the shown sets seen.
  Future<void> _markSeen() async {
    if (!mounted) return;
    try {
      await ref.read(recommendationProvider.notifier).markAllAsSeen();
    } catch (_) {
      // Logged by the service; the sets stay new until the next open.
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// On first data-resolve, jump the controller to the latest and seed the
  /// notifier. On refresh with a new latest, only jump if the user was
  /// sitting on the previous latest — otherwise leave them on the page
  /// they were reading (the `listIndex = (length-1) - pageIndex` mapping
  /// means the page they're looking at now shows the same recommendation,
  /// just shifted one slot deeper into the list).
  void _maybeAnchor(List<Recommendation> list) {
    if (list.isEmpty) return;
    final latestId = list.first.id;
    if (latestId == _anchoredLatestId) {
      // Same latest, but a non-latest may have been hidden — keep the
      // recorded length in sync so the next re-anchor sees the right
      // previousLength when the user's page position is compared below.
      _anchoredLength = list.length;
      return;
    }

    final isFirstAnchor = _anchoredLatestId == null;
    final previousLength = _anchoredLength;
    final targetPage = list.length - 1;

    _anchoredLatestId = latestId;
    _anchoredLength = list.length;

    final shouldJump =
        isFirstAnchor ||
        (_controller.hasClients &&
            (_controller.page ?? _controller.initialPage.toDouble()).round() ==
                (previousLength ?? 0) - 1);
    if (!shouldJump) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_controller.hasClients) {
        // `animateToPage` (not `jumpToPage`) — jumpToPage leaves the
        // PageView's scroll physics in a half-initialised state at cold
        // start, where gesture input is not routed until a subsequent
        // animateToPage call forces a re-settle. Symptom: swipe does
        // nothing until the user taps a chevron once. Keep the duration
        // short so the settle is imperceptible but real.
        _controller.animateToPage(
          targetPage,
          duration: const Duration(milliseconds: 50),
          curve: Curves.easeOut,
        );
        // animateToPage fires onPageChanged → notifier gets written.
      } else {
        // Controller didn't attach in time (unusual). Seed directly.
        ref.read(recommendationIndexProvider.notifier).set(targetPage);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(tipSetsProvider);

    ref.listen<int>(recommendationIndexProvider, (_, next) {
      animatePageControllerTo(
        _controller,
        next,
        duration: AppConstants.animNormal,
      );
    });

    return Scaffold(
      appBar: AppBar(
        leading: const _DashboardBackButton(),
        title: const _RecommendationsTitle(),
        actions: const [
          _ChevronAction(_ChevronDirection.previous),
          _ChevronAction(_ChevronDirection.next),
          SizedBox(width: AppConstants.spacingXs),
        ],
      ),
      body: state.when(
        loading: () =>
            const BbLoadingState(message: 'Analysiere deine Daten...'),
        error: (e, _) => ListView(
          children: [
            SizedBox(height: MediaQuery.sizeOf(context).height * 0.2),
            BbErrorState(
              message: ErrorCopy.loadFailed('Deine Tipps', plural: true),
              onRetry: () => ref
                  .read(recommendationProvider.notifier)
                  .fetchRecommendations(),
            ),
          ],
        ),
        data: (recommendations) {
          if (recommendations.isEmpty) return _buildEmptyState();
          _maybeAnchor(recommendations);
          return _SwipeLayout(
            recommendations: recommendations,
            controller: _controller,
          );
        },
      ),
    );
  }

  Widget _buildEmptyState() {
    // While Plus is locked no new sets come: the way to Plus instead.
    final locked = ref.watch(plusLockedProvider);
    return ListView(
      children: [
        SizedBox(height: MediaQuery.sizeOf(context).height * 0.2),
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const MascotImage(
                assetPath: AppConstants.mascotHappy,
                width: AppConstants.mascotSizeMd,
                height: AppConstants.mascotSizeMd,
              ),
              AppConstants.gap16,
              if (locked)
                const Padding(
                  padding: AppConstants.paddingMd,
                  child: PlusLockedCard(
                    title: PlusCopy.tipsTitle,
                    line: PlusCopy.tipsLine,
                  ),
                )
              else
                _emptyTipsNote(),
              AppConstants.gap16,
              // The free first tip may still be on its way.
              Center(child: _refreshButton()),
            ],
          ),
        ),
      ],
    );
  }

  /// What the empty screen says about the weekly tips: they are off (with
  /// the switch), or when they come. Nothing while the switch is unknown
  /// (the profile is loading or failed to load).
  Widget _emptyTipsNote() {
    final enabled = ref.watch(weeklyTipsEnabledProvider);
    if (enabled == null) return const SizedBox.shrink();
    final off = !enabled;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppConstants.spacingXl),
      child: Column(
        children: [
          Text(
            off ? _weeklyTipsOff : _weeklyTipsOn,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: AppTheme.fontSizeBodyLG,
              color: AppTheme.mutedForeground,
            ),
          ),
          if (off) ...[AppConstants.gap16, const WeeklyTipsSwitch()],
        ],
      ),
    );
  }

  static const _weeklyTipsOff =
      'Wöchentliche Tipps sind aus. Schalte sie ein, dann bekommst du jeden '
      'Montag 2–3 Tipps.';
  static const _weeklyTipsOn =
      'Deine Tipps kommen jeden Montag, sobald du in der Woche mindestens 5 '
      'Mahlzeiten eingetragen hast.';

  Widget _refreshButton() => TextButton.icon(
    key: RecommendationsScreen.emptyStateRefreshKey,
    onPressed: () =>
        ref.read(recommendationProvider.notifier).fetchRecommendations(),
    icon: const Icon(Icons.refresh, size: AppConstants.iconSizeSm),
    label: const Text('Aktualisieren'),
  );
}

/// AppBar title — watches both providers so the position updates as the
/// user swipes. Kept as its own ConsumerWidget so page changes rebuild just
/// the title, not the whole outer Scaffold.
class _RecommendationsTitle extends ConsumerWidget {
  const _RecommendationsTitle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recs = ref
        .watch(tipSetsProvider)
        .maybeWhen(data: (r) => r, orElse: () => const <Recommendation>[]);

    if (recs.isEmpty) return const Text('Tipps');
    final rawIndex = ref.watch(recommendationIndexProvider);
    // Clamp against the current list length: when the user hides the
    // currently-viewed recommendation, the list shrinks below the raw
    // index for a frame before the post-frame animateToPage +
    // onPageChanged cycle brings the notifier back in range.
    final displayIndex = rawIndex.clamp(0, recs.length - 1);
    // pageIndex 0 = oldest; pageIndex total-1 = latest. The list is
    // newest-first, so convert to the matching list index.
    final listIndex = (recs.length - 1) - displayIndex;
    final position = RecommendationLabels.positionLabel(
      displayIndex,
      recs.length,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          recs[listIndex].weekLabel ?? 'Tipps',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        if (position != null)
          Text(
            position,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.captionMutedStyle,
          ),
      ],
    );
  }
}

enum _ChevronDirection { previous, next }

class _ChevronAction extends ConsumerWidget {
  const _ChevronAction(this.direction);

  final _ChevronDirection direction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recs = ref
        .watch(tipSetsProvider)
        .maybeWhen(data: (r) => r, orElse: () => const <Recommendation>[]);
    if (recs.isEmpty) {
      // No recs — collapse the action slot so the AppBar title can center.
      return const SizedBox.shrink();
    }
    final rawIndex = ref.watch(recommendationIndexProvider);
    final currentIndex = rawIndex.clamp(0, recs.length - 1);
    final isPrev = direction == _ChevronDirection.previous;
    final disabled = isPrev
        ? currentIndex == 0
        : currentIndex == recs.length - 1;
    return IconButton(
      key: isPrev
          ? RecommendationsScreen.previousRecommendationKey
          : RecommendationsScreen.nextRecommendationKey,
      icon: Icon(isPrev ? Icons.chevron_left : Icons.chevron_right),
      tooltip: isPrev ? 'Vorherige' : 'Nächste',
      onPressed: disabled
          ? null
          : () {
              HapticService.light();
              ref
                  .read(recommendationIndexProvider.notifier)
                  .set(currentIndex + (isPrev ? -1 : 1));
            },
    );
  }
}

/// Separate widget so `ref.watch(recommendationIndexProvider)` rebuilds only
/// this subtree on page change — not the whole screen (AppBar + state.when).
class _SwipeLayout extends ConsumerWidget {
  const _SwipeLayout({required this.recommendations, required this.controller});

  final List<Recommendation> recommendations;
  final PageController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rawIndex = ref.watch(recommendationIndexProvider);
    // Clamp against the list: if the user just hid the currently-viewed
    // recommendation, the list shrunk and the notifier's raw value may
    // point past the new end. See `_RecommendationsTitle` for the rationale.
    final currentIndex = rawIndex.clamp(0, recommendations.length - 1);

    // If the raw notifier value was out of bounds, schedule a write-back so
    // the controller's ref.listen animates the PageView to a valid page on
    // the next frame. Avoids a stuck "controller at page N but list only
    // has N items" after a hide. Idempotent: the next rebuild sees
    // rawIndex == currentIndex and skips scheduling a second callback.
    if (rawIndex != currentIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        ref.read(recommendationIndexProvider.notifier).set(currentIndex);
      });
    }

    return Column(
      children: [
        if (recommendations.length > 1 && recommendations.length <= _maxDots)
          _PageDots(count: recommendations.length, current: currentIndex),
        Expanded(
          child: PageView.builder(
            controller: controller,
            itemCount: recommendations.length,
            onPageChanged: (index) {
              HapticService.light();
              ref.read(recommendationIndexProvider.notifier).set(index);
            },
            itemBuilder: (context, pageIndex) {
              // pageIndex 0 = oldest; pageIndex length-1 = latest.
              // Our list from the provider is newest-first, so convert.
              final listIndex = (recommendations.length - 1) - pageIndex;
              return _RecommendationPage(
                recommendation: recommendations[listIndex],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Above this many sets the dots are left out.
const _maxDots = 8;

/// One dot per set, the current one wider.
class _PageDots extends StatelessWidget {
  const _PageDots({required this.count, required this.current});

  final int count;
  final int current;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppConstants.spacingSm),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < count; i++)
              AnimatedContainer(
                key: RecommendationsScreen.dotKey(i),
                duration: AppConstants.animNormal,
                margin: const EdgeInsets.symmetric(
                  horizontal: AppConstants.spacingXs / 2,
                ),
                width: i == current
                    ? AppConstants.progressDotActiveWidth
                    : AppConstants.progressDotSize,
                height: AppConstants.progressDotSize,
                decoration: BoxDecoration(
                  color: i == current ? AppTheme.foreground : AppTheme.border,
                  borderRadius: BorderRadius.circular(AppConstants.radiusFull),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Leading back button: icon-only inside a subtle tonal pill.
/// The pill surface is what distinguishes this from the bare chevron
/// `IconButton`s in the AppBar actions slot.
class _DashboardBackButton extends StatelessWidget {
  const _DashboardBackButton();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: IconButton(
        onPressed: () => context.popOrGoDashboard(),
        icon: const Icon(Icons.arrow_back_ios_new),
        iconSize: AppConstants.iconSizeSm,
        tooltip: 'Zurück',
        style: IconButton.styleFrom(
          backgroundColor: AppTheme.muted,
          foregroundColor: AppTheme.foreground,
        ),
      ),
    );
  }
}

class _RecommendationPage extends ConsumerWidget {
  const _RecommendationPage({required this.recommendation});

  final Recommendation recommendation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final letter = recommendation.isLetter;
    final plusLocked = ref.watch(plusLockedProvider);
    return RefreshIndicator(
      color: AppTheme.primary,
      // The tips, and a collection that failed to load: its recipe links
      // show only once it has.
      onRefresh: () => Future.wait([
        ref.read(recommendationProvider.notifier).fetchRecommendations(),
        if (ref.read(recipeCollectionProvider).hasError)
          ref.read(recipeCollectionProvider.notifier).refresh(),
      ]),
      child: BottomInsetPadding(
        padding: AppConstants.paddingMd,
        builder: (context, padding) => ListView(
          padding: padding,
          children: [
            RecommendationSummaryCard(recommendation: recommendation),
            AppConstants.gap20,
            const Text(
              'Tipps',
              style: TextStyle(
                fontSize: AppTheme.fontSizeTitle,
                fontWeight: FontWeight.w600,
                color: AppTheme.foreground,
              ),
            ),
            AppConstants.gap12,
            // A letter's focus comes first, with its label.
            for (final (i, item) in recommendation.itemsFocusFirst.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: AppConstants.spacing10),
                child: RecommendationCard(item: item, focus: letter && i == 0),
              ),
            AppConstants.gap16,
            RecommendationFeedbackView(recommendation: recommendation),
            AppConstants.gap24,
            // Received sets stay readable; new ones need Plus.
            if (plusLocked) ...[
              const PlusLockedCard(
                title: PlusCopy.tipsTitle,
                line: PlusCopy.tipsLine,
              ),
              AppConstants.gap24,
            ],
          ],
        ),
      ),
    );
  }
}
