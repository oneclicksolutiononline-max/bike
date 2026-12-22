import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../api_client.dart';
import '../services/code_catcher.dart';
import '../theme.dart';
import '../widgets/cockpit.dart';
import 'profile_fields.dart';

/// Sign in or create an account, with a code by email or with Google.
class LoginScreen extends StatefulWidget {
  final BikeApi api;

  /// Null hides the Google button.
  final String? googleClientId;
  final void Function(Map<String, dynamic> user) onSignedIn;
  const LoginScreen(
      {super.key,
      required this.api,
      required this.googleClientId,
      required this.onSignedIn});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

enum _Step { start, code, details }

class _LoginScreenState extends State<LoginScreen> {
  _Step _step = _Step.start;
  bool _creating = false;
  bool _busy = false;
  String? _error;
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _form = ProfileForm();
  String? _signupToken;
  int _wait = 0;
  Timer? _timer;
  late final _catcher = CodeCatcher(
    purpose: 'login',
    wantsCopied: () => mounted && _step == _Step.code && _code.text.isEmpty,
    onCode: (code, email) {
      if (!mounted || _busy || _step == _Step.details) return;
      setState(() {
        if (email != null) _email.text = email;
        _code.text = code;
        _step = _Step.code;
      });
      unawaited(_verify());
    },
  );

  @override
  void initState() {
    super.initState();
    _catcher.start();
  }

  @override
  void dispose() {
    _catcher.stop();
    _timer?.cancel();
    _email.dispose();
    _code.dispose();
    _form.dispose();
    super.dispose();
  }

  Future<ApiResult?> _call(String path, Map<String, dynamic> body) async {
    if (_busy) return null;
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await widget.api.send('POST', path, body: body);
    if (!mounted) return null;
    setState(() {
      _busy = false;
      if (!r.ok) {
        _error = r.isOffline ? 'No internet connection. Try again.' : r.error;
      }
    });
    return r.ok ? r : null;
  }

  Future<void> _sendCode() async {
    FocusScope.of(context).unfocus();
    final r = await _call('/api/auth/code', {'email': _email.text.trim()});
    if (r == null) return;
    _code.clear();
    setState(() {
      _step = _Step.code;
      _wait = 30;
    });
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_wait <= 1) t.cancel();
      if (mounted) setState(() => _wait--);
    });
  }

  Future<void> _verify() async {
    final r = await _call('/api/auth/code/verify',
        {'email': _email.text.trim(), 'code': _code.text.trim()});
    if (r != null) {
      _continue(r.data);
    } else {
      _code.clear();
    }
  }

  void _continue(Map<String, dynamic> d) {
    if (d['new_user'] == true) {
      _form.fill(d);
      setState(() {
        _signupToken = '${d['signup_token']}';
        _email.text = '${d['email']}';
        _step = _Step.details;
      });
      return;
    }
    unawaited(HapticFeedback.mediumImpact());
    widget.onSignedIn(Map<String, dynamic>.from(d['user'] as Map));
  }

  Future<void> _google() async {
    setState(() => _error = null);
    try {
      await GoogleSignIn.instance
          .initialize(serverClientId: widget.googleClientId);
      final a = await GoogleSignIn.instance.authenticate();
      final r = await _call(
          '/api/auth/google', {'id_token': a.authentication.idToken});
      if (r != null) _continue(r.data);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled || !mounted) return;
      setState(() =>
          _error = 'Google sign-in did not work. Use your email instead.');
    } catch (_) {
      if (mounted) {
        setState(() =>
            _error = 'Google sign-in did not work. Use your email instead.');
      }
    }
  }

  Future<void> _create() async {
    final problem = _form.problem;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    final r = await _call(
        '/api/auth/signup', {'signup_token': _signupToken, ..._form.values});
    if (r != null) _continue(r.data);
  }

  void _toStart() => setState(() {
        _step = _Step.start;
        _error = null;
      });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return PopScope(
      canPop: _step == _Step.start,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _toStart();
      },
      child: Scaffold(
        body: AnnotatedRegion<SystemUiOverlayStyle>(
          value:
              p.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: box.maxHeight),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisAlignment: _step == _Step.start
                        ? MainAxisAlignment.center
                        : MainAxisAlignment.start,
                    children: switch (_step) {
                      _Step.start => _start(p),
                      _Step.code => _codeStep(p),
                      _Step.details => _details(p),
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _title(String title, String text) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(title,
                style: const TextStyle(
                    fontSize: 32,
                    height: 1.12,
                    letterSpacing: -1.1,
                    fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 8),
          Text(text,
              style: TextStyle(
                  fontSize: 16, height: 1.4, color: context.palette.muted)),
        ],
      );

  Widget _errorLine(BikePalette p) => AnimatedSize(
        duration: const Duration(milliseconds: 180),
        child: _error == null
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Semantics(
                  liveRegion: true,
                  child: Text(_error!,
                      style: TextStyle(
                          fontSize: 14.5, height: 1.35, color: p.danger)),
                ),
              ),
      );

  Widget _back() => Align(
        alignment: Alignment.centerLeft,
        child: Transform.translate(
          offset: const Offset(-14, 0),
          child: IconButton(
              tooltip: 'Back',
              padding: const EdgeInsets.all(14),
              onPressed: _toStart,
              icon: Icon(CupertinoIcons.chevron_back,
                  size: 25, color: context.palette.accent)),
        ),
      );

  List<Widget> _start(BikePalette p) => [
        const SizedBox(height: 20),
        SizedBox(
          height: 176,
          child: CockpitGauge(
            value: 0.64,
            labels: const ['', '', '', '', ''],
            semanticLabel: 'My Bike',
            child: Icon(Icons.two_wheeler_rounded, size: 120, color: p.text),
          ),
        ),
        const SizedBox(height: 14),
        _title(
            _creating ? 'Create your account' : 'Welcome to My Bike',
            _creating
                ? 'Your trips, bills and income stay in your own private space.'
                : 'Trips, petrol, service and income of your bike in one place.'),
        const SizedBox(height: 26),
        if (widget.googleClientId != null) ...[
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(64, 58)),
            onPressed: _busy ? null : _google,
            icon: const Icon(Icons.g_mobiledata_rounded, size: 32),
            label: Text(
                _creating ? 'Sign up with Google' : 'Continue with Google'),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(children: [
              const Expanded(child: Divider()),
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text('or', style: TextStyle(color: p.muted))),
              const Expanded(child: Divider()),
            ]),
          ),
        ],
        AutofillGroup(
          child: TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            autocorrect: false,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => _sendCode(),
            decoration: const InputDecoration(labelText: 'Email'),
          ),
        ),
        _errorLine(p),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: _busy ? null : _sendCode,
          child: Text(_busy ? 'Sending code' : 'Continue with email'),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => setState(() {
            _creating = !_creating;
            _error = null;
          }),
          child: Text(_creating
              ? 'I already have an account'
              : 'New here? Create an account'),
        ),
        const SizedBox(height: 20),
      ];

  List<Widget> _codeStep(BikePalette p) => [
        _back(),
        _title('Enter the code',
            'Tap Open My Bike in the email we sent to ${_email.text.trim()}, or type its 6 digits. Check spam if you do not see it.'),
        const SizedBox(height: 28),
        AutofillGroup(
          child: TextField(
            controller: _code,
            autofocus: true,
            keyboardType: TextInputType.number,
            autofillHints: const [AutofillHints.oneTimeCode],
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            onChanged: (v) {
              if (v.length == 6) _verify();
            },
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 36,
                letterSpacing: 12,
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()]),
            decoration: const InputDecoration(hintText: '······'),
          ),
        ),
        _errorLine(p),
        const SizedBox(height: 18),
        FilledButton(
          onPressed: _busy ? null : _verify,
          child: Text(_busy ? 'Checking' : 'Continue'),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: _wait > 0 || _busy ? null : _sendCode,
          child: Text(_wait > 0 ? 'New code in $_wait s' : 'Send a new code'),
        ),
      ];

  List<Widget> _details(BikePalette p) => [
        _back(),
        _title(
            'About you',
            _creating
                ? 'You can add a photo and more later.'
                : 'There is no account for ${_email.text} yet. Fill this in to create one.'),
        const SizedBox(height: 24),
        ProfileFormFields(form: _form, email: _email.text),
        _errorLine(p),
        const SizedBox(height: 22),
        FilledButton(
          onPressed: _busy ? null : _create,
          child: Text(_busy ? 'Creating' : 'Create account'),
        ),
        const SizedBox(height: 28),
      ];
}
