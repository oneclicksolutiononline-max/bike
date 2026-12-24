import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import '../api_client.dart';
import '../services/consents.dart';
import '../services/google_auth.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/motion.dart';
import '../widgets/opening.dart';
import 'profile_fields.dart';
import '../widgets/words.dart';
import '../l10n/tongue.dart';
import '../widgets/ios_ui.dart';
import 'approval_sheet.dart';
import 'language_screen.dart';
import 'legal_screen.dart';
import '../layout.dart';

/// Sign in with Google, on a sheet below the town the app opens with. A new
/// person then fills in their details once.
class LoginScreen extends StatefulWidget {
  final BikeApi api;

  /// The town goes on from where the opening is. Without it, it stands still.
  final Opening? town;

  final void Function(Map<String, dynamic> user) onSignedIn;
  const LoginScreen(
      {super.key, required this.api, this.town, required this.onSignedIn});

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
  late final Opening _town = widget.town ?? Opening.atRest();
  @override
  void dispose() {
    _email.dispose();
    _form.dispose();
    if (widget.town == null) _town.dispose();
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
    final closed = r.data['closed'];
    if (closed is Map && closed['token'] != null) {
      setState(() => _busy = false);
      return _closed(closed);
    }
    setState(() {
      _busy = false;
      if (!r.ok) {
        _error = r.isOffline ? 'No internet connection. Try again.' : r.error;
      }
    });
    return r.ok ? r : null;
  }

  /// They deleted this account a few days ago. It can still come back.
  Future<ApiResult?> _closed(Map closed) async {
    final until =
        Fmt.date(Fmt.ymd(DateTime.parse('${closed['erase_at']}').toLocal()));
    final what = await showCupertinoDialog<String>(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
              title: const Text('Have your account back?'),
              content: Text(
                  'You deleted it. Until $until everything can still come back.'),
              actions: [
                CupertinoDialogAction(
                    isDefaultAction: true,
                    onPressed: () => Navigator.pop(ctx, 'back'),
                    child: const Text('Bring everything back')),
                CupertinoDialogAction(
                    isDestructiveAction: true,
                    onPressed: () => Navigator.pop(ctx, 'new'),
                    child: const Text('Begin with a new account')),
                CupertinoDialogAction(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Not now')),
              ],
            ));
    if (what == null || !mounted) return null;
    if (what == 'new' &&
        !await confirmDialog(context,
            title: 'Delete the old records for good?',
            message: 'Nobody can bring them back then, My Bike neither.',
            action: 'Delete',
            destructive: true)) {
      return null;
    }
    if (!mounted) return null;
    return _call(
        '/api/auth/reopen', {'token': '${closed['token']}', 'what': what});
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
    // Before anything of theirs is kept.
    if (await askApproval(context, 'account') != true || !mounted) return;
    final lang = Tongue.code.value, at = DateTime.now();
    final r = await _call(
        '/api/auth/signup', {'signup_token': _signupToken, ..._form.values});
    if (r == null) return;
    Consents.early = (purpose: 'account', lang: lang, at: at);
    _continue(r.data);
  }

  void _toStart() => setState(() {
        _details = false;
        _error = null;
      });

  // Always light, as the town is.
  static const _p = BikePalette(false);
  @override
  Widget build(BuildContext context) => Theme(
        data: BikeTheme.light(),
        child: PopScope(
          canPop: !_details,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _toStart();
          },
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle.dark,
            child: Builder(
                builder: (context) => Scaffold(
                    body: _details ? _aboutYou(context) : _welcome(context))),
          ),
        ),
      );

  Widget _aboutYou(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _detailsForm(_p)),
        ),
      );

  Widget _welcome(BuildContext context) {
    final size = MediaQuery.sizeOf(context), tall = TownView.isTall(size);
    const p = _p;
    final sheet = Container(
      width: tall ? double.infinity : 400,
      margin: tall ? EdgeInsets.zero : const EdgeInsets.all(24),
      constraints:
          BoxConstraints(maxHeight: tall ? size.height * .67 : size.height),
      decoration: BoxDecoration(
          color: p.surface,
          borderRadius: tall
              ? const BorderRadius.vertical(top: Radius.circular(32))
              : BorderRadius.circular(32),
          boxShadow: const [
            BoxShadow(
                color: Color(0x33282420), blurRadius: 40, offset: Offset(0, 12))
          ]),
      child: SafeArea(
        top: false,
        left: false,
        right: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _start(p)),
        ),
      ),
    );
    return Stack(fit: StackFit.expand, children: [
      TownView(_town, tall: tall),
      ValueListenableBuilder(
        valueListenable: _town.lit,
        builder: (context, lit, child) => Stack(children: [
          if (!lit)
            PositionedDirectional(
              end: 20,
              bottom: 20 + MediaQuery.paddingOf(context).bottom,
              child: FilledButton(
                  style: FilledButton.styleFrom(
                      minimumSize: const Size(76, 48),
                      backgroundColor: const Color(0xB3FFFFFF),
                      foregroundColor: p.text),
                  onPressed: _town.skip,
                  child: const Text('Skip')),
            ),
          Align(
            alignment: tall ? Alignment.bottomCenter : Alignment.centerRight,
            child: AnimatedSlide(
              offset: lit ? Offset.zero : Offset(0, tall ? 1.05 : .12),
              duration: stillness(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 720),
              curve: Curves.easeOutCubic,
              child: AnimatedOpacity(
                opacity: lit || tall ? 1 : 0,
                duration: const Duration(milliseconds: 450),
                child: ExcludeFocus(
                    excluding: !lit,
                    child: ExcludeSemantics(
                        excluding: !lit,
                        child: IgnorePointer(ignoring: !lit, child: child))),
              ),
            ),
          ),
        ]),
        child: sheet,
      ),
    ]);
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
              style:
                  TextStyle(fontSize: Type.body, height: 1.4, color: _p.muted)),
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
              icon: Icon(context.backward, size: 25, color: _p.accent)),
        ),
      );

  List<Widget> _start(BikePalette p) => [
        Row(children: [
          ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.asset('assets/bike/icon.webp',
                  width: 50, height: 50, excludeFromSemantics: true)),
          const SizedBox(width: 12),
          Expanded(
            child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                    style: TextButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        backgroundColor: p.fill,
                        shape: const StadiumBorder()),
                    onPressed: () =>
                        pushPage(context, 'Language', const LanguageScreen()),
                    icon: Icon(CupertinoIcons.globe, size: 19, color: p.text),
                    label: Row(mainAxisSize: MainAxisSize.min, children: [
                      Flexible(
                        child: Text(own(Tongue.now.own),
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: Type.label,
                                fontWeight: FontWeight.w600,
                                color: p.text)),
                      ),
                      const SizedBox(width: 6),
                      Icon(CupertinoIcons.chevron_down,
                          size: 14, color: p.muted),
                    ]))),
          ),
        ]),
        const SizedBox(height: 16),
        _title('My Bike',
            'Trips, petrol, service and income of your bike in one place.'),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _busy ? null : _google,
          icon: const _GoogleMark(),
          label: Text(_busy ? 'Signing in' : 'Continue with Google'),
        ),
        _errorLine(p),
        const SizedBox(height: 14),
        Text(
            'New here? The same button creates your account. Your records stay in your own private space.',
            textAlign: TextAlign.center,
            style:
                TextStyle(fontSize: Type.small, height: 1.4, color: p.muted)),
        TextButton(
            onPressed: () =>
                pushPage(context, 'Privacy and terms', const LegalScreen()),
            child: Text('By going on you agree to privacy and terms',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: Type.small,
                    fontWeight: FontWeight.w500,
                    decoration: TextDecoration.underline,
                    decorationColor: p.muted,
                    color: p.muted))),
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
