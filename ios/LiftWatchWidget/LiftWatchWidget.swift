import SwiftUI
import WidgetKit

/// App Group shared with the Runner app (home_widget writes here).
private let appGroup = "group.com.liftwatch.liftwatch"

struct LiftWatchEntry: TimelineEntry {
  let date: Date
  let lifterName: String
  let liftersOut: Int
  let nextLabel: String
  let waitLabel: String
  let nowName: String
  let nowLabel: String
  let lights: String
  let needLabel: String
  let estimated: Bool

  static let placeholder = LiftWatchEntry(
    date: .now, lifterName: "Maya T.", liftersOut: 3, nextLabel: "Deadlift 2 · 170 kg",
    waitLabel: "~3 min", nowName: "Kendall P.", nowLabel: "Deadlift 1 · 157.5 kg",
    lights: "WWR", needLabel: "Needs 167.5 kg deadlift to pass Nia", estimated: false)

  static let empty = LiftWatchEntry(
    date: .now, lifterName: "", liftersOut: -1, nextLabel: "Pick your lifter in LiftWatch",
    waitLabel: "", nowName: "", nowLabel: "", lights: "---", needLabel: "", estimated: false)

  /// Reads the WidgetSnapshot keys written by lib/lockscreen/widget_bridge.dart.
  static func load() -> LiftWatchEntry {
    guard let d = UserDefaults(suiteName: appGroup),
          let name = d.string(forKey: "lifter_name"), !name.isEmpty
    else { return .empty }
    return LiftWatchEntry(
      date: .now,
      lifterName: name,
      liftersOut: (d.object(forKey: "lifters_out") as? NSNumber)?.intValue ?? -1,
      nextLabel: d.string(forKey: "next_label") ?? "",
      waitLabel: d.string(forKey: "wait_label") ?? "",
      nowName: d.string(forKey: "now_name") ?? "",
      nowLabel: d.string(forKey: "now_label") ?? "",
      lights: d.string(forKey: "lights") ?? "---",
      needLabel: d.string(forKey: "need_label") ?? "",
      estimated: d.bool(forKey: "estimated"))
  }
}

struct LiftWatchProvider: TimelineProvider {
  func placeholder(in context: Context) -> LiftWatchEntry { .placeholder }

  func getSnapshot(in context: Context, completion: @escaping (LiftWatchEntry) -> Void) {
    completion(context.isPreview ? .placeholder : .load())
  }

  /// The app reloads this timeline (HomeWidget.updateWidget) on every change.
  func getTimeline(in context: Context, completion: @escaping (Timeline<LiftWatchEntry>) -> Void) {
    completion(Timeline(entries: [.load()], policy: .never))
  }
}

struct LiftWatchWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let entry: LiftWatchEntry

  var body: some View {
    switch family {
    case .accessoryInline:
      Text(entry.lifterName.isEmpty ? "LiftWatch" : "\(entry.lifterName): \(LW.inline(entry.liftersOut))")
    case .accessoryCircular:
      ZStack {
        AccessoryWidgetBackground()
        VStack(spacing: 0) {
          Text(LW.bigOut(entry.liftersOut, estimated: entry.estimated))
            .font(.system(size: 20, weight: .heavy, design: .rounded))
          Text(LW.outCaption(entry.liftersOut)).font(.system(size: 8, weight: .bold))
        }
      }
      .widgetBackground(Color.clear)
    case .accessoryRectangular:
      VStack(alignment: .leading, spacing: 1) {
        Text("\(entry.lifterName.isEmpty ? "LiftWatch" : entry.lifterName) · \(LW.inline(entry.liftersOut))")
          .font(.headline)
          .widgetAccentable()
        Text(entry.nextLabel).font(.caption)
        if !entry.needLabel.isEmpty {
          Text(entry.needLabel).font(.caption2).lineLimit(1)
        }
      }
      .widgetBackground(Color.clear)
    default:
      HStack(spacing: 14) {
        VStack(spacing: 0) {
          Text(LW.bigOut(entry.liftersOut, estimated: entry.estimated))
            .font(.system(size: 40, weight: .heavy, design: .rounded))
          Text(LW.outCaption(entry.liftersOut)).font(.caption2.bold())
        }
        .foregroundStyle(LW.outColor(entry.liftersOut))
        .frame(minWidth: 60)
        VStack(alignment: .leading, spacing: 3) {
          Text(entry.lifterName.isEmpty ? "LiftWatch" : entry.lifterName).font(.headline)
          Text(entry.waitLabel.isEmpty ? entry.nextLabel : "\(entry.nextLabel) · \(entry.waitLabel)")
            .font(.caption).foregroundStyle(.secondary)
          if family != .systemSmall && !entry.nowName.isEmpty {
            HStack {
              Text("Now: \(entry.nowName) \(entry.nowLabel)").font(.caption2).lineLimit(1)
              Spacer(minLength: 4)
              RefLights(lights: entry.lights, size: 8)
            }
          }
          if family != .systemSmall && !entry.needLabel.isEmpty {
            Text(entry.needLabel).font(.caption2.bold()).foregroundStyle(LW.need).lineLimit(1)
          }
        }
      }
      .foregroundStyle(.white)
      .widgetBackground(
        LinearGradient(colors: [Color(red: 0.14, green: 0.06, blue: 0.34), Color(red: 0.04, green: 0.04, blue: 0.10)],
                       startPoint: .topLeading, endPoint: .bottomTrailing))
    }
  }
}

extension View {
  /// containerBackground on iOS 17+, plain background before.
  @ViewBuilder
  func widgetBackground<B: View>(_ background: B) -> some View {
    if #available(iOS 17.0, *) {
      containerBackground(for: .widget) { background }
    } else {
      self.background(background)
    }
  }
}

struct LiftWatchWidget: Widget {
  /// Must match HomeWidget.updateWidget(iOSName: 'LiftWatchWidget').
  let kind = "LiftWatchWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: LiftWatchProvider()) { entry in
      LiftWatchWidgetView(entry: entry)
    }
    .configurationDisplayName("Lifters out")
    .description("How many lifters out your lifter is, live from the meet.")
    .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryInline, .systemSmall, .systemMedium])
  }
}
