import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../brand.dart';
import '../api/client.dart';
import '../data/session.dart';
import '../data/update.dart';
import 'home.dart';
import 'account.dart';
import 'theme.dart';
import 'widgets.dart';

/// Quieter text that stays readable over the glow.
const _soft = AppColors.loginSoft;

class PmsMaterialApp extends StatelessWidget {
  const PmsMaterialApp({super.key, this.navigator, required this.home});
  final GlobalKey<NavigatorState>? navigator;
  final Widget home;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: brandName,
    navigatorKey: navigator,
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    builder: (_, child) => UpdatePrompt(child: child!),
    home: home,
  );
}

/// Lies over every page, so signing in or out doesn't remove it.
class UpdatePrompt extends StatelessWidget {
  const UpdatePrompt({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: storeUpdate,
    child: child,
    builder: (_, page, child) => Stack(
      children: [
        child!,
        if (page != null) ...[
          const BlockSemantics(
            child: ModalBarrier(dismissible: false, color: Colors.black54),
          ),
          AlertDialog(
            title: const Text('Update available'),
            content: const Text(
              'A new version of $brandName is in the App Store.',
            ),
            actions: [
              TextButton(
                onPressed: () => storeUpdate.value = null,
                child: const Text('Later'),
              ),
              TextButton(
                onPressed: () {
                  storeUpdate.value = null;
                  launchUrl(page, mode: LaunchMode.externalApplication);
                },
                child: const Text('Update'),
              ),
            ],
          ),
        ],
      ],
    ),
  );
}

/// Shows [signedIn] once someone is signed in, and its own pages until then.
class SessionGate extends StatelessWidget {
  const SessionGate(this.session, {super.key, required this.signedIn});
  final Session session;
  final Widget signedIn;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) => AnimatedSwitcher(
      duration: motion(context, 350),
      child: KeyedSubtree(
        key: ValueKey(session.state),
        child: session.state == SessionState.signedIn
            ? signedIn
            : PmsMaterialApp(home: _page()),
      ),
    ),
  );

  Widget _page() => switch (session.state) {
    SessionState.signedOut => LoginPage(session),
    SessionState.loading || SessionState.signedIn => const LoadingPage(),
    SessionState.offline => MessagePage(
      "Can't reach the server. Check your connection and try again.",
      action: 'Try again',
      onPressed: session.restore,
    ),
    SessionState.updateRequired => MessagePage(
      'This version of the app is too old. Please install the latest one.',
      action: 'Check again',
      onPressed: session.restore,
    ),
  };
}

class LoadingPage extends StatelessWidget {
  const LoadingPage({super.key});

  @override
  Widget build(BuildContext context) => const _DarkPage(
    children: [
      Center(
        child: CircularProgressIndicator(
          color: AppColors.mint,
          semanticsLabel: 'Loading',
        ),
      ),
    ],
  );
}

class MessagePage extends StatelessWidget {
  const MessagePage(
    this.text, {
    super.key,
    required this.action,
    required this.onPressed,
    this.onSignOut,
  });
  final String text, action;
  final VoidCallback onPressed;
  final VoidCallback? onSignOut;

  @override
  Widget build(BuildContext context) => _DarkPage(
    children: [
      const Icon(Icons.cloud_off_outlined, size: 48, color: AppColors.mint),
      const SizedBox(height: 16),
      Text(text, textAlign: TextAlign.center),
      const SizedBox(height: 24),
      GlassButton(action, kind: ButtonKind.mint, onPressed: onPressed),
      if (onSignOut != null)
        TextButton(
          onPressed: onSignOut,
          style: TextButton.styleFrom(foregroundColor: AppColors.onDark),
          child: const Text('Sign out'),
        ),
    ],
  );
}

/// Dark page with the logo, used before anyone is signed in.
class _DarkPage extends StatelessWidget {
  const _DarkPage({required this.children});
  final List<Widget> children;

  static Widget _glow(Alignment at, Color color) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: RadialGradient(
        center: at,
        radius: 1,
        colors: [color, color.withAlpha(0)],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.sidebar,
    body: Stack(
      fit: StackFit.expand,
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(gradient: AppColors.heroGradient),
        ),
        _glow(const Alignment(1.1, -.9), AppColors.glowDeep.withAlpha(0x80)),
        _glow(const Alignment(-1.2, .9), AppColors.glow.withAlpha(0x4D)),
        const DriftingWaves(),
        SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: DefaultTextStyle.merge(
                  style: const TextStyle(color: AppColors.onDark),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Image.asset(
                          brandLogo,
                          width: loginLogoSize.width,
                          height: loginLogoSize.height,
                          semanticLabel: brandCompany,
                        ),
                      ),
                      const SizedBox(height: 48),
                      for (final (i, child) in children.indexed)
                        Rise(i, child: child),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class LoginPage extends StatefulWidget {
  const LoginPage(this.session, {super.key});
  final Session session;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false, _hidden = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.session.signIn(_email.text, _password.text);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  InputDecoration _look(IconData icon, String hint, {Widget? suffix}) {
    OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: c, width: w),
    );
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: _soft),
      prefixIcon: Icon(icon, size: 20),
      suffixIcon: suffix,
      prefixIconColor: _soft,
      suffixIconColor: _soft,
      fillColor: const Color(0x1FFFFFFF),
      errorStyle: const TextStyle(color: _errorColor),
      contentPadding: const EdgeInsets.symmetric(vertical: 17),
      enabledBorder: border(const Color(0x66FFFFFF)),
      focusedBorder: border(AppColors.mint, 2),
      errorBorder: border(_errorColor),
      focusedErrorBorder: border(_errorColor, 2),
    );
  }

  static const _errorColor = Color(0xFFFFB4AB);

  @override
  Widget build(BuildContext context) => _DarkPage(
    children: [
      const Text(
        'Welcome back',
        style: TextStyle(
          fontSize: 36,
          height: 1.15,
          fontWeight: FontWeight.w700,
          letterSpacing: -1,
        ),
      ),
      const SizedBox(height: 8),
      const Text(
        'Sign in to see what needs you today.',
        style: TextStyle(fontSize: 15, color: _soft),
      ),
      const SizedBox(height: 28),
      Form(
        key: _form,
        child: AutofillGroup(child: _fields()),
      ),
    ],
  );

  Widget _fields() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Field(
        'Work email',
        TextFormField(
          controller: _email,
          validator: notEmpty,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          autocorrect: false,
          autofillHints: const [AutofillHints.username],
          style: const TextStyle(color: AppColors.onDark),
          cursorColor: AppColors.mint,
          decoration: _look(Icons.mail_outline, 'name@company.com'),
        ),
      ),
      const SizedBox(height: 4),
      Field(
        'Password',
        TextFormField(
          controller: _password,
          validator: (v) => v!.isEmpty ? 'Please fill this in' : null,
          obscureText: _hidden,
          // The keyboard must not learn the password while it is shown.
          autocorrect: false,
          enableSuggestions: false,
          autofillHints: const [AutofillHints.password],
          onFieldSubmitted: (_) => _signIn(),
          style: const TextStyle(color: AppColors.onDark),
          cursorColor: AppColors.mint,
          decoration: _look(
            Icons.lock_outline,
            'Your password',
            suffix: IconButton(
              tooltip: _hidden ? 'Show password' : 'Hide password',
              icon: Icon(
                _hidden
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 20,
              ),
              onPressed: () => setState(() => _hidden = !_hidden),
            ),
          ),
        ),
      ),
      if (_error != null)
        Rise(
          0,
          child: Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Semantics(
              liveRegion: true,
              child: Text(_error!, style: const TextStyle(color: _errorColor)),
            ),
          ),
        ),
      const SizedBox(height: 26),
      GlassButton(
        _busy ? 'Signing in…' : 'Sign in',
        kind: ButtonKind.mint,
        arrow: !_busy,
        onPressed: _busy ? null : _signIn,
      ),
      const SizedBox(height: 20),
      const Text(
        'Forgot your password? Ask your workspace admin for a reset link.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 13, color: _soft),
      ),
      TextButton(
        onPressed: () => openPrivacyPolicy(context, widget.session),
        style: TextButton.styleFrom(
          foregroundColor: AppColors.onDark,
          minimumSize: const Size(48, 48),
        ),
        child: const Text('Privacy policy'),
      ),
    ],
  );
}
