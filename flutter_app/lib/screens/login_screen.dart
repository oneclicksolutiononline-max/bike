import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import '../api_client.dart';
import '../services/google_auth.dart';
import '../theme.dart';
import '../widgets/bike_hero.dart' show RollIn;
import '../widgets/motion.dart';
import 'profile_fields.dart';
import '../widgets/words.dart';
import '../l10n/tongue.dart';
import '../widgets/ios_ui.dart';
import 'language_screen.dart';
import '../layout.dart';

/// Sign in with Google. A new person then fills in their details once.
class LoginScreen extends StatefulWidget {
  final BikeApi api;

  final void Function(Map<String, dynamic> user) onSignedIn;
  const LoginScreen({super.key, required this.api, required this.onSignedIn});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  /// Google confirmed someone who has no account yet.
  bool _details = false;
  bool _busy = false;
  String? _error;
  final _email = TextEditingController();
  final _form = ProfileForm();
  String? _signupToken;
  @override
  void dispose() {
    _email.dispose();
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

  void _continue(Map<String, dynamic> d) {
    if (d['new_user'] == true) {
      _form.fill(d);
      setState(() {
        _signupToken = '${d['signup_token']}';
        _email.text = '${d['email']}';
        _details = true;
      });
      return;
    }
    unawaited(HapticFeedback.mediumImpact());
    widget.onSignedIn(Map<String, dynamic>.from(d['user'] as Map));
  }

  Future<void> _google() async {
    if (_busy) return;
    setState(() => _error = null);
    try {
      final token = await googleIdToken();
      if (token == null || !mounted) return;
      final r = await _call('/api/auth/google', {'id_token': token});
      if (r != null) _continue(r.data);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Google sign-in did not work. Check the internet connection and that this phone has a Google account.');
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
        _details = false;
        _error = null;
      });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return PopScope(
      canPop: !_details,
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
                    mainAxisAlignment: _details
                        ? MainAxisAlignment.start
                        : MainAxisAlignment.center,
                    children: _details ? _detailsForm(p) : _start(p),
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
                    fontSize: Type.title,
                    height: 1.12,
                    letterSpacing: -1.1,
                    fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 8),
          Text(text,
              style: TextStyle(
                  fontSize: Type.body,
                  height: 1.4,
                  color: context.palette.muted)),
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
                          fontSize: Type.label, height: 1.35, color: p.danger)),
                ),
              ),
      );

  Widget _back() => Align(
        alignment: AlignmentDirectional.centerStart,
        child: Transform.translate(
          offset: const Offset(-14, 0),
          child: IconButton(
              tooltip: tr('Back'),
              padding: const EdgeInsets.all(14),
              onPressed: _toStart,
              icon: Icon(context.backward,
                  size: 25, color: context.palette.accent)),
        ),
      );

  List<Widget> _start(BikePalette p) => [
        const SizedBox(height: 8),
        Center(
          child: TextButton.icon(
              onPressed: () =>
                  pushPage(context, 'Language', const LanguageScreen()),
              icon: Icon(CupertinoIcons.globe, size: 19, color: p.muted),
              label: Text(own(Tongue.now.own),
                  style: TextStyle(fontSize: Type.label, color: p.muted))),
        ),
        const SizedBox(height: 12),
        RollIn(child: Image.asset('assets/bike/bike.webp', semanticLabel: '')),
        const SizedBox(height: 26),
        Reveal(
          index: 2,
          child: _title('My Bike',
              'Trips, petrol, service and income of your bike in one place.'),
        ),
        const SizedBox(height: 22),
        Reveal(
          index: 4,
          child: FilledButton.icon(
            onPressed: _busy ? null : _google,
            icon: const _GoogleMark(),
            label: Text(_busy ? 'Signing in' : 'Continue with Google'),
          ),
        ),
        _errorLine(p),
        const SizedBox(height: 14),
        Reveal(
          index: 5,
          child: Text(
              'New here? The same button creates your account. Your records stay in your own private space.',
              textAlign: TextAlign.center,
              style:
                  TextStyle(fontSize: Type.small, height: 1.4, color: p.muted)),
        ),
        const SizedBox(height: 18),
      ];

  List<Widget> _detailsForm(BikePalette p) => [
        _back(),
        _title('About you',
            'There is no account for ${_email.text} yet. Fill this in to create one.'),
        const SizedBox(height: 18),
        ProfileFormFields(form: _form, email: _email.text),
        _errorLine(p),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _busy ? null : _create,
          child: Text(_busy ? 'Creating' : 'Create account'),
        ),
        const SizedBox(height: 20),
      ];
}

/// Google's G on a white disc.
class _GoogleMark extends StatelessWidget {
  const _GoogleMark();

  @override
  Widget build(BuildContext context) => Container(
      width: 30,
      height: 30,
      padding: const EdgeInsets.all(6),
      decoration:
          const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
      child: CustomPaint(painter: _GPainter()));
}

class _GPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, t = w * .2;
    final r = Rect.fromLTWH(t / 2, t / 2, w - t, w - t);
    void arc(double from, double sweep, Color c) => canvas.drawArc(
        r,
        from * math.pi / 180,
        sweep * math.pi / 180,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = t
          ..color = c);
    arc(-45, -100, const Color(0xFFEA4335));
    arc(-145, -70, const Color(0xFFFBBC05));
    arc(145, -100, const Color(0xFF34A853));
    arc(45, -45, const Color(0xFF4285F4));
    canvas.drawRect(Rect.fromLTRB(w * .5, w * .4, w, w * .6),
        Paint()..color = const Color(0xFF4285F4));
  }

  @override
  bool shouldRepaint(_GPainter old) => false;
}
