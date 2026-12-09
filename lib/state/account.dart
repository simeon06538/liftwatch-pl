import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../l10n/l10n.dart';
/// Sign-in settings, passed at build time:
/// `flutter build ios --dart-define=GOOGLE_CLIENT_ID=… --dart-define=…`.
/// See docs/sign-in-setup.md for where each value comes from.
class AuthConfig {
  AuthConfig._();

  /// OAuth client id for iOS / the app (Google Cloud console). Empty = read
  /// from the platform configuration (Info.plist GIDClientID).
  static const googleClientId = String.fromEnvironment('GOOGLE_CLIENT_ID');

  /// "Web application" OAuth client id, needed for an id token on phones
  /// that are not iPhones.
  static const googleServerClientId = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');

  /// Sign in with Apple outside Apple devices: a Services ID and the
  /// redirect URL registered for it.
  static const appleServiceId = String.fromEnvironment('APPLE_SERVICE_ID');
  static const appleRedirectUri = String.fromEnvironment('APPLE_REDIRECT_URI');
}

enum SignInMethod { apple, google }

/// The signed-in person (their own details, kept only on this device).
class AppUser {
  const AppUser({required this.id, required this.method, this.name = '', this.email = '', this.photoUrl = ''});

  final String id;
  final SignInMethod method;
  final String name;
  final String email;
  final String photoUrl;

  String get displayName => name.isNotEmpty ? name : (email.isNotEmpty ? email : tr('Signed in'));

  Map<String, String> toJson() => {'id': id, 'm': method.name, 'n': name, 'e': email, 'p': photoUrl};

  static AppUser fromJson(Map<String, dynamic> j) => AppUser(
        id: j['id'] as String,
        method: SignInMethod.values.firstWhere((m) => m.name == j['m'], orElse: () => SignInMethod.google),
        name: j['n'] as String? ?? '',
        email: j['e'] as String? ?? '',
        photoUrl: j['p'] as String? ?? '',
      );
}

/// Why a sign-in did not finish, in words for the person.
class SignInFailure implements Exception {
  SignInFailure(this.message, {this.cancelled = false});
  final String message;

  /// The person closed the sign-in sheet: not an error worth showing.
  final bool cancelled;
  @override
  String toString() => message;
}

/// One way to sign in.
abstract class SignInProvider {
  SignInMethod get method;

  /// Whether this build can sign in this way on this device (its keys are
  /// set). The sign-in screen shows only the ways that can work.
  bool get available;
  Future<AppUser> signIn();
  Future<void> signOut();

  /// Withdraws LiftWatch's access to the account where the provider allows
  /// it (deleting an account).
  Future<void> revoke();
}

/// Google, through the platform's own Google account picker.
class GoogleProvider implements SignInProvider {
  bool _ready = false;

  @override
  SignInMethod get method => SignInMethod.google;

  /// iPhone, iPad and Mac need the iOS client id; other phones the web
  /// ("server") client id. Not in browsers or on desktops.
  @override
  bool get available {
    if (kIsWeb) return false;
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS || TargetPlatform.macOS => AuthConfig.googleClientId.isNotEmpty,
      TargetPlatform.android => AuthConfig.googleServerClientId.isNotEmpty,
      _ => false,
    };
  }

  Future<void> _init() async {
    if (_ready) return;
    await GoogleSignIn.instance.initialize(
      clientId: AuthConfig.googleClientId.isEmpty ? null : AuthConfig.googleClientId,
      serverClientId: AuthConfig.googleServerClientId.isEmpty ? null : AuthConfig.googleServerClientId,
    );
    _ready = true;
  }

  @override
  Future<AppUser> signIn() async {
    final g = GoogleSignIn.instance;
    await _init();
    if (!g.supportsAuthenticate()) {
      throw SignInFailure(tr('Google sign-in opens in the LiftWatch app on your phone or tablet.'));
    }
    try {
      final a = await g.authenticate();
      return AppUser(id: a.id, method: method, name: a.displayName ?? '', email: a.email, photoUrl: a.photoUrl ?? '');
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) throw SignInFailure(tr('Sign-in cancelled.'), cancelled: true);
      throw SignInFailure(e.code == GoogleSignInExceptionCode.clientConfigurationError
          ? tr('Google sign-in isn\'t set up in this build yet (OAuth client id missing).')
          : tr('Google sign-in failed: {0}', [e.description ?? e.code.name]));
    }
  }

  @override
  Future<void> signOut() async {
    if (_ready) await GoogleSignIn.instance.signOut();
  }

  /// Disconnects LiftWatch from the Google account (revokes its access).
  @override
  Future<void> revoke() async {
    await _init();
    await GoogleSignIn.instance.disconnect();
  }
}

/// Sign in with Apple: the system sheet on iPhone, iPad and Mac; elsewhere
/// Apple's web sign-in with the configured Services ID.
class AppleProvider implements SignInProvider {
  @override
  SignInMethod get method => SignInMethod.apple;

  static bool get _native => !kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS);

  /// Always on Apple devices; elsewhere once a Services ID is set.
  @override
  bool get available => _native || (AuthConfig.appleServiceId.isNotEmpty && AuthConfig.appleRedirectUri.isNotEmpty);

  @override
  Future<AppUser> signIn() async {
    final native = _native;
    if (!available) {
      throw SignInFailure(tr('Sign in with Apple isn\'t set up for this device yet (Services ID missing).'));
    }
    try {
      final c = await SignInWithApple.getAppleIDCredential(
        scopes: [AppleIDAuthorizationScopes.email, AppleIDAuthorizationScopes.fullName],
        webAuthenticationOptions: native
            ? null
            : WebAuthenticationOptions(clientId: AuthConfig.appleServiceId, redirectUri: Uri.parse(AuthConfig.appleRedirectUri)),
      );
      final id = c.userIdentifier ?? '';
      if (id.isEmpty) throw SignInFailure(tr('Apple did not return an account id.'));
      // Apple shares the name and email on the first sign-in only.
      final name = [c.givenName, c.familyName].whereType<String>().where((s) => s.isNotEmpty).join(' ');
      return AppUser(id: id, method: method, name: name, email: c.email ?? '');
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) throw SignInFailure(tr('Sign-in cancelled.'), cancelled: true);
      throw SignInFailure(tr('Sign in with Apple failed: {0}', [e.message]));
    }
  }

  @override
  Future<void> signOut() async {
    // Apple has no sign-out call: forgetting the account here is enough.
  }

  /// Nothing to revoke: LiftWatch never exchanges Apple's one-time code for
  /// tokens (there is no LiftWatch server), so no Apple tokens exist. People
  /// remove the app from their Apple ID in Settings, as the app explains.
  @override
  Future<void> revoke() async {}
}

/// The account signed in on this device (Apple or Google), remembered
/// between launches. Nothing about it leaves the phone.
class AccountController extends ChangeNotifier {
  AccountController({this.prefs, Map<SignInMethod, SignInProvider>? providers})
      : providers = providers ?? {SignInMethod.apple: AppleProvider(), SignInMethod.google: GoogleProvider()};

  SharedPreferences? prefs;
  final Map<SignInMethod, SignInProvider> providers;

  static const storageKey = 'account.v1';

  AppUser? user;
  SignInMethod? busy;
  String? error;

  bool get signedIn => user != null;

  /// The ways to sign in that work in this build, Apple first.
  List<SignInMethod> get methods => [
        for (final m in SignInMethod.values)
          if (providers[m]?.available ?? false) m,
      ];

  /// Where this account's own data is stored ('' = the device's).
  String get storagePrefix {
    final u = user;
    return u == null ? '' : 'acct.${u.method.name}.${u.id}.';
  }

  Future<void> load() async {
    prefs ??= await SharedPreferences.getInstance();
    final raw = prefs!.getString(storageKey);
    if (raw != null) {
      try {
        user = AppUser.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {
        user = null;
      }
    }
    notifyListeners();
  }

  /// Signs in with [method]. Returns true when signed in.
  Future<bool> signIn(SignInMethod method) async {
    if (busy != null) return false;
    busy = method;
    error = null;
    notifyListeners();
    try {
      final u = await providers[method]!.signIn();
      // Apple's later sign-ins carry no name: keep the one we have.
      final old = user;
      user = old != null && old.id == u.id && u.name.isEmpty
          ? AppUser(id: u.id, method: u.method, name: old.name, email: u.email.isEmpty ? old.email : u.email, photoUrl: old.photoUrl)
          : u;
      await prefs?.setString(storageKey, jsonEncode(user!.toJson()));
      return true;
    } on SignInFailure catch (e) {
      if (!e.cancelled) error = e.message;
      return false;
    } catch (e) {
      error = tr('Sign-in failed: {0}', [e]);
      return false;
    } finally {
      busy = null;
      notifyListeners();
    }
  }

  /// Deletes the account from LiftWatch: the sign-in and every watch list
  /// saved under it are erased from this device, and the provider's access
  /// is withdrawn where it can be. Lists kept while signed out stay.
  Future<void> deleteAccount() async {
    final u = user;
    if (u == null) return;
    final prefix = storagePrefix;
    user = null;
    error = null;
    notifyListeners();
    final p = prefs;
    if (p != null) {
      await p.remove(storageKey);
      for (final k in p.getKeys().where((k) => k.startsWith(prefix)).toList()) {
        await p.remove(k);
      }
    }
    try {
      await providers[u.method]?.revoke();
    } catch (_) {
      // Erased here either way; the provider may be unreachable offline.
    }
  }

  Future<void> signOut() async {
    final u = user;
    user = null;
    error = null;
    notifyListeners();
    await prefs?.remove(storageKey);
    if (u != null) {
      try {
        await providers[u.method]?.signOut();
      } catch (_) {
        // Already forgotten here.
      }
    }
  }
}
