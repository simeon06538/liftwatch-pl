# Sign-in setup (Apple and Google)

LiftWatch lets people sign in with **Apple** or **Google**. Signing in keeps
watch lists per account, so two people sharing a phone or iPad each keep
their own lifters. Account details are stored only on the device
(`lib/state/account.dart`); nothing is sent to a LiftWatch server.

The code is complete. What it needs from you are the IDs that tie a build
to your Apple Developer and Google Cloud accounts. Until a build has them,
the matching button is hidden and Settings says "Sign-in isn't set up in
this build". No button is shown that can only fail.

| Where | Apple | Google |
| --- | --- | --- |
| iPhone / iPad | Works once the capability is on (step A1) | `GOOGLE_CLIENT_ID` + URL scheme (G1, G2) |
| Other phones and tablets | Services ID + redirect (A2) | `GOOGLE_SERVER_CLIENT_ID` + SHA-1 (G3) |
| Web preview | Hidden | Hidden |

Bundle id / application id: `com.liftwatch.liftwatch`.

---

## Apple

### A1. iPhone and iPad (native sheet)

1. In the Apple Developer portal, go to **Certificates, IDs & Profiles → Identifiers**,
   open `com.liftwatch.liftwatch` and tick **Sign in with Apple**.
2. In Xcode, select the Runner target, then **Signing & Capabilities**, and pick your team.
   The project already points at `ios/Runner/Runner.entitlements`, which
   requests the capability, so automatic signing adds it to the profile.
3. Done. The button shows on every iPhone and iPad build.

Apple shares the person's name and email **only the first time** they sign
in. LiftWatch keeps them from that first sign-in (`AccountController.signIn`).

### A2. Other phones (Apple's web sign-in)

1. **Identifiers → +** → **Services IDs**, e.g. `com.liftwatch.signin`.
   Enable Sign in with Apple and configure it:
   - Primary App ID: `com.liftwatch.liftwatch`
   - Domain: the domain of your redirect server
   - Return URL: e.g. `https://auth.example.com/callbacks/sign_in_with_apple`
2. The return URL must forward to the app with:
   `intent://callback?<the POST body as a query string>#Intent;package=com.liftwatch.liftwatch;scheme=signinwithapple;end`
   (a few-line server function; see the `sign_in_with_apple` package README).
   The app side is already in `android/app/src/main/AndroidManifest.xml`
   (`SignInWithAppleCallback`).
3. Build with:
   ```
   --dart-define=APPLE_SERVICE_ID=com.liftwatch.signin
   --dart-define=APPLE_REDIRECT_URI=https://auth.example.com/callbacks/sign_in_with_apple
   ```

## Google

Create the clients in **Google Cloud console → APIs & Services → Credentials**,
after setting up the OAuth consent screen (app name LiftWatch, scopes
`email` and `profile`).

### G1. iOS client id

Create an OAuth client of type **iOS** with bundle id `com.liftwatch.liftwatch`.
Build with:
```
--dart-define=GOOGLE_CLIENT_ID=1234567890-abcdefg.apps.googleusercontent.com
```

### G2. iOS URL scheme

Google sends the person back to the app through the reversed client id.
Put it in `ios/Flutter/Auth.xcconfig`:
```
GOOGLE_REVERSED_CLIENT_ID = com.googleusercontent.apps.1234567890-abcdefg
```
`Info.plist` already lists `$(GOOGLE_REVERSED_CLIENT_ID)` under `CFBundleURLTypes`.

### G3. Other phones

1. Create a client of type **Android** with package `com.liftwatch.liftwatch`
   and the SHA-1 of your signing key (`keytool -list -v -keystore <keystore>`;
   add both the debug and the release key).
2. Create a client of type **Web application**. Its id is the "server client id".
3. Build with:
   ```
   --dart-define=GOOGLE_SERVER_CLIENT_ID=1234567890-web.apps.googleusercontent.com
   ```

## A full release build

```
flutter build ipa \
  --dart-define=GOOGLE_CLIENT_ID=... 

flutter build appbundle \
  --dart-define=GOOGLE_SERVER_CLIENT_ID=... \
  --dart-define=APPLE_SERVICE_ID=... \
  --dart-define=APPLE_REDIRECT_URI=...
```

## App Store notes

- Apple requires Sign in with Apple whenever another social sign-in is
  offered (guideline 4.8). Both are offered, Apple first.
- Sign-in is optional: every feature works signed out.
- Signing out forgets the account on the device. Apple has no sign-out call;
  Google's `signOut` is called.

## Where it lives

| File | What |
| --- | --- |
| `lib/state/account.dart` | `AuthConfig` (the dart-defines), `AppleProvider`, `GoogleProvider`, `AccountController` |
| `lib/ui/settings_sheet.dart` | The Account panel: the official Apple button, the Google button, the signed-in row |
| `lib/state/meet_controller.dart` | `_loadWatch` / `_saveWatch` / `_onAccount`: watch lists per account |
| `ios/Runner/Runner.entitlements` | Sign in with Apple capability |
| `ios/Flutter/Auth.xcconfig` | Google URL scheme |
| `android/app/src/main/AndroidManifest.xml` | Apple web sign-in callback |
| `test/account_test.dart` | Sign-in, cancel, failure, sign-out, per-account watch lists, hidden buttons |
