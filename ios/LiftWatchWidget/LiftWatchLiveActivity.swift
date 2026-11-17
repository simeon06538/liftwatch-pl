import ActivityKit
import SwiftUI
import WidgetKit

/// Lock-screen Live Activity (and Dynamic Island) for the watched lifter.
struct LiftWatchLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: LiftWatchAttributes.self) { context in
      LockScreenActivityView(attributes: context.attributes, state: context.state)
        .activityBackgroundTint(Color.black.opacity(0.85))
        .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { context in
      let s = context.state
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Text(context.attributes.lifterName).font(.headline)
        }
        DynamicIslandExpandedRegion(.trailing) {
          Text(LW.bigOut(s.liftersOut, estimated: s.estimated))
            .font(.title2.bold())
            .foregroundStyle(LW.outColor(s.liftersOut))
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(alignment: .leading, spacing: 2) {
            Text(s.nextLabel).font(.subheadline)
            HStack {
              Text("Now: \(s.nowName) \(s.nowLabel)").font(.caption).lineLimit(1)
              Spacer()
              RefLights(lights: s.lights)
            }
          }
        }
      } compactLeading: {
        Image(systemName: "figure.strengthtraining.traditional")
      } compactTrailing: {
        Text(LW.bigOut(s.liftersOut, estimated: s.estimated))
          .foregroundStyle(LW.outColor(s.liftersOut))
      } minimal: {
        Text(LW.bigOut(s.liftersOut, estimated: s.estimated))
      }
    }
  }
}

struct LockScreenActivityView: View {
  let attributes: LiftWatchAttributes
  let state: LiftWatchAttributes.ContentState

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 6) {
        Image(systemName: "figure.strengthtraining.traditional").foregroundStyle(LW.accent)
        Text("LIFTWATCH · \(attributes.meetName)")
          .font(.caption2.bold())
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      HStack(alignment: .center) {
        VStack(alignment: .leading, spacing: 2) {
          Text(attributes.lifterName).font(.headline)
          Text(state.nextLabel).font(.subheadline).foregroundStyle(.secondary)
          if !state.waitLabel.isEmpty {
            Text(state.waitLabel).font(.caption).foregroundStyle(.secondary)
          }
        }
        Spacer()
        VStack(alignment: .trailing, spacing: 0) {
          Text(LW.bigOut(state.liftersOut, estimated: state.estimated))
            .font(.system(size: 40, weight: .heavy, design: .rounded))
          Text(state.liftersOut > 2 ? "LIFTERS OUT" : LW.outCaption(state.liftersOut))
            .font(.caption2.bold())
        }
        .foregroundStyle(LW.outColor(state.liftersOut))
      }
      Divider().overlay(Color.white.opacity(0.2))
      HStack {
        Text("NOW").font(.caption2.bold()).foregroundStyle(.secondary)
        Text("\(state.nowName)  \(state.nowLabel)").font(.caption).lineLimit(1)
        Spacer()
        RefLights(lights: state.lights, size: 12)
      }
      if !state.needLabel.isEmpty {
        Text(state.needLabel).font(.caption.bold()).foregroundStyle(LW.need)
      }
    }
    .padding(16)
    .foregroundStyle(.white)
  }
}
