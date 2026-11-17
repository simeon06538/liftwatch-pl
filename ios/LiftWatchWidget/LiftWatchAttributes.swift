import ActivityKit

/// Live Activity data. Keep identical to the copy in ios/Runner/AppDelegate.swift
/// (ActivityKit matches the app's and the extension's type by name and shape).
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
