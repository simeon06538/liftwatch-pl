import ActivityKit
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "LiftWatchLiveActivity") {
      LiveActivityChannel.register(messenger: registrar.messenger())
    }
  }
}

/// `liftwatch/live_activity` channel used by lib/lockscreen/widget_bridge.dart.
/// Starts, updates and ends the lock-screen Live Activity for the watched lifter.
enum LiveActivityChannel {
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "liftwatch/live_activity", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard #available(iOS 16.2, *) else {
        result(nil)
        return
      }
      switch call.method {
      case "supported":
        // The lock-screen widget and Live Activity live in the LiftWatchWidget
        // extension (docs/ios-widget-setup.md). Without it the app hides them.
        let ext = Bundle.main.builtInPlugInsURL?.appendingPathComponent("LiftWatchWidget.appex")
        result(ext.map { FileManager.default.fileExists(atPath: $0.path) } ?? false)
      case "update":
        let args = call.arguments as? [String: Any] ?? [:]
        Task {
          await LiveActivityStore.update(args)
          result(nil)
        }
      case "end":
        Task {
          await LiveActivityStore.endAll()
          result(nil)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

/// Keep identical to ios/LiftWatchWidget/LiftWatchAttributes.swift.
@available(iOS 16.1, *)
struct LiftWatchAttributes: ActivityAttributes {
  public struct ContentState: Codable, Hashable {
    var liftersOut: Int
    var outLabel: String
    var nextLabel: String
    var waitLabel: String
    var nowName: String
    var nowLabel: String
    var lights: String
    var needLabel: String
    var estimated: Bool
  }

  var meetName: String
  var lifterName: String
}

@available(iOS 16.2, *)
enum LiveActivityStore {
  static func update(_ a: [String: Any]) async {
    let meet = a["meet_name"] as? String ?? ""
    let lifter = a["lifter_name"] as? String ?? ""
    let state = LiftWatchAttributes.ContentState(
      liftersOut: (a["lifters_out"] as? NSNumber)?.intValue ?? -1,
      outLabel: a["out_label"] as? String ?? "",
      nextLabel: a["next_label"] as? String ?? "",
      waitLabel: a["wait_label"] as? String ?? "",
      nowName: a["now_name"] as? String ?? "",
      nowLabel: a["now_label"] as? String ?? "",
      lights: a["lights"] as? String ?? "---",
      needLabel: a["need_label"] as? String ?? "",
      estimated: a["estimated"] as? Bool ?? false
    )
    let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(20 * 60))

    for activity in Activity<LiftWatchAttributes>.activities {
      if activity.attributes.meetName == meet && activity.attributes.lifterName == lifter {
        await activity.update(content)
        return
      }
      await activity.end(nil, dismissalPolicy: .immediate)
    }
    guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    _ = try? Activity.request(
      attributes: LiftWatchAttributes(meetName: meet, lifterName: lifter),
      content: content,
      pushType: nil
    )
  }

  static func endAll() async {
    for activity in Activity<LiftWatchAttributes>.activities {
      await activity.end(nil, dismissalPolicy: .immediate)
    }
  }
}
