import SwiftUI
import WidgetKit

/// Widget extension entry point. Set the extension's deployment target to iOS 16.2.
@main
struct LiftWatchWidgetBundle: WidgetBundle {
  var body: some Widget {
    LiftWatchWidget()
    LiftWatchLiveActivity()
  }
}
