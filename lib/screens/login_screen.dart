import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../ui/lucide.dart';
import '../core/config.dart';
import '../core/i18n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  static const _rememberKey = 'erp-login-remember';
  final _id = TextEditingController();
  final _pw = TextEditingController();
  bool _remember = true;
  bool _busy = false;
  bool _show = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      final v = p.getString(_rememberKey);
      if (v != null && mounted) setState(() => _id.text = v);
    });
  }

  Future<void> _submit() async {
    final id = _id.text.trim();
    if (id.isEmpty || _pw.text.isEmpty) {
      toast('Enter your account and password', error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final r = await AppSession.instance.signIn(id, _pw.text);
      if (!r.ok) {
        toast(loginErrorText(r), error: true);
      } else {
        final p = await SharedPreferences.getInstance();
        if (_remember) {
          await p.setString(_rememberKey, id);
        } else {
          await p.remove(_rememberKey);
        }
      }
    } catch (e) {
      toast('Could not create session. Try again.', error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  void dispose() {
    for (final c in [_id, _pw]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Center(child: ClipRRect(borderRadius: BorderRadius.circular(24), child: Image.asset('assets/logo.png', width: 88, height: 88))),
                const SizedBox(height: 16),
                const Text('ShRiAh Group ERP', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(tr('Sign in to continue'), textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
                const SizedBox(height: 24),
                FieldLabel('Username, mobile or email'),
                TextField(
                  key: const Key('login-id'),
                  controller: _id,
                  autofillHints: const [AutofillHints.username],
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(prefixIcon: Icon(Lucide.user)),
                ),
                FieldLabel('Password'),
                TextField(
                  key: const Key('login-pw'),
                  controller: _pw,
                  obscureText: !_show,
                  autofillHints: const [AutofillHints.password],
                  onSubmitted: (_) => _submit(),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Lucide.lock),
                    suffixIcon: IconButton(
                        tooltip: tr('Show or hide the password'),
                        icon: Icon(_show ? Lucide.eyeOff : Lucide.eye),
                        onPressed: () => setState(() => _show = !_show)),
                  ),
                ),
                const SizedBox(height: 8),
                CheckLine(tr('Remember me'), _remember, (v) => setState(() => _remember = v)),
                const SizedBox(height: 8),
                FilledButton(
                  key: const Key('login-submit'),
                  onPressed: _busy ? null : _submit,
                  child: _busy
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : Text(tr('Sign in')),
                ),
                TextButton(
                  key: const Key('login-forgot'),
                  // The reset link is sent by the web app; the test database has no such page.
                  onPressed: () async {
                    if (!isLiveDb) return toast('Test app: ask the owner for a new password.');
                    if (!await launchUrl(Uri.parse('https://shriah.shop/login'), mode: LaunchMode.externalApplication)) {
                      toast('Could not open the page', error: true);
                    }
                  },
                  child: Text(tr('Forgot password?')),
                ),
                const SizedBox(height: 16),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (final l in const [
                    ['en', 'English'],
                    ['bn', 'বাংলা'],
                    ['ar', 'العربية']
                  ])
                    TextButton(onPressed: () => I18n.instance.setLang(l[0]), child: Text(l[1])),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Same messages as the web login page (routes/login.tsx).
String loginErrorText(LoginResult r) {
  if (r.reason == 'inactive') return 'Your employee account is inactive. Please contact an administrator.';
  if (r.reason == 'locked') {
    final t = DateTime.tryParse(r.until ?? '')?.toUtc().add(const Duration(hours: 3));
    final at = t == null ? '' : ' (try again after ${t.hour % 12 == 0 ? 12 : t.hour % 12}:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'})';
    return 'Too many wrong passwords. Login is locked for 5 minutes$at.';
  }
  if (r.triesLeft == 1) return 'Wrong username or password. 1 try left before a 5-minute lock.';
  return 'Wrong username or password.';
}
