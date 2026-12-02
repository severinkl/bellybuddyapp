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

  static func load() -> BuddyFacts {
    let d = UserDefaults(suiteName: appGroupId)
    let day = d?.string(forKey: "countedDay")
    return BuddyFacts(
      streak: d?.integer(forKey: "streak") ?? 0,
      countedDay: (day?.isEmpty ?? true) ? nil : day,
      awakeFrom: d?.object(forKey: "awakeFrom") as? Int ?? 600,
      nightFrom: d?.object(forKey: "nightFrom") as? Int ?? 1320
    )
  }
}

enum WidgetBuddy: String {
  case hungry, content, asleep
}

/// The same rules as widgetLitAt / widgetStreakAt / widgetBuddyAt in Dart.
struct BuddyLook {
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
    BuddyEntry(date: Date(), look: BuddyLook(BuddyFacts(streak: 3, countedDay: nil, awakeFrom: 600, nightFrom: 1320), at: Date()))
  }

  func getSnapshot(in context: Context, completion: @escaping (BuddyEntry) -> Void) {
    completion(BuddyEntry(date: Date(), look: BuddyLook(BuddyFacts.load(), at: Date())))
  }

  /// One entry now and one at each change of look in the next two days
  /// (wake-up, night, midnight); the app reloads the timeline after entries.
  func getTimeline(in context: Context, completion: @escaping (Timeline<BuddyEntry>) -> Void) {
    let facts = BuddyFacts.load()
    let cal = Calendar.current
    let now = Date()
    var dates = [now]
    let startOfToday = cal.startOfDay(for: now)
    for dayOffset in 0...2 {
      guard let day = cal.date(byAdding: .day, value: dayOffset, to: startOfToday) else { continue }
      for minute in [0, facts.awakeFrom, facts.nightFrom] {
        if let d = cal.date(byAdding: .minute, value: minute, to: day), d > now {
          dates.append(d)
        }
      }
    }
    let entries = dates.sorted().map { BuddyEntry(date: $0, look: BuddyLook(facts, at: $0)) }
    completion(Timeline(entries: entries, policy: .atEnd))
  }
}

private let flameLit = Color(red: 1.0, green: 0x7A / 255.0, blue: 0x2E / 255.0)
private let flameEmber = Color(red: 0xB8 / 255.0, green: 0xB0 / 255.0, blue: 0xA8 / 255.0)
private let ink = Color(red: 0x30 / 255.0, green: 0x28 / 255.0, blue: 0x20 / 255.0)
private let plusFill = Color(red: 0xB5 / 255.0, green: 0xCC / 255.0, blue: 0x47 / 255.0)
private let cardFill = Color(red: 0xF9 / 255.0, green: 0xF7 / 255.0, blue: 0xF4 / 255.0)

struct BellyBuddyWidgetView: View {
  let entry: BuddyEntry

  var body: some View {
    ZStack(alignment: .topTrailing) {
      VStack(spacing: 4) {
        Image("buddy_\(entry.look.buddy.rawValue)")
          .resizable()
          .scaledToFit()
          .accessibilityLabel(label)
        HStack(spacing: 4) {
          Image(systemName: "flame.fill")
            .foregroundStyle(entry.look.lit ? flameLit : flameEmber)
          Text("\(entry.look.streak)")
            .font(.system(.headline, design: .rounded).weight(.heavy))
            .foregroundStyle(ink)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(entry.look.streak) Tage in Folge")
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      Link(destination: URL(string: "bellybuddy://widget/log?homeWidget")!) {
        Image(systemName: "plus")
          .font(.system(size: 16, weight: .bold))
          .foregroundStyle(ink)
          .frame(width: 32, height: 32)
          .background(Circle().fill(plusFill))
      }
      .accessibilityLabel("Eintragen")
    }
    .widgetURL(URL(string: "bellybuddy://widget/home?homeWidget"))
    .containerBackground(for: .widget) { cardFill }
  }

  private var label: String {
    switch entry.look.buddy {
    case .hungry: return "Belly Buddy hat Hunger"
    case .content: return "Belly Buddy ist zufrieden"
    case .asleep: return "Belly Buddy schläft"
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
