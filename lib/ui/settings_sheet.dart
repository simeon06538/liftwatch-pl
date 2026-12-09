import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../state/account.dart';
import '../state/app_settings.dart';
import 'app.dart';
import 'theme.dart';
import 'widgets.dart';

import '../l10n/l10n.dart';

/// Languages the app is translated into: (tag, name in that language).
void showSettingsSheet(BuildContext context) {
  Haptic.tap();
  showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => const SettingsSheet());
}

/// Appearance, language, haptics and the signed-in account.
class SettingsSheet extends StatelessWidget {
  const SettingsSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final c = MeetScope.of(context);
    final settings = c.settings;
    final account = c.account;
    return ListenableBuilder(
      listenable: Listenable.merge([settings, account]),
      builder: (context, _) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.85,
        maxChildSize: 0.95,
        builder: (context, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          children: [
            Text(tr('Settings'), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
            SectionTitle(tr('Account')),
            _AccountPanel(account: account),
            SectionTitle(tr('Appearance')),
            SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: ThemeMode.system, label: Text(tr('System')), icon: Icon(Icons.brightness_auto_rounded)),
                ButtonSegment(value: ThemeMode.light, label: Text(tr('Light')), icon: Icon(Icons.light_mode_rounded)),
                ButtonSegment(value: ThemeMode.dark, label: Text(tr('Dark')), icon: Icon(Icons.dark_mode_rounded)),
              ],
              selected: {settings.themeMode},
              onSelectionChanged: (s) {
                Haptic.select();
                settings.setThemeMode(s.first);
              },
            ),
            SectionTitle(tr('Language')),
            Glass(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  _LanguageTile(title: tr('Phone language'), selected: settings.locale == null, onTap: () => settings.setLocale(null)),
                  for (final (tag, name) in appLanguages)
                    _LanguageTile(
                      title: name,
                      selected: settings.locale?.languageCode == tag,
                      onTap: () => settings.setLocale(Locale(tag)),
                    ),
                ],
              ),
            ),
            SectionTitle(tr('Feel')),
            Glass(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: SwitchListTile.adaptive(
                value: settings.haptics,
                onChanged: (v) {
                  settings.setHaptics(v);
                  Haptic.enabled = v;
                  Haptic.select();
                },
                title: Text(tr('Haptic taps')),
                subtitle: Text(tr('A light tap under buttons, tabs and results'), style: TextStyle(color: LW.text2, fontSize: 12.5)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LanguageTile extends StatelessWidget {
  const _LanguageTile({required this.title, required this.selected, required this.onTap});
  final String title;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(title),
    trailing: selected ? Icon(Icons.check_rounded, color: LW.accent2) : null,
    onTap: () {
      Haptic.select();
      onTap();
    },
  );
}

extension<T> on T {
  R let<R>(R Function(T) f) => f(this);
}

/// Asks before deleting the account, saying exactly what goes.
Future<void> _confirmDelete(BuildContext context, AccountController account, AppUser u) async {
  Haptic.tap();
  final ok = await showAdaptiveDialog<bool>(
    context: context,
    builder: (context) => AlertDialog.adaptive(
      title: Text(tr('Delete your account?')),
      content: Text([
        tr('This removes your account and the watch lists saved with it from this device. Lifters you follow while signed out are kept.'),
        if (u.method == SignInMethod.apple)
          tr('To stop using your Apple ID with LiftWatch entirely, open Settings, tap your name, then Sign-In & Security, then Sign in with Apple.'),
      ].join('\n\n')),
      actions: [
        adaptiveAction(context: context, onPressed: () => Navigator.pop(context, false), child: Text(tr('Cancel'))),
        adaptiveAction(
          context: context,
          destructive: true,
          onPressed: () => Navigator.pop(context, true),
          child: Text(tr('Delete')),
        ),
      ],
    ),
  );
  if (ok == true) {
    Haptic.heavy();
    await account.deleteAccount();
  }
}

/// A dialog button that looks native on each platform.
Widget adaptiveAction({required BuildContext context, required VoidCallback onPressed, required Widget child, bool destructive = false}) {
  final apple = Theme.of(context).platform == TargetPlatform.iOS || Theme.of(context).platform == TargetPlatform.macOS;
  if (apple) return CupertinoDialogAction(onPressed: onPressed, isDestructiveAction: destructive, child: child);
  return TextButton(
    style: destructive ? TextButton.styleFrom(foregroundColor: LW.red) : null,
    onPressed: onPressed,
    child: child,
  );
}

class _AccountPanel extends StatelessWidget {
  const _AccountPanel({required this.account});
  final AccountController account;

  @override
  Widget build(BuildContext context) {
    final u = account.user;
    if (u != null) {
      return Glass(
        child: Row(
          children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: LW.accent.withValues(alpha: 0.25),
              child: Icon(u.method == SignInMethod.apple ? Icons.apple : Icons.account_circle_rounded, color: LW.text),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(u.displayName, style: const TextStyle(fontWeight: FontWeight.w800)),
                  Text(
                    u.method == SignInMethod.apple
                        ? tr('Signed in with Apple · your watch lists')
                        : tr('Signed in with Google · your watch lists'),
                    style: TextStyle(color: LW.text2, fontSize: 12.5),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () {
                Haptic.tap();
                account.signOut();
              },
              child: Text(tr('Sign out')),
            ),
          ],
        ),
      ).let((row) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              row,
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  style: TextButton.styleFrom(foregroundColor: LW.red),
                  onPressed: () => _confirmDelete(context, account, u),
                  child: Text(tr('Delete account')),
                ),
              ),
            ],
          ));
    }
    final methods = account.methods;
    if (methods.isEmpty) {
      // No sign-in keys in this build: no buttons that could only fail.
      return Glass(
        child: Row(
          children: [
            Icon(Icons.person_outline_rounded, color: LW.text2),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                tr('Sign-in isn\'t set up in this build. Your watch lists are kept on this device.'),
                style: TextStyle(color: LW.text2, fontSize: 12.5),
              ),
            ),
          ],
        ),
      );
    }
    return Glass(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('Sign in and your watch lists are kept per account, so people sharing a phone or iPad each keep their own lifters.'),
            style: TextStyle(color: LW.text2, fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          if (methods.contains(SignInMethod.apple))
            SizedBox(
              height: 48,
              child: SignInWithAppleButton(
                text: tr('Sign in with Apple'),
                style: LW.dark ? SignInWithAppleButtonStyle.white : SignInWithAppleButtonStyle.black,
                borderRadius: const BorderRadius.all(Radius.circular(12)),
                onPressed: () {
                  Haptic.tap();
                  account.signIn(SignInMethod.apple);
                },
              ),
            ),
          if (methods.length > 1) const SizedBox(height: 10),
          if (methods.contains(SignInMethod.google))
            SizedBox(
              height: 48,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  side: BorderSide(color: LW.glassBorder, width: 1.4),
                  backgroundColor: LW.dark ? const Color(0xFF1F1F1F) : Colors.white,
                  foregroundColor: LW.dark ? Colors.white : const Color(0xFF1F1F1F),
                ),
                onPressed: account.busy != null
                    ? null
                    : () {
                        Haptic.tap();
                        account.signIn(SignInMethod.google);
                      },
                icon: const _GoogleMark(),
                label: Text(
                  account.busy == SignInMethod.google ? tr('Signing in…') : tr('Sign in with Google'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          if (account.error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(account.error!, style: TextStyle(color: LW.red, fontSize: 12.5)),
            ),
        ],
      ),
    );
  }
}

/// The four-colour "G" drawn in place (no network image).
class _GoogleMark extends StatelessWidget {
  const _GoogleMark();

  @override
  Widget build(BuildContext context) => SizedBox(width: 20, height: 20, child: CustomPaint(painter: _GPainter()));
}

class _GPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(2, 2, size.width - 4, size.height - 4);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.18;
    const sweep = 3.14159 / 2;
    for (final (i, c) in [(0, 0xFF4285F4), (1, 0xFF34A853), (2, 0xFFFBBC05), (3, 0xFFEA4335)]) {
      p.color = Color(c);
      canvas.drawArc(r, -0.3 + i * sweep, sweep * (i == 0 ? 0.75 : 1), false, p);
    }
    p
      ..color = const Color(0xFF4285F4)
      ..style = PaintingStyle.fill;
    canvas.drawRect(Rect.fromLTWH(size.width / 2, size.height / 2 - size.width * 0.09, size.width / 2 - 2, size.width * 0.18), p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
