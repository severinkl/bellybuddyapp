import 'package:material_ui/material_ui.dart';

class AppConstants {
  AppConstants._();

  // Share of the screen height a scrolling list may take beside other content.
  static const double listMaxHeightFraction = 0.3;

  // Spacing
  static const double spacing2 = 2.0;
  static const double spacingXs = 4.0;
  static const double spacing6 = 6.0;
  static const double spacingSm = 8.0;
  static const double spacing10 = 10.0;
  static const double spacing12 = 12.0;
  static const double spacing14 = 14.0;
  static const double spacingMd = 16.0;
  static const double spacing20 = 20.0;
  static const double spacingLg = 24.0;
  static const double spacingXl = 32.0;
  static const double spacingXxl = 48.0;

  /// The scroll padding of a text field with a hint line under it: below
  /// the caret it scrolls the field's bottom, the hint and a margin clear
  /// of the keyboard (the default 20 can leave the hint cut off).
  static const EdgeInsets fieldWithHintScrollPadding = EdgeInsets.fromLTRB(
    spacing20,
    spacing20,
    spacing20,
    72,
  );

  // Spacing widgets
  static const gap4 = SizedBox(height: 4);
  static const gap6 = SizedBox(height: 6);
  static const gap8 = SizedBox(height: 8);
  static const gap10 = SizedBox(height: 10);
  static const gap12 = SizedBox(height: 12);
  static const gap16 = SizedBox(height: 16);
  static const gap20 = SizedBox(height: 20);
  static const gap24 = SizedBox(height: 24);
  static const gap32 = SizedBox(height: 32);

  // Common padding
  static const paddingSm = EdgeInsets.all(8);
  static const paddingMd = EdgeInsets.all(16);
  static const paddingLg = EdgeInsets.all(24);

  // Icon badge sizes
  static const double iconBadgeXs = 32.0;
  static const double iconBadgeSm = 40.0;
  static const double iconBadgeMd = 44.0;
  static const double iconBadgeLg = 48.0;
  static const double iconBadgeXl = 56.0;

  /// The smallest tap target (Android's 48 dp; covers Apple's 44 pt).
  static const double minTapTarget = 48.0;

  /// The text scale an AppBar title is clamped to by the AppBar itself.
  static const double appBarTitleMaxTextScale = 1.34;

  /// Vertical padding around a multi-line AppBar title.
  static const double appBarTitlePaddingV = 8.0;
  static const Size minTapSize = Size(minTapTarget, minTapTarget);

  /// The product scanner's preview: width to height, and the frame's inset
  /// (wide and low like a barcode, clear of the hint line at the bottom).
  static const double scannerAspectRatio = 4 / 3;
  static const EdgeInsets scanFrameInset = EdgeInsets.fromLTRB(
    spacingXl,
    spacingXl,
    spacingXl,
    spacingXxl + spacingMd,
  );

  /// The relief breathing pacer's circle: smallest (empty lungs) and
  /// largest (full) diameter.
  static const double reliefPacerMin = 120.0;
  static const double reliefPacerMax = 220.0;

  /// How long the pacer's circle takes to follow one second of breath.
  static const Duration reliefPacerTick = Duration(seconds: 1);

  /// The height of the Buddy on top of the relief list and on its done
  /// view.
  static const double reliefBuddyHeight = 160.0;

  /// The relief player's total progress bar.
  static const double reliefProgressHeight = 4.0;

  /// The smallest tap target on Home.
  static const double homeTapTarget = 48.0;

  /// The band above Home's ring that the Buddy's bubble and the streak
  /// flame's tips may rise into.
  static const double homeHeadroom = 48.0;

  /// The share form's period timeline: the bar's height, and how much of
  /// it a rolling window of 14 or 30 days fills („Alles" fills it all).
  static const double shareTimelineHeight = 28.0;
  static const double shareTimelineFraction14 = 0.4;
  static const double shareTimelineFraction30 = 0.7;

  // Border radius
  static const double radiusXs = 4.0;
  static const double radiusSm = 8.0;
  static const double radiusIcon = 10.0;
  static const double radiusMd = 12.0;
  static const double radiusPill = 14.0;
  static const double radiusLg = 16.0;
  static const double radiusRound = 20.0;
  static const double radiusXl = 24.0;
  static const double radiusFull = 100.0;

  // Border widths
  static const double borderWidthSm = 0.5;
  static const double borderWidthDefault = 1.0;
  static const double borderWidthMd = 1.5;
  static const double borderWidthLg = 2.0;

  // Dashed outlines
  static const double dashLength = 6.0;
  static const double dashGap = 4.0;

  // Slider: the thumb's radius (BbSlider's knob and its hidden stand-in)
  static const double sliderThumbRadius = 14.0;

  // Drag handle
  static const double dragHandleWidth = 40.0;
  static const double dragHandleHeight = 4.0;
  static const double dragHandleRadius = 2.0;

  // Buddy speech bubble (comic style): the slot above the Buddy (two lines
  // plus tail and shadow), the bubble's widest width and its line limit
  static const double buddyBubbleHeight = 76.0;
  static const double buddyBubbleMaxWidth = 280.0;
  static const int buddyBubbleMaxLines = 4;

  // Its tail (base width, length), the side tail's middle below the
  // bubble's top, and the flat shadow's offset
  static const double buddyBubbleTailBase = 24.0;
  static const double buddyBubbleTailLength = 12.0;
  static const double buddyBubbleSideTailTop = 34.0;
  static const Offset buddyBubbleShadowOffset = Offset(3, 4);

  // Home's bubble, floating over the Buddy's head in the ring: its widest
  // width at the base text size, wider with large text (the ring's middle
  // is narrower; it may cover the top needs)
  static const double buddyBubbleOverlayMaxWidth = 200.0;

  // Typewriter reveal: per character, at most this long in total
  static const Duration buddyBubbleCharDelay = Duration(milliseconds: 30);
  static const Duration buddyBubbleTypeMax = Duration(milliseconds: 1200);

  // Streak chip and badge pop / goal sheet
  static const double streakPopScale = 1.25;
  static const double streakSheetBuddyHeight = 220.0;

  // A Buddy sheet's Buddy on a short screen (below this height), so both
  // its buttons stay on screen without scrolling
  static const double buddyAskSheetCompactBelow = 700.0;
  static const double buddyAskSheetCompactHeight = 140.0;

  /// The Buddy's height on the „Muster frei!" page.
  static const double patternsUnlockedBuddyHeight = 220.0;

  // Streak week row (Mo–So): day circle
  static const double streakWeekDaySize = 36.0;

  // The drawn streak flame: its height in the streak moment and a week
  // row's day; the ignite's burst, the ember's
  // breathing and the lit flame's sparks; its glow and sparks only from
  // this height up (smaller, they would only smudge)
  static const double streakFlameMomentHeight = 72.0;
  static const double streakFlameMarkHeight = 20.0;
  static const Duration streakFlameIgnite = Duration(milliseconds: 750);

  /// A week row's day that becomes active while shown pops: from this
  /// scale over a peak back to full size.
  static const Duration streakWeekPop = Duration(milliseconds: 450);
  static const double streakWeekPopFrom = 0.6;
  static const double streakWeekPopPeak = 1.1;

  // The streak celebration's entrance, from the page's first frame: the
  // flame ignites (and the Buddy jumps), the headline's count ticks on,
  // today's day fills, the Buddy speaks, the button shows.
  static const Duration streakCelebrationIgniteAt = Duration(
    milliseconds: 1000,
  );
  static const Duration streakCelebrationCountAt = Duration(milliseconds: 1600);
  static const Duration streakCelebrationWeekAt = Duration(milliseconds: 2300);
  static const Duration streakCelebrationLineAt = Duration(milliseconds: 2700);
  static const Duration streakCelebrationButtonAt = Duration(
    milliseconds: 3500,
  );

  /// One full turn of the celebration's light rays.
  static const Duration streakCelebrationRaysTurn = Duration(seconds: 24);

  /// The rays fading in as the flame ignites.
  static const Duration streakCelebrationRaysFade = Duration(milliseconds: 600);

  /// The headline's count ticking over.
  static const Duration streakCelebrationCountSwitch = Duration(
    milliseconds: 450,
  );

  /// The button fading in.
  static const Duration streakCelebrationButtonFade = Duration(
    milliseconds: 400,
  );

  /// The celebration's Buddy-and-flame stage: at most this tall, and at
  /// most this share of the page's height (short phones).
  static const double streakCelebrationStageMaxDiameter = 330.0;
  static const double streakCelebrationStageHeightFactor = 0.42;

  /// Room above the stage, for the flame's tips and his bubble; at most
  /// this share of the page's height.
  static const double streakCelebrationTopInset = 110.0;
  static const double streakCelebrationTopInsetFactor = 0.13;

  /// The rays' disc: how far it reaches past each side of the page, how
  /// far above it it starts, its size, how opaque it shows and the angle
  /// of one ray plus its gap.
  static const double streakCelebrationRaysOverhang = 220.0;
  static const double streakCelebrationRaysRise = 260.0;
  static const double streakCelebrationRaysSize = 820.0;
  static const double streakCelebrationRaysOpacity = 0.5;
  static const double streakCelebrationRayAngle = 0.349; // π / 9

  /// The background glow's centre (an `Alignment` y) and radius.
  static const double streakCelebrationGlowY = -0.45;
  static const double streakCelebrationGlowRadius = 1.1;

  /// How long the settled stack waits before it shows a pending
  /// celebration: a closing tracker or sheet finishes popping first.
  static const Duration streakCelebrationSettle = Duration(milliseconds: 400);

  /// How often a pending celebration that may not show yet looks again
  /// (a sheet closing over another tab tells nobody).
  static const Duration streakCelebrationRepoll = Duration(seconds: 2);

  /// The streak-lost page's smoke wisp: its height, width (per its
  /// height), stroke, one rise (it loops), how far it climbs while it
  /// fades and how far it sways (per its size), and how opaque it gets.
  static const double smokeWispHeight = 140.0;
  static const double smokeWispWidthFactor = 0.32;
  static const double smokeWispStroke = 3.0;
  static const Duration smokeWispRise = Duration(milliseconds: 3200);
  static const double smokeWispClimb = 0.25;
  static const double smokeWispSway = 0.18;
  static const double smokeWispOpacity = 0.7;

  /// The wisp's height on the streak-lost stage, per the stage's diameter
  /// (so it shrinks with the Buddy on small phones).
  static const double smokeWispPerStage = 0.42;

  /// How long Home waits for „Dein Verlauf" (the record) before it opens
  /// the streak-lost page without it.
  static const Duration streakLostProgressWait = Duration(seconds: 2);

  /// Where the wisp's foot stands on the streak-lost stage: beside the
  /// Buddy, right of his centre (per his width), above his foot (per his
  /// height), so it rises next to him from the ember behind him.
  static const double smokeWispSideShift = 0.3;
  static const double smokeWispFootRise = 0.3;
  static const Duration streakFlameBreath = Duration(milliseconds: 2800);
  static const Duration streakFlameSparks = Duration(milliseconds: 1600);
  static const double streakFlameGlowMinHeight = 40.0;

  // A streak goal's row in the goal list
  static const double streakGoalRowHeight = 56.0;

  // The Eintragen sheet's option height and its sticker icon; the diary's
  // empty-day Buddy
  static const double logSheetOptionHeight = 96.0;
  static const double logSheetIconSize = 40.0;

  /// The Eintragen sheet's full-width „Notiz" row under the grid.
  static const double logSheetRowHeight = 64.0;
  static const double diaryEmptyBuddySize = 96.0;

  /// The Buddy chat: the small Buddy in the header, the large one above
  /// the opener of an empty chat and the one of a closed chat (off, or
  /// waiting for consent).
  static const double chatHeaderBuddySize = 40.0;
  static const double chatHeroBuddyHeight = 140.0;
  static const double chatGateBuddyHeight = 120.0;

  /// A chat bubble's widest share of the list's width.
  static const double chatBubbleMaxWidthFactor = 0.84;

  /// The input field's tallest growth, in lines.
  static const int chatInputMaxLines = 5;

  /// How close to the end (px) the list still counts as at the newest
  /// message: new content scrolls into view only from there.
  static const double chatFollowThreshold = 48.0;

  /// The photo above the input (square) and in a user's bubble (width).
  static const double chatPhotoPreviewSize = 64.0;
  static const double chatPhotoBubbleWidth = 160.0;

  /// The loading skeleton's bubble heights.
  static const double chatSkeletonBubbleHeight = 56.0;

  /// The reminders page's loading skeleton: the height of a row.
  static const double reminderSkeletonRowHeight = 64.0;

  /// The listening mic button's pulse: a ring grows to this many times the
  /// button while it fades out, once per period.
  static const double chatMicPulseScale = 1.5;
  static const Duration chatMicPulse = Duration(milliseconds: 1400);

  // Reminder step: the notification preview's corner radius and app icon,
  // the example week's label column and dots
  static const double notificationPreviewRadius = 20.0;
  static const double notificationPreviewIconSize = 22.0;
  static const double reminderExampleLabelWidth = 112.0;
  static const double reminderExampleDotSize = 16.0;

  /// How long „Kopiert“ replaces „Kopieren“ after a copy.
  static const Duration copiedLabelDuration = Duration(seconds: 2);

  /// Need meters (tunable): how long awake time drains each need from full
  /// (the night pause is in DayParts), and the levels. The floor keeps a
  /// meter from ever looking empty; low and high split the meter's mood
  /// colours.
  static const Duration careFoodDrain = Duration(hours: 5);
  static const Duration careDrinkDrain = Duration(hours: 3);
  static const Duration careGutFeelingDrain = Duration(hours: 24);
  static const double careMeterFloor = 0.15;
  static const double careMeterLow = 0.35;
  static const double careMeterHigh = 0.7;

  /// How far ahead of now an entry's time may be (clock drift, a picker
  /// minute) before it counts as in the future.
  static const Duration futureEntryTolerance = Duration(minutes: 5);

  /// A need meter's ring thickness, as a share of its diameter.
  static const double careMeterStrokeShare = 0.085;

  /// The share of a need meter its sticker icon takes.
  static const double careMeterIconShare = 0.5;

  // Dashboard care ring: its diameter (at most this, this share of the
  // width and of the screen height, at least the minimum) and the Buddy's
  // box inside it
  static const double careRingMaxDiameter = 260.0;
  static const double careRingMinDiameter = 170.0;
  static const double careRingWidthFactor = 0.72;
  static const double careRingHeightFactor = 0.3;
  static const double careRingBuddyFactor = 0.74;

  // Its need bubbles: a bubble's meter (this share of the ring's diameter,
  // within min and max), the bubble's width, the next need's glow around
  // its meter (also the margin of each bubble's tap area) and its pulse
  static const double careMeterFactor = 0.27;
  static const double careMeterMinSize = 48.0;
  static const double careMeterMaxSize = 72.0;
  static const double careNeedWidth = 88.0;
  static const double careNeedGlow = 5.0;
  static const Duration careNeedPulse = Duration(milliseconds: 1400);

  // Home's streak flame behind the Buddy: how far its tips rise above his
  // head by its tier (per his height; a one-line bubble of his still
  // covers them, flicker included), how far right of his foot it burns
  // (per his height), how far its base sits below his feet (per side of
  // his square), how opaque it is as an ember, lit and blazing („lodert"),
  // and its blur
  static const double homeFlameRiseSmall = 0.17;
  static const double homeFlameRiseMedium = 0.19;
  static const double homeFlameRiseLarge = 0.21;
  static const double homeFlameRiseBlazing = 0.23;
  static const double homeFlameOffset = 0.04;
  static const double homeFlameBelowFeet = 0.02;
  static const double homeFlameEmberOpacity = 0.95;
  static const double homeFlameLitOpacity = 0.85;
  static const double homeFlameBlazingOpacity = 0.9;
  static const double homeFlameBlur = 1.0;

  // „Dein Streak" sheet: the goal progress bar
  static const double streakProgressHeight = 10.0;

  // Home's insight card: its progress bars
  static const double insightProgressHeight = 7.0;

  // Muster page: how blurred the locked state's sample preview is
  static const double patternsPreviewBlur = 5.0;

  // „Dein Verlauf": a day cell's height, the dot of a day logged without
  // a gut feeling, and the empty state's Buddy
  static const double progressDayCellHeight = 24.0;
  static const double progressWeekLabelWidth = 72.0;
  static const double progressEmptyRunIconSize = 14.0;
  static const double daySwatchSize = 16.0;
  static const double progressEmptyBuddySize = 120.0;

  // „Dein Verlauf": the week columns' height, and the streak card's flame
  static const double progressColumnsHeight = 170.0;
  static const double progressStreakFlameSize = 28.0;

  // Verträglichkeits-Test: a test day's dot and its marker for a day that
  // was not kept („nicht eingehalten" / „nicht gegessen")
  static const double testDayDotSize = 32.0;
  static const double testDayMarkerSize = 10.0;

  // Home's test card: a test day's dot (no icon, so smaller)
  static const double testDayHomeDotSize = 20.0;

  // „Beschwerden pro Woche": a symptom's bar row, the gap between its bars,
  // the hollow marker of a week without means (and its outline), the least
  // height of a bar so a mean of 1 stays visible
  static const double progressTrendRowHeight = 48.0;
  static const double progressTrendBarGap = 4.0;
  static const double progressTrendMarkerSize = 8.0;
  static const double progressTrendMarkerStroke = 1.5;
  static const double progressTrendStubHeight = 3.0;

  // „Deine Belohnungen": a row's day circle
  static const double journeyRewardDaySize = 44.0;

  // Entdecken: a recipe card's width in the Meine Rezepte row
  static const double discoverRecipeCardWidth = 148.0;

  // Entdecken: the zen Buddy on the Ruhe-für-den-Bauch card
  static const double discoverReliefBuddySize = 44.0;

  // Rezepte: a recipe page's and a card's picture (width / height), a list
  // row's thumbnail, an ingredient line's mark and amount column, and the
  // most steps and characters a recipe's steps may have
  static const double recipePageImageAspect = 16 / 9;
  static const double recipeCardImageAspect = 1.1;

  /// Meine Rezepte: a card's width / its least height in the two-column grid.
  static const double recipeGridCardAspect = 0.78;
  static const double recipeListThumbSize = 88.0;
  static const double recipeMarkSize = 24.0;
  static const double recipeNeutralDotSize = 6.0;
  static const double recipeAmountWidth = 96.0;
  static const int recipeStepsMax = 50;
  static const int recipeStepsMaxChars = 20000;

  /// Core's limit on an own recipe's amounts, all together.
  static const int recipeAmountsMaxChars = 5000;

  // The „geändert" legend's swatch above a recipe's changed steps
  static const double recipeChangedSwatchWidth = 16.0;
  static const double recipeChangedSwatchHeight = 10.0;

  // „Für mich anpassen": the Buddy's stage (bubble slot + Buddy) while he
  // asks or works, and his height beside his note or a failure
  static const double adaptBuddyStageHeight = 260.0;
  static const double adaptBuddyBesideHeight = 88.0;

  /// Entdecken: how many recipes „Für dich" shows.
  static const int recipeForYouCount = 3;

  /// Tipps: the thumbnail of a Tausch-Tipp's matching recipe.
  static const double tipRecipeThumbSize = 40.0;

  // Wissen: an article's square thumbnail
  static const double knowledgeThumbSize = 64.0;

  // Ich: the Buddy in the header
  static const double meBuddySize = 112.0;

  // Buddy reaction on the tracker success screens (bubble slot + Buddy),
  // and the least he is drawn tall in a short slot (the bubble yields)
  static const double buddyReactionSize = 220.0;

  // An empty list's mascot (Meine Rezepte)
  static const double emptyStateMascotSize = 128.0;
  static const double buddyReactionMinHeight = 24.0;

  // With room to spare (the Buddy still at least [buddyReactionRoomyBuddy]
  // tall) the reaction's bubble slot holds three lines (a meal analysis'
  // line of up to 90 characters) instead of [buddyBubbleHeight]'s two
  static const double buddyReactionTallBubbleHeight = 96.0;
  static const double buddyReactionRoomyBuddy = 96.0;

  // The success page's charging circle: at most this size and this share
  // of the page's slot for it, how long it charges and how it eases
  static const double careChargeSize = 120.0;
  static const double careChargeHeightShare = 0.3;
  static const Duration careChargeDuration = Duration(milliseconds: 2000);
  static const Curve careChargeCurve = Curves.easeOut;

  /// The least a success page's hero (illustration) gets when the page's
  /// texts need more than the screen (large text): the page then scrolls.
  static const double successHeroMinHeight = 160.0;

  // Buddy onboarding (/buddy-onboarding): stage (bubble slot + Buddy) and
  // progress dots
  static const double buddyOnboardingStageHeight = 240.0;
  // … and on steps with little content below him (intro, first meal,
  // streak moment) a bigger one
  static const double buddyOnboardingHeroStageHeight = 340.0;
  // … and on steps with nothing below him (intro, first meal) he grows into
  // the free height up to this, centred in it
  static const double buddyOnboardingHeroStageMaxHeight = 460.0;
  static const double progressDotSize = 8.0;
  static const double progressDotActiveWidth = 24.0;

  /// The first-patterns journey's dots: a dot, the Bauchgefühl pip under
  /// it, the still Buddy over the row, the track line, and a new dot's bump.
  static const double journeyDotSize = 22.0;
  static const double journeyPipSize = 7.0;
  static const double journeyBuddyHeight = 34.0;
  static const double journeyTrackHeight = 3.0;
  static const Duration journeyDotBump = Duration(milliseconds: 900);

  /// The Muster countdown's day boxes (page, and the compact Home teaser),
  /// how a check draws itself, how long until the next box's check starts,
  /// today's pulse loop, and the Buddy beside the page's title.
  static const double countdownBoxSize = 38.0;
  static const double countdownBoxSizeCompact = 24.0;
  static const double countdownBuddySize = 64.0;

  /// The check's corners as fractions of the box, its stroke as a fraction
  /// of the box (at least the min).
  static const List<Offset> countdownCheckPoints = [
    Offset(0.26, 0.52),
    Offset(0.43, 0.69),
    Offset(0.74, 0.34),
  ];
  static const double countdownCheckStrokeFraction = 0.09;
  static const double countdownCheckMinStroke = 2.0;
  static const double countdownPulseScale = 1.12;
  static const Duration countdownCheckDraw = Duration(milliseconds: 300);
  static const Duration countdownCheckStagger = Duration(milliseconds: 120);
  static const Duration countdownPulse = Duration(milliseconds: 1100);

  // Registration wizard: above every step a header with the Buddy on the
  // left (this wide; his height follows) and his bubble on the right; with
  // the keyboard open a compact header (the Buddy this tall). Below it a
  // step keeps at least the min height (on shorter screens the host
  // scrolls instead). The min height leaves a 393×852 phone with the
  // keyboard open a fixed header: a field scrolled into view never pushes
  // the Buddy's bubble off the top.
  static const double buddyWizardBuddyWidth = 124.0;
  static const double buddyWizardCompactSize = 72.0;
  static const double buddyWizardCompactHeaderHeight = 100.0;
  static const double buddyWizardMinStepHeight = 220.0;

  // Padding of a wizard step below the header
  static const wizardStepPadding = EdgeInsets.fromLTRB(
    spacingLg,
    spacingSm,
    spacingLg,
    spacingMd,
  );

  // Scroll clearance (space below content to clear fixed bottom bars)
  static const double bottomBarClearance = 128.0;

  // Image sizes
  static const double mealImageHeight = 180.0;
  static const double mascotSizeSm = 80.0;
  static const double mascotSizeMd = 96.0;
  static const double mascotSizeLg = 160.0;
  static const double splashLogoSize = 96.0;

  // Divider
  static const double dividerThickness = 0.5;

  // Opacity
  static const double disabledOpacity = 0.4;

  /// The picture of an alternative that does not fit („Passt nicht für
  /// mich"); its name stays readable.
  static const double skippedAlternativeOpacity = 0.45;

  // Alternative tiles in the suggestion detail
  static const double alternativeTileWidth = 80.0;
  static const double alternativeTileHeight = 100.0;
  static const double alternativeTileImage = 56.0;

  // Spinner
  static const double spinnerSize = 20.0;

  /// The ingredient search starts from this many letters (trimmed): „Ei" is
  /// a food.
  static const int ingredientSearchMinChars = 2;

  // Recommendation dislike comment — cap to keep DB rows sane; the label
  // counter doubles as a visible limit so the user isn't surprised.
  static const int dislikeCommentMaxLength = 1000;

  /// Longest chat message, in code points (contract: 4000 after trimming).
  static const int chatMessageMaxLength = 4000;

  /// From this many code points on, the chat input shows its counter.
  static const int chatMessageCounterFrom = 3600;

  /// Longest comment of a reported Buddy reply (contract: 2000).
  static const int chatReportCommentMaxLength = 2000;

  /// Longest feedback message, in characters a person sees.
  static const int feedbackMaxLength = 2000;

  /// Longest feedback message in Unicode code points; mirrors core's
  /// `MESSAGE_MAX_CODE_POINTS`. A character a person sees can be several
  /// code points (a skin-toned family is 11), so this caps the field too.
  static const int feedbackMaxCodePoints = 16000;

  // External URLs

  /// The public Belly Buddy site, linked in the invite text.
  static const String inviteUrl = 'https://bellybuddy.at';

  /// Where the password-reset email link lands: the reset-password page of the
  /// Belly Buddy web app, where the user sets the new password.
  static const String resetPasswordRedirectUrl =
      'https://app.bellybuddy.at/reset-password';

  /// Public privacy policy (Datenschutzerklärung) of the Belly Buddy web app.
  static const String privacyPolicyUrl =
      'https://app.bellybuddy.at/datenschutz';

  /// The text „Freund:innen einladen" shares: it describes the app, not the
  /// sender, so forwarding it reveals nothing about their health.
  static const String inviteShareText =
      'Schau dir mal Belly Buddy an: Damit schreibst du auf, was du isst und '
      'wie es deinem Bauch geht, und ein kleiner Buddy begleitet dich dabei. '
      '$inviteUrl';

  /// Terms of use (Nutzungsbedingungen) of Belly Buddy Plus on the web app.
  static const String termsUrl =
      'https://app.bellybuddy.at/nutzungsbedingungen';

  /// Where an iPhone user manages their App Store subscriptions.
  static const String appleSubscriptionsUrl =
      'https://apps.apple.com/account/subscriptions';

  /// Google Play product id of the Belly Buddy Plus subscription.
  static const String playPlusProductId = 'bellybuddy_plus';

  /// Google Play's page for the subscription [productId] of [packageName].
  static String playSubscriptionsUrl(String productId, String packageName) =>
      'https://play.google.com/store/account/subscriptions'
      '?sku=$productId&package=$packageName';

  /// Belly Buddy Connect, the dietitian portal; a practice QR code holds
  /// `<connectUrl>/c/<code>`.
  static const String connectUrl = 'https://connect.bellybuddy.at';

  /// Open Food Facts, where scanned and searched product data comes from.
  static const String offHomeUrl = 'https://world.openfoodfacts.org';

  /// The Open Food Facts page of the product [barcode] (the attribution).
  static String offProductUrl(String barcode) => '$offHomeUrl/product/$barcode';

  /// Where a user adds the unknown product [barcode] to Open Food Facts.
  static String offAddProductUrl(String barcode) =>
      '$offHomeUrl/cgi/product.pl?type=search_or_add&action=display'
      '&code=$barcode';

  /// The Open Database License Open Food Facts' data is under.
  static const String odblLicenseUrl =
      'https://opendatacommons.org/licenses/odbl/1-0/';

  /// Version of the privacy policy the health-data consent refers to. Bump it
  /// when the policy changes materially: every user whose stored
  /// `profiles.privacy_policy_version` differs is sent through the consent
  /// gate again. It equals core's `PRIVACY_POLICY_VERSION` (the public page's
  /// „Stand") and moves with it.
  static const String privacyPolicyVersion = '2027-01-15';

  /// The avoid list („Meide ich gerade") is open to users whose accepted
  /// `privacy_policy_version` is newer than this (ISO dates compare
  /// lexically). Mirrors core `privacy.AVOID_LIST_AFTER_POLICY` and the
  /// `avoided_foods` insert policy; inserts are refused before that.
  static const String avoidListAfterPolicy = '2026-12-15';

  /// With the paywall on, the Muster stay free for users without Plus
  /// until this journey day (distinct days with any entry, all time).
  /// Mirrors core `journey.PATTERNS_FREE_DAYS`.
  static const int patternsFreeDays = 14;

  /// Prefix of the day the Muster lock first showed, per user and device
  /// (`patterns_locked_since_<userId>`, yyyy-MM-dd).
  static const String keyPatternsLockedSincePrefix = 'patterns_locked_since_';

  /// A tolerated test keeps its subject quiet („Fällt mir auf") this many
  /// days, its end day as day 0 (ages 0–59 quiet, 60 not), as core's
  /// `NO_RETEST_DAYS` counts a test as recent.
  static const int toleratedQuietDays = 60;

  /// From this hour on (local wall clock) a running tolerance test's day
  /// without a Bauchgefühl nudges for one („evening nudge").
  static const int testEveningNudgeHour = 18;

  /// The myfodmap blog feed behind Wissen, how long a fetched copy counts as
  /// fresh, and how long a fetch may take.
  static const String knowledgeFeedUrl =
      'https://www.myfodmap.at/blog-feed.xml';
  static const Duration knowledgeFeedMaxAge = Duration(hours: 6);
  static const Duration knowledgeFeedTimeout = Duration(seconds: 10);

  /// The day-3 first tip's one request may take this long.
  static const Duration firstTipTimeout = Duration(seconds: 60);

  /// „Ja, gern" to the first tip waits at most this long for a (re)loading
  /// profile.
  static const Duration firstTipProfileWait = Duration(seconds: 10);

  // Apple "Hide My Email" relay address suffix (includes the leading `@`).
  // See the Sign in with Apple docs — this domain is stable since iOS 13.
  static const String appleRelayEmailSuffix = '@privaterelay.appleid.com';

  // SharedPreferences keys
  static const String keyNotificationModalShown = 'notification_modal_shown';

  /// „Nicht auf diesem Handy" was said to the Buddy's device ask: it never
  /// comes again on this device (a bool; see `reminderAskProvider`).
  static const String keyDeviceOptInDeclined = 'device_opt_in_declined';

  /// The user whose opt-in counts as answered by the old build on this
  /// device (the one signed in when this build first loaded a profile
  /// without `notification_opt_in_at`, if the old build had offered the
  /// opt-in here); '' for none. Taken once, on the device.
  static const String keyNotificationOptInExistingUser =
      'notification_opt_in_existing_user';

  /// Prefix of „turn „Neue Tipps" on at the first grant", per user and
  /// device (`push_on_at_grant_<userId>`, true): the opt-in's first answer
  /// was a decline (R-T5-26). Cleared once applied, or by switching „Neue
  /// Tipps" in the notification centre.
  static const String keyPushOnAtGrantPrefix = 'push_on_at_grant_';

  /// Prefix of an opt-in answer whose `notification_opt_in_at` write failed,
  /// per user and device (`notification_opt_in_pending_<userId>`, true):
  /// retried while the marker is still null, dropped once written.
  static const String keyOptInPendingPrefix = 'notification_opt_in_pending_';

  /// Prefix of how often the Buddy asked again for reminders, per user and
  /// device (`reminder_asks_<userId>`, an int; see `reminderAskDueProvider`).
  static const String keyReminderAsksPrefix = 'reminder_asks_';

  /// Prefix of the day he last asked (`reminder_asked_on_<userId>`,
  /// yyyy-MM-dd).
  static const String keyReminderAskedOnPrefix = 'reminder_asked_on_';

  /// Prefix of the app version the store rating was last requested in, per
  /// user and device (`rating_asked_version_<userId>`).
  static const String keyRatingAskedVersionPrefix = 'rating_asked_version_';

  /// Prefix of the day the store rating was last requested
  /// (`rating_asked_on_<userId>`, yyyy-MM-dd).
  static const String keyRatingAskedOnPrefix = 'rating_asked_on_';

  /// Days between two store rating requests, at least.
  static const int ratingAskMinDays = 90;

  /// Prefix of the day whose daily review was closed
  /// (`daily_review_closed_<userId>`, yyyy-MM-dd).
  static const String keyDailyReviewClosedPrefix = 'daily_review_closed_';

  /// Prefix of the review day the Buddy's review line was said for
  /// (`daily_review_said_<userId>`, yyyy-MM-dd).
  static const String keyDailyReviewSaidPrefix = 'daily_review_said_';

  /// Prefix of the pairs „Heute nicht" put aside on the daily review
  /// (`daily_review_not_today_<userId>` = `{date, pairs}`).
  static const String keyDailyReviewNotTodayPrefix = 'daily_review_not_today_';

  /// Until this hour (local) yesterday's review stays open.
  static const int dailyReviewCarryOverHour = 11;

  /// Days (ending with the review day) in which meals count as recent.
  static const int dailyReviewRecentDays = 14;

  /// Default time from which the daily review shows (HH:MM).
  static const String dailyReviewDefaultTime = '20:00';

  /// Bounds of the review time, in minutes since midnight (16:00 to 23:30).
  static const int dailyReviewEarliestMinutes = 16 * 60;
  static const int dailyReviewLatestMinutes = 23 * 60 + 30;

  /// Whether the Ich row „Mit Berater:in teilen" was tapped once (a bool, on
  /// the device, not per user): its „Neu" badge is gone after that.
  static const String keyShareRowTapped = 'share_row_tapped';
  static const String keyKnowledgeFeedCache = 'knowledge_feed_cache_v1';

  /// Prefix of the article links the user opened, per user and device
  /// (`knowledge_opened_<userId>`, a string list, newest last).
  static const String keyKnowledgeOpenedPrefix = 'knowledge_opened_';

  /// At most this many opened article links are kept.
  static const int knowledgeOpenedMax = 50;

  static const String keyBuddyStatePrefix = 'buddy_state_';

  /// Prefix of the once-per-user-and-device decision whether the user sees
  /// the first-patterns journey (`insight_journey_<userId>`, a bool).
  static const String keyInsightJourneyPrefix = 'insight_journey_';

  /// Prefix of the rewards of the first 7 days, per user and device
  /// (`journey_rewards_<userId>`, the JSON of a `JourneyRewards`).
  static const String keyJourneyRewardsPrefix = 'journey_rewards_';

  /// Prefix of the answers to "Ruhe für den Bauch", per user and device
  /// (`relief_feedback_<userId>`, JSON of exercise id to answer).
  static const String keyReliefFeedbackPrefix = 'relief_feedback_';

  /// Prefix of the Buddy announcement flags
  /// (`buddy_announced_<userId>_<kind>_<yyyy-MM-dd | goal>`), set once an
  /// announcement was shown, so each one shows only once.
  static const String keyBuddyAnnouncedPrefix = 'buddy_announced_';

  /// Prefix of the day whose streak celebration was shown last, per user
  /// and device (`streak_celebrated_<userId>`, its `yyyy-MM-dd`): only
  /// today's matters, so one key per user.
  static const String keyStreakCelebratedPrefix = 'streak_celebrated_';

  /// Prefix of whether the streak goal was asked after a celebration, per
  /// user and device (`streak_goal_asked_<userId>`, a bool).
  static const String keyStreakGoalAskedPrefix = 'streak_goal_asked_';

  /// Prefix of the findings as last seen, per user and device
  /// (`firmer_snapshot_<userId>`, JSON of snapshot entry to count): what a
  /// finding firming up is compared with.
  static const String keyFirmerSnapshotPrefix = 'firmer_snapshot_';

  /// Prefix of when each firmer finding's cue was last shown, per user and
  /// device (`firmer_shown_<userId>`, JSON of subject to `yyyy-MM-dd`).
  static const String keyFirmerShownPrefix = 'firmer_shown_';

  /// Prefix of the Buddy chat's card results not yet reported, per user and
  /// device (`buddy_chat_card_results_<userId>`, JSON list of card id,
  /// state and entry id).
  static const String keyChatCardResultsPrefix = 'buddy_chat_card_results_';

  /// Maximum length of the Buddy's name, in characters as a person sees
  /// them (grapheme clusters: an emoji is one).
  static const int buddyNameMaxLength = 20;

  /// The longest Buddy line a meal analysis may bring (`buddyLine`, core
  /// caps it too); a longer one is dropped for the fallback pool.
  static const int mealBuddyLineMaxLength = 90;

  /// What the `buddy_state.name` check takes: the database counts code
  /// points up to 400 (core 0011), so 20 emojis fit, even long ZWJ ones.
  static const int buddyNameMaxCodePoints = 400;

  /// Whether [name] is a valid Buddy name: 1 to [buddyNameMaxLength]
  /// characters after trimming, and storable ([buddyNameMaxCodePoints]).
  static bool isValidBuddyName(String name) {
    final trimmed = name.trim();
    final length = trimmed.characters.length;
    return length > 0 &&
        length <= buddyNameMaxLength &&
        trimmed.runes.length <= buddyNameMaxCodePoints;
  }

  /// App Store numeric ID for Belly Buddy, used by the upgrade screen and
  /// dialog to open the store listing (App Store Connect → App Information →
  /// Apple ID). The `deploy-ios` job refuses the old placeholder `0000000000`.
  static const String iosAppStoreId = '6760981838';

  /// Builds the App Store URL for the current app.
  static String appStoreUrl() => 'https://apps.apple.com/app/id$iosAppStoreId';

  /// Builds the Play Store URL for the given Android package name.
  static String playStoreUrl(String packageName) =>
      'https://play.google.com/store/apps/details?id=$packageName';

  // Icon sizes
  static const double iconSizeXs = 16.0;
  static const double iconSizeSm = 18.0;
  static const double iconSizeClose = 20.0;
  static const double iconSizeMd = 24.0;
  static const double iconSizeLg = 32.0;

  // Shadow
  static const double shadowBlurSm = 8.0;
  static const Offset shadowOffsetSm = Offset(0, 2);

  // Button
  static const double buttonHeight = 56.0;

  // Bottom nav
  static const double bottomNavCenterButtonSize = 80.0;

  /// The largest text scale the bottom bar's labels follow; above it they
  /// stay this size (like iOS's own tab bars), so five slots keep fitting.
  static const double bottomNavMaxTextScale = 1.3;

  /// The diameter of the news dot on a bottom-bar icon.
  static const double navBadgeSize = 10.0;

  // Durations
  static const Duration pressScaleDuration = Duration(milliseconds: 100);

  /// A success page closes itself after this long (a tap closes it at once).
  static const Duration successAutoCloseDuration = Duration(milliseconds: 2500);
  static const Duration autoAdvanceDuration = Duration(seconds: 4);
  static const Duration debounceDuration = Duration(milliseconds: 800);

  /// Back in the foreground, the tips and Alternativen load again only once
  /// their last load is at least this old (pushes and pull to refresh load
  /// regardless).
  static const Duration discoverNewsForegroundInterval = Duration(minutes: 5);

  /// The longest the app waits on its loading screen for the Buddy
  /// onboarding gate's answer after sign-in or app start; then it goes on
  /// as if no onboarding were due (a hanging backend never blocks the app).
  static const Duration buddyGateMaxWait = Duration(seconds: 3);

  /// The longest a backend request may take before it counts as failed
  /// (PostgREST's request timeout, the Buddy chat's JSON calls).
  static const Duration backendRequestTimeout = Duration(seconds: 20);

  /// The longest the loading screen waits for the signed-in user's profile
  /// read (in flight, or not started yet); then it goes on, and the
  /// registration gate still redirects once the profile arrives.
  static const Duration profileGateMaxWait = Duration(seconds: 20);

  /// The longest a notification that launched the app waits for
  /// `app_config` before its route opens, when the router gates that route
  /// by a switch from it (the Buddy chat's, a reminder's target): off
  /// until it is there.
  static const Duration pendingRouteConfigMaxWait = Duration(seconds: 5);

  // Animation durations
  static const Duration animFast = Duration(milliseconds: 150);
  static const Duration animNormal = Duration(milliseconds: 200);

  /// A folded section opening or closing (e.g. „Passwort ändern").
  static const Duration animDisclosure = Duration(milliseconds: 250);
  static const Duration animMedium = Duration(milliseconds: 300);
  static const Duration animSlow = Duration(milliseconds: 500);
  static const Duration animSlower = Duration(milliseconds: 600);

  /// A slider mascot's bounce when it becomes the active end.
  static const Duration mascotBounceDuration = Duration(milliseconds: 400);

  // Asset paths
  static const String appIconPath = 'assets/images/app-icon.png';
  static const String mascotBasePath = 'assets/images/mascot';
  static const String imagesBasePath = 'assets/images';
  static const String iconsBasePath = 'assets/images/icons';

  // Mascot images
  static const String mascotHappy = '$mascotBasePath/mascot-happy.png';
  static const String mascotCool = '$mascotBasePath/mascot-cool.png';
  static const String mascotProfessor = '$mascotBasePath/mascot-professor.png';
  static const String mascotWink = '$mascotBasePath/mascot-wink.png';
  static const String mascotEnergetic = '$mascotBasePath/mascot-energetic.png';
  static const String mascotNervous = '$mascotBasePath/mascot-nervous.png';
  static const String mascotClueless = '$mascotBasePath/mascot-clueless.png';
  static const String mascotSad = '$mascotBasePath/mascot-sad.png';
  static const String mascotBored = '$mascotBasePath/mascot-bored.png';
  static const String mascotClear = '$mascotBasePath/mascot-clear.png';
  static const String mascotUnfocused = '$mascotBasePath/mascot-unfocused.png';
  static const String mascotStressed = '$mascotBasePath/mascot-stressed.png';
  static const String mascotInLove = '$mascotBasePath/mascot-in-love.png';
  static const String mascotZen = '$mascotBasePath/mascot-zen.png';
  static const String mascotBloatingStomach =
      '$mascotBasePath/mascot-bloating-stomach.png';
  static const String mascotHappyStomach =
      '$mascotBasePath/mascot-happy-stomach.png';
  static const String mascotFlatulance =
      '$mascotBasePath/mascot-flatulance.png';
  static const String mascotCramp = '$mascotBasePath/mascot-cramp.png';
  static const String mascotNoCramp = '$mascotBasePath/mascot-no-cramp.png';
  static const String mascotFullness = '$mascotBasePath/mascot-fullness.png';

  // Other images
  static const String susiPhone = '$imagesBasePath/susi-phone.png';
  static const String fuerDichCard = '$imagesBasePath/fuer-dich-card.png';
  static const String logoSvg = '$imagesBasePath/logo.svg';
  static const String toiletPaperIcon = '$iconsBasePath/toilet-paper-icon.png';
  static const String toiletPaperSvg = '$iconsBasePath/toilet-paper-3.svg';

  // Stool type descriptions
  static const Map<int, String> stoolTypeDescriptions = {
    1: 'Sehr hart',
    2: 'Hart',
    3: 'Normal',
    4: 'Weich',
    5: 'Flüssig',
  };

  // Intolerance options (used in registration + settings)
  static const List<String> intoleranceOptions = [
    'Laktose',
    'Gluten',
    'Fruktose',
    'Histamin',
    'Sorbit',
    'Nüsse',
    'Eier',
    'Soja',
    'Weizen',
  ];

  // Symptom options: kSymptomOptions in symptom_options.dart.

  // Drinks screen
  static const double drinkTileMinHeight = 84;
  static const double vesselTileMinHeight = 96;
  static const double drinkTileIconSize = 28;
  static const double drinkRowIconSize = 26;
  static const double drinkGlyphStroke = 1.8;
  static const int drinkGlassMl = 250;

  /// The longest note on an entry (a 501st character is refused); the
  /// counter shows from [entryNoteCounterFrom] on.
  static const int entryNoteMaxLength = 500;
  static const int entryNoteCounterFrom = 450;

  /// The longest note entry („Notiz", an entry of its own; a 2001st
  /// character is refused); the counter shows from [noteEntryCounterFrom]
  /// on. Core refuses a longer one.
  static const int noteEntryMaxLength = 2000;
  static const int noteEntryCounterFrom = 1800;

  /// The note entry's text field: lines shown at least and at most before
  /// it scrolls.
  static const int noteEntryMinLines = 5;
  static const int noteEntryMaxLines = 12;

  /// A note entry's icon (Verlauf card, Eintragen sheet).
  static const IconData noteEntryIcon = Icons.sticky_note_2_outlined;
  static const int glassMeterMaxGlasses = 48;
  static const Size glassMeterGlassSize = Size(22, 28);
  static const int drinkTileCount = 5;

  /// Drinks shown when there is no history to build the one-tap drinks
  /// from (signed out, or no Wasser, recents or starters in the catalogue).
  static const int drinkFallbackCount = 11;
  static const double dashLengthSm = 3;
  static const double dashGapSm = 3;

  /// Columns of the drink tile grid at normal text sizes.
  static const int drinkGridColumns = 3;

  /// Text scale from which the drinks screen grids use two columns.
  static const double drinkGridLargeTextScale = 1.5;

  /// Whether [context]'s text is scaled to [drinkGridLargeTextScale] or
  /// more (the drinks screen's large-text layouts).
  static bool isLargeText(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(1) >= drinkGridLargeTextScale;

  /// Columns of those grids at that text scale.
  static const int drinkGridLargeTextColumns = 2;

  /// Width of the „Andere Menge" field on the drinks screen.
  static const double customAmountFieldWidth = 180;

  /// Lines the hint under that field may wrap onto.
  static const int customAmountHintMaxLines = 4;

  /// The scroll padding of that field at text scale 1: like
  /// [fieldWithHintScrollPadding], with room for its hint wrapping onto
  /// three lines in the narrow field. The bottom grows with the text scale.
  static final EdgeInsets customAmountScrollPadding = fieldWithHintScrollPadding
      .copyWith(bottom: 96);

  /// Catalogue names (matched case-insensitively) that fill the one-tap
  /// drinks of a user with little history.
  static const List<String> starterDrinkNames = [
    'Wasser',
    'Kaffee',
    'Pfefferminztee',
    'Schwarzer Tee',
    'Apfelsaftschorle',
  ];

  // Gut feeling symptom labels
  static const List<String> gutFeelingSymptoms = [
    'Blähbauch',
    'Blähungen',
    'Krämpfe',
    'Völlegefühl',
  ];

  // Stimmung (mood) labels
  static const List<String> stimmungLabels = [
    'gestresst',
    'traurig',
    'müde',
    'unkonzentriert',
    'unwohl',
  ];
}
