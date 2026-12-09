# Submitting LiftWatch to the App Store

What App Store Connect will ask, the answers that match the app as built,
and what must be done first. Checked against Apple's requirements on
December 9, 2026.

## Must be done before submitting

1. **Permission to use LiftingCast data** (App Review Guideline 5.2.2).
   LiftWatch reads LiftingCast's public meet database, which has no
   published API or terms for third-party apps. Get written permission from
   LiftingCast and keep it ready for App Review. Without it the app can be
   rejected or later removed. (OpenPowerlifting's data is public domain.)
2. **Build with Xcode 26 and the iOS 26 SDK** or later; uploads built with
   older SDKs have been refused since April 28, 2026.
3. **Signing:** Apple Developer team in Xcode (Runner target), with the
   Sign in with Apple capability for `com.liftwatch.liftwatch`.
4. **Sign-in ids** if sign-in should be offered (docs/sign-in-setup.md).
   Without them the app simply has no sign-in, which is fine for review.
5. **Lock-screen widget and Live Activity:** add the `LiftWatchWidget`
   extension target in Xcode (docs/ios-widget-setup.md) to ship them. Until
   then the app hides the lock-screen switch and preview on iPhone, so
   reviewers see no control that does nothing.
6. **Privacy policy URL:** publish docs/privacy-policy.md (for example as the
   GitHub file link or on GitHub Pages) and enter the link.
7. **Support URL:** for example https://github.com/simeon06538/liftwatch-pl/issues.
8. **Screenshots:** 6.9-inch iPhone and 13-inch iPad (the app supports iPad).
   The demo meet shows every screen without a live event.

## App information

- **Name:** LiftWatch · **Subtitle / description / keywords:** docs/store-listing.md
- **Category:** Sports
- **Age rating questionnaire:** answer "None" / "No" throughout: no violence,
  no mature themes, no gambling, no unrestricted web access, no user-generated
  content, no messaging or social media features, no location sharing, no
  dating features → **4+**. (The questionnaire gained social-media questions
  in September 2026 and location-sharing and dating declarations, due by
  January 12, 2027.)
- **Export compliance:** the app uses only Apple's HTTPS; `Info.plist`
  declares `ITSAppUsesNonExemptEncryption = NO`, so no documentation is needed.

## App Privacy ("nutrition label")

**Data Not Collected** is accurate for builds without Google sign-in:
nothing is sent to the developer, and no data is used for tracking.

If the build offers **Sign in with Google**, Google's SDK receives the
person's name, email and Google account id to sign them in. Declare, to be
safe: *Contact Info › Name, Email Address* and *Identifiers › User ID*:
**App Functionality**, **linked to the user**, **not used for tracking**.
(Data from Sign in with Apple needs no declaration.)

The privacy manifest `ios/Runner/PrivacyInfo.xcprivacy` agrees: no
tracking, no collected data types, and UserDefaults declared with reasons
CA92.1 (the app's own settings) and 1C8F.1 (the App Group shared with the
widget).

## Notes for App Review

> LiftWatch follows powerlifting competitions live. No account is needed:
> open **Demo meet** on the first screen to see every feature with a
> simulated meet that works offline, or open any meet in the list.
>
> Sign in with Apple or Google is optional and only keeps a separate set of
> watched lifters per person on a shared device. Account data stays on the
> device; LiftWatch has no server. **Settings › Account › Delete account**
> deletes it (Google access is revoked; for Apple, no tokens are ever
> exchanged or stored, so there are none to revoke).
>
> Meet data comes from LiftingCast (used with permission) and OpenPowerlifting
> (public domain). LiftWatch is not affiliated with either or with any
> federation.

## Apple requirements this follows

| Requirement | How LiftWatch meets it |
| --- | --- |
| 2.1 App completeness: no placeholder content, no controls that do nothing | Own app icon (not Flutter's default); lock-screen controls hidden on iPhone until the widget extension ships |
| 4.8 Login services: offering Google sign-in requires an equivalent privacy-focused option | Sign in with Apple offered first, whenever Google is |
| 5.1.1(v) Account sign-in and deletion | No login required; in-app account deletion |
| 5.1.1 Data collection: ask for permissions only when needed | No notification prompt on iPhone (notifications are used only on other phones) |
| 5.1.2 Data use and sharing | No tracking, no ads, no analytics |
| 5.2.2 Third-party sites and services | LiftingCast permission still needed; OpenPowerlifting is public domain |
| Privacy manifests and required-reason APIs | `PrivacyInfo.xcprivacy` bundled in the app |
| Third-party SDK requirements (signed SDKs with privacy manifests) | GoogleSignIn 9 and Flutter's plugins ship their own manifests; `home_widget` and `sign_in_with_apple` have none, covered by the app's UserDefaults declaration |

Sources: https://developer.apple.com/app-store/review/guidelines/ ·
https://developer.apple.com/documentation/bundleresources/privacy-manifest-files ·
https://developer.apple.com/support/third-party-SDK-requirements/ ·
https://developer.apple.com/support/offering-account-deletion-in-your-app/ ·
https://developer.apple.com/app-store/app-privacy-details/ ·
https://developer.apple.com/support/upcoming-requirements/ ·
https://developer.apple.com/news/?id=tlur8uvi
