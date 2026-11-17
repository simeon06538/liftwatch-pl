# iOS lock-screen widget and Live Activity

The Flutter side already sends the watched lifter's status to iOS:

- `HomeWidget.saveWidgetData` writes the snapshot into the App Group
  `group.com.liftwatch.liftwatch`, then `HomeWidget.updateWidget(iOSName: 'LiftWatchWidget')`
  reloads the widget.
- The `liftwatch/live_activity` channel (handled in `ios/Runner/AppDelegate.swift`)
  starts, updates and ends the Live Activity.

A widget extension target has to be added in Xcode once. This needs a Mac, so it
could not be compiled or tested on the Windows machine this was written on.

## Steps (Xcode 16+, macOS)

1. Run `flutter pub get`, then open `ios/Runner.xcworkspace`.
2. **File → New → Target → Widget Extension**. Name it `LiftWatchWidget`.
   Untick "Include Configuration App Intent" and "Include Live Activity".
   When Xcode asks to activate the scheme, choose **Activate**.
3. Delete the Swift files Xcode generated in the new `LiftWatchWidget` group.
   Then drag in every file from `ios/LiftWatchWidget/` and tick only the
   `LiftWatchWidget` target:
   `LiftWatchWidgetBundle.swift`, `LiftWatchWidget.swift`,
   `LiftWatchLiveActivity.swift`, `LiftWatchAttributes.swift`, `LiftWatchShared.swift`.
4. Select the `LiftWatchWidget` target → **General** → set **Minimum Deployments** to iOS 16.2.
5. Add **Signing & Capabilities → App Groups** to **both** the `Runner` and the
   `LiftWatchWidget` targets, with the group `group.com.liftwatch.liftwatch`.
6. `Runner/Info.plist` already has `NSSupportsLiveActivities = YES`.
7. Build and run on an iPhone (iOS 16.2+). In the app, pick **My lifter** on the
   Watch tab and leave **Show on lock screen** on.
   - Lock screen: long-press the lock screen → Customize → add the
     **LiftWatch · Lifters out** widget (rectangular, circular or inline).
   - The Live Activity appears at the bottom of the lock screen (and in the
     Dynamic Island) as soon as the app sends its first update.

## What shows on the lock screen

| Surface | Content |
|---|---|
| Rectangular widget | `Maya T. · 3 out`, next attempt, what she needs to pass a rival |
| Circular widget | the lifters-out number (`UP`, `1`, `2`, `~7`, `✓`) |
| Inline widget | `Maya T.: on deck` |
| Live Activity | lifters out, next attempt and wait, the lifter on the platform with live referee lights, the needed total |

## Updating while the phone is locked

iOS suspends apps shortly after the screen locks, so the app's LiftingCast
long-poll stops and the Live Activity keeps its last state (marked stale after
20 minutes). To keep it moving while locked, send ActivityKit push updates
from a small server that follows the meet's LiftingCast `_changes` feed. Use
`pushType: .token` in `LiveActivityStore.update` and post the payload to APNs.
Android has no such limit: its foreground-service notification keeps polling
while the phone is locked.
