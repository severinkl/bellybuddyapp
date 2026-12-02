import AppIntents
import SwiftUI
import WidgetKit

/// The App Group the app writes to through the `home_widget` plugin.
private let appGroupId = "group.com.bellybuddy.bellyBuddy"

/// What the app stored (see lib/services/home_widget/home_widget_data.dart).
struct BuddyFacts {
  var streak: Int
  /// yyyy-MM-dd of the last counted day; nil for none.
  var countedDay: String?
  var awakeFrom: Int
  var nightFrom: Int

  /// Nothing stored yet: no streak, the app's day parts.
  static let empty = BuddyFacts(streak: 0, countedDay: nil, awakeFrom: 600, nightFrom: 1320)

  /// The keys mirror HomeWidgetData's store keys (home_widget_data.dart).
  static func load() -> BuddyFacts {
    guard let d = UserDefaults(suiteName: appGroupId) else { return .empty }
    let day = d.string(forKey: "countedDay")
    return BuddyFacts(
      streak: d.integer(forKey: "streak"),
      countedDay: (day?.isEmpty ?? true) ? nil : day,
      awakeFrom: d.object(forKey: "awakeFrom") as? Int ?? empty.awakeFrom,
      nightFrom: d.object(forKey: "nightFrom") as? Int ?? empty.nightFrom
    )
  }
}

enum WidgetBuddy: String {
  case hungry, content, asleep

  var imageName: String { "buddy_\(rawValue)" }

  var label: String {
    switch self {
    case .hungry: return "Belly Buddy hat Hunger"
    case .content: return "Belly Buddy ist zufrieden"
    case .asleep: return "Belly Buddy schläft"
    }
  }
}

/// The same rules as widgetLitAt / widgetStreakAt / widgetBuddyAt in Dart.
struct BuddyLook: Equatable {
  let lit: Bool
  let streak: Int
  let buddy: WidgetBuddy

  init(_ f: BuddyFacts, at now: Date, calendar: Calendar = .current) {
    let today = BuddyLook.key(now, calendar)
    let yesterday = BuddyLook.key(calendar.date(byAdding: .day, value: -1, to: now)!, calendar)
    lit = f.countedDay == today
    streak = (f.countedDay == today || f.countedDay == yesterday) ? f.streak : 0
    let c = calendar.dateComponents([.hour, .minute], from: now)
    let minute = (c.hour ?? 0) * 60 + (c.minute ?? 0)
    if lit {
      buddy = .content
    } else if minute >= f.awakeFrom && minute < f.nightFrom {
      buddy = .hungry
    } else {
      buddy = .asleep
    }
  }

  static func key(_ date: Date, _ calendar: Calendar) -> String {
    let c = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
  }
}

struct BuddyEntry: TimelineEntry {
  let date: Date
  let look: BuddyLook
}

struct Provider: TimelineProvider {
  func placeholder(in context: Context) -> BuddyEntry {
    BuddyEntry(date: Date(), look: BuddyLook(.empty, at: Date()))
  }

  func getSnapshot(in context: Context, completion: @escaping (BuddyEntry) -> Void) {
    completion(BuddyEntry(date: Date(), look: BuddyLook(BuddyFacts.load(), at: Date())))
  }

  /// One entry now and one at each mark today and tomorrow (wake-up, night,
  /// midnight) where the look changes; the app reloads the timeline after
  /// entries.
  func getTimeline(in context: Context, completion: @escaping (Timeline<BuddyEntry>) -> Void) {
    let facts = BuddyFacts.load()
    let cal = Calendar.current
    let now = Date()
    let today = cal.startOfDay(for: now)
    var marks: [Date] = []
    // Wall-clock marks (set, not added: a DST day is 23 or 25 hours long).
    for dayOffset in 0...1 {
      guard let day = cal.date(byAdding: .day, value: dayOffset, to: today) else { continue }
      marks.append(cal.startOfDay(for: day))
      for minute in [facts.awakeFrom, facts.nightFrom] {
        if let d = cal.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day) {
          marks.append(d)
        }
      }
    }
    marks = marks.filter { $0 > now }
    var entries = [BuddyEntry(date: now, look: BuddyLook(facts, at: now))]
    for date in marks.sorted() {
      let look = BuddyLook(facts, at: date)
      if look != entries.last?.look { entries.append(BuddyEntry(date: date, look: look)) }
    }
    completion(Timeline(entries: entries, policy: .atEnd))
  }
}

extension Color {
  /// An sRGB colour from 0xRRGGBB (the AppTheme values).
  init(hex: UInt32) {
    self.init(
      red: Double((hex >> 16) & 0xFF) / 255,
      green: Double((hex >> 8) & 0xFF) / 255,
      blue: Double(hex & 0xFF) / 255
    )
  }
}

private let flameLit = Color(hex: 0xFF7A2E)
private let flameEmber = Color(hex: 0xB8B0A8)
private let ink = Color(hex: 0x302820)
private let plusFill = Color(hex: 0xB5CC47)
private let cardFill = Color(hex: 0xF9F7F4)

private let logURL = URL(string: "bellybuddy://widget/log")!
private let homeURL = URL(string: "bellybuddy://widget/home")!

/// The „+": opens the app on „Eintragen". A small widget honours no `Link`,
/// only a button with an intent (iOS 17+); opening a URL from an intent
/// needs iOS 18 (`OpenURLIntent`). It runs in the extension (no
/// `openAppWhenRun`: the app target doesn't carry this intent); the URL
/// then opens the app through its `bellybuddy` scheme.
@available(iOS 18.0, *)
struct OpenLogIntent: AppIntent {
  static var title: LocalizedStringResource = "Eintragen"

  func perform() async throws -> some IntentResult & OpensIntent {
    .result(opensIntent: OpenURLIntent(logURL))
  }
}

struct BellyBuddyWidgetView: View {
  let entry: BuddyEntry

  var body: some View {
    ZStack(alignment: .topTrailing) {
      VStack(spacing: 4) {
        Image(entry.look.buddy.imageName)
          .resizable()
          .scaledToFit()
          .accessibilityLabel(entry.look.buddy.label)
        HStack(spacing: 4) {
          Image(systemName: "flame.fill")
            .foregroundStyle(entry.look.lit ? flameLit : flameEmber)
          Text("\(entry.look.streak)")
            .font(.system(.headline, design: .rounded).weight(.heavy))
            .foregroundStyle(ink)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(entry.look.streak == 1 ? "1 Tag in Folge" : "\(entry.look.streak) Tage in Folge")
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      plus
    }
    // iOS 17 has no way to open a URL from the „+": there the whole widget
    // opens „Eintragen", the widget's main job.
    .widgetURL(Self.plusOpensLog ? homeURL : logURL)
    .containerBackground(for: .widget) { cardFill }
  }

  private static var plusOpensLog: Bool {
    if #available(iOS 18.0, *) { return true }
    return false
  }

  @ViewBuilder private var plus: some View {
    let badge = Image(systemName: "plus")
      .font(.system(size: 16, weight: .bold))
      .foregroundStyle(ink)
      .frame(width: 32, height: 32)
      .background(Circle().fill(plusFill))
    if #available(iOS 18.0, *) {
      Button(intent: OpenLogIntent()) { badge }
        .buttonStyle(.plain)
        .accessibilityLabel("Eintragen")
    } else {
      badge.accessibilityHidden(true)
    }
  }
}

@main
struct BellyBuddyWidget: Widget {
  let kind = "BellyBuddyWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: Provider()) { entry in
      BellyBuddyWidgetView(entry: entry)
    }
    .configurationDisplayName("Belly Buddy")
    .description("Dein Buddy und deine Serie auf einen Blick.")
    .supportedFamilies([.systemSmall])
  }
}
