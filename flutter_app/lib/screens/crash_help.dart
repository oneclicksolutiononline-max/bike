import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../api_client.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import '../services/consents.dart';
import '../services/crash_help.dart';
import '../theme.dart';
import '../widgets/ios_ui.dart';
import '../widgets/words.dart';

/// Whom to tell after a crash, and a way to see that it works.
class CrashHelpScreen extends StatefulWidget {
  final BikeApi api;

  /// Whose family it is, for the message to them.
  final String name;

  /// Replaced in tests.
  @visibleForTesting
  static http.Client Function() newClient = http.Client.new;
  const CrashHelpScreen({super.key, required this.api, this.name = ''});

  @override
  State<CrashHelpScreen> createState() => _CrashHelpScreenState();
}

class _Person {
  final name = TextEditingController(),
      phone = TextEditingController(),
      email = TextEditingController();
  _Person([Map? p]) {
    name.text = '${p?['name'] ?? ''}';
    phone.text = '${p?['phone'] ?? ''}';
    email.text = '${p?['email'] ?? ''}';
  }
  bool get empty => [name, phone, email].every((c) => c.text.trim().isEmpty);
  Map<String, String> get said => {
        'name': name.text.trim(),
        'phone': phone.text.trim(),
        'email': email.text.trim()
      };
  void dispose() {
    for (final c in [name, phone, email]) {
      c.dispose();
    }
  }
}

class _CrashHelpScreenState extends State<CrashHelpScreen>
    with WidgetsBindingObserver {
  static const _most = 3;
  List<_Person>? _people;
  List _saved = const [];
  Map<String, dynamic> _phone = const {};
  String? _key, _why;
  bool _busy = false;

  bool get _on => _phone['on'] == true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final p in _people ?? const <_Person>[]) {
      p.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the settings of Android.
    if (state == AppLifecycleState.resumed) unawaited(_look());
  }

  Future<void> _look() async {
    final s = await CrashHelp.state();
    if (mounted) setState(() => _phone = s);
  }

  Future<void> _load() async {
    setState(() => _why = null);
    await _look();
    final r = await widget.api.get('/api/help');
    if (!mounted) return;
    if (!r.ok) return setState(() => _why = r.error);
    setState(() {
      _saved = (r.data['people'] as List?) ?? const [];
      _key = r.data['key'] as String?;
      _people = [for (final p in _saved) _Person(p as Map)];
      if (_people!.isEmpty) _people!.add(_Person());
    });
    // The words may be in another language since.
    if (_on) unawaited(_tell(true));
  }

  Future<void> _tell(bool on) async {
    await CrashHelp.set(
        on: on,
        key: _key,
        server: widget.api.baseUrl,
        people: _saved,
        name: widget.name);
    await _look();
  }

  Future<void> _save() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    if (_people!.any((p) => !p.empty) && !await Consents.need('crash')) return;
    if (!mounted) return;
    setState(() => _busy = true);
    final r = await widget.api.send('PUT', '/api/help', body: {
      'people': [
        for (final p in _people!)
          if (!p.empty) p.said
      ],
      'lang': Tongue.code.value,
    });
    if (!mounted) return;
    if (!r.ok) {
      setState(() => _busy = false);
      return showSnack(context, r.error, error: true);
    }
    _saved = (r.data['people'] as List?) ?? const [];
    _key = r.data['key'] as String?;
    if (_saved.isNotEmpty) {
      await CrashHelp.mayNotify();
      if (_saved.any((p) => (p as Map)['phone'] != null)) {
        await CrashHelp.mayCall();
        if (_phone['can_sms'] == true) await CrashHelp.maySms();
      }
    }
    await _tell(_saved.isNotEmpty);
    if (!mounted) return;
    setState(() => _busy = false);
    showSnack(
        context,
        _saved.isEmpty
            ? 'It is off now.'
            : 'Saved. My Bike watches over you on every trip now.');
  }

  /// From version 15 on Android keeps this from apps that do not come from the
  /// Play Store, until the person allows it once.
  Future<void> _allowSms() async {
    final may = await CrashHelp.maySms();
    await _look();
    if (may || !mounted) return;
    if (await confirmDialog(context,
        title: 'Allow messages',
        message:
            'Open the settings of My Bike. Tap the three dots at the top and then "Allow restricted settings", if it is there. Then: Permissions, SMS, Allow.',
        action: 'Open settings')) {
      await CrashHelp.openSettings();
    }
  }

  Future<void> _testSms() async {
    if (_busy ||
        !await confirmDialog(context,
            title: 'Send a test SMS?',
            message:
                'It goes from your SIM to everyone with a phone number. If your plan has no free SMS left, your operator charges for it.',
            action: 'Send') ||
        !mounted) {
      return;
    }
    setState(() => _busy = true);
    // The words may be from an earlier version.
    await _tell(_on);
    final r = await CrashHelp.trySms();
    if (!mounted) return;
    setState(() => _busy = false);
    showSnack(
        context,
        r.failed == 0 && r.sent > 0
            ? 'The test SMS is on its way. Ask whether it arrived.'
            : r.sent > 0
                ? 'Not every SMS could be sent. Check the numbers.'
                : 'The SMS could not be sent. Check the network and your SMS balance.',
        error: r.failed > 0 || r.sent == 0);
  }

  Future<void> _testMail() async {
    if (_busy || _key == null) return;
    setState(() => _busy = true);
    var sent = 0, failed = 0;
    final c = CrashHelpScreen.newClient();
    try {
      final r = await c
          .post(Uri.parse('${widget.api.baseUrl}/api/help/now'),
              headers: {'X-Help': _key!, 'Content-Type': 'application/json'},
              body: jsonEncode({
                'kind': 'test',
                'now': DateTime.now().millisecondsSinceEpoch
              }))
          .timeout(const Duration(seconds: 30));
      final d = jsonDecode(utf8.decode(r.bodyBytes)) as Map;
      sent = (d['sent'] as num?)?.toInt() ?? 0;
      failed = (d['failed'] as num?)?.toInt() ?? 1;
    } catch (_) {
      failed = 1;
    } finally {
      c.close();
    }
    if (!mounted) return;
    setState(() => _busy = false);
    showSnack(
        context,
        failed == 0
            ? 'The test e-mail is on its way. Ask whether it arrived.'
            : sent > 0
                ? 'Not every e-mail could be sent. Check the addresses.'
                : 'The e-mail could not be sent.',
        error: failed > 0);
  }

  Widget _field(TextEditingController c, String label, TextInputType kind) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
            controller: c,
            keyboardType: kind,
            autocorrect: false,
            textCapitalization: kind == TextInputType.name
                ? TextCapitalization.words
                : TextCapitalization.none,
            maxLength: kind == TextInputType.emailAddress ? 120 : 40,
            decoration: InputDecoration(labelText: tr(label), counterText: '')),
      );

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final people = _people;
    Widget line(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(text,
            style: const TextStyle(fontSize: Type.body, height: 1.45)));
    return AppPage(title: 'Help after a crash', children: [
      line(
          'If your phone feels a hard knock during a trip, and then you and the vehicle do not move, it rings for 30 seconds and asks whether you are all right.'),
      line(
          'If you do not answer, it calls the first person here and sends all of them the place, by SMS and by e-mail. The SMS goes from your SIM and needs no internet.'),
      const SizedBox(height: 8),
      if (_why != null) ...[
        Text(_why!, style: TextStyle(fontSize: Type.body, color: p.danger)),
        const SizedBox(height: 10),
        FilledButton(onPressed: _load, child: const Text('Try again')),
      ] else if (people == null)
        const LoadingBlock()
      else ...[
        if (_saved.isNotEmpty)
          Section(children: [
            RowTile(
                icon: CupertinoIcons.heart,
                title: 'Help after a crash',
                subtitle: 'During every trip that My Bike records',
                trailing: CupertinoSwitch(
                    value: _on,
                    activeTrackColor: BikeColors.activeGreen,
                    onChanged: _tell)),
          ]),
        if (_phone['sensor'] == false)
          Section(children: const [
            RowTile(
                icon: CupertinoIcons.exclamationmark_triangle,
                title: 'This phone cannot feel a hard knock',
                subtitle: 'It has no sensor for it, so this cannot work here.')
          ]),
        if (_on && _phone['may_call'] == false && _hasPhone)
          Section(children: [
            RowTile(
                icon: CupertinoIcons.phone,
                title: 'My Bike may not call yet',
                subtitle: 'Without it nobody is called. Tap to allow.',
                chevron: true,
                onTap: () async {
                  await CrashHelp.mayCall();
                  await _look();
                })
          ]),
        if (_on &&
            _phone['can_sms'] == true &&
            _phone['may_sms'] == false &&
            _hasPhone)
          Section(children: [
            RowTile(
                icon: CupertinoIcons.chat_bubble_text,
                title: 'My Bike may not send SMS yet',
                subtitle:
                    'Without internet it is the only message that arrives. Tap to allow.',
                chevron: true,
                onTap: _allowSms)
          ]),
        if (_on && _phone['may_show'] == false)
          Section(children: [
            RowTile(
                icon: CupertinoIcons.lock_open,
                title: 'Show it over the lock screen',
                subtitle: 'Android asks for this separately. Tap to allow.',
                chevron: true,
                onTap: CrashHelp.allowScreen)
          ]),
        for (final (i, x) in people.indexed) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 10),
            child: Text(
                i == 0
                    ? 'Who is called first'
                    : i == 1
                        ? 'Second person'
                        : 'Third person',
                style: const TextStyle(
                    fontSize: Type.heading, fontWeight: FontWeight.w700)),
          ),
          _field(x.name, 'Name', TextInputType.name),
          _field(x.phone, 'Phone number', TextInputType.phone),
          _field(x.email, 'E-mail address', TextInputType.emailAddress),
        ],
        if (people.length < _most)
          Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                  onPressed: () => setState(() => people.add(_Person())),
                  icon: const Icon(CupertinoIcons.add, size: 18),
                  label: const Text('Another person'))),
        const SizedBox(height: 8),
        FilledButton(
            onPressed: _busy ? null : _save,
            child: _busy
                ? const CupertinoActivityIndicator()
                : const Text('Save')),
        const SizedBox(height: 18),
        if (_saved.isNotEmpty)
          Section(children: [
            RowTile(
                icon: CupertinoIcons.play,
                title: 'Try it',
                subtitle: 'The phone rings and counts down. Nobody is called.',
                chevron: true,
                onTap: CrashHelp.tryIt),
            if (_hasPhone && _phone['may_sms'] == true)
              RowTile(
                  icon: CupertinoIcons.chat_bubble_text,
                  title: 'Send a test SMS',
                  subtitle: 'So that they know it, and you know that it works',
                  chevron: true,
                  onTap: _busy ? null : _testSms),
            if (_saved.any((x) => (x as Map)['email'] != null))
              RowTile(
                  icon: CupertinoIcons.mail,
                  title: 'Send a test e-mail',
                  subtitle: 'So that they know it, and it is not in spam',
                  chevron: true,
                  onTap: _busy ? null : _testMail),
          ]),
        Text(
            'It can miss a crash, or ask when nothing has happened. It does not call an ambulance: for that call 112.',
            style:
                TextStyle(fontSize: Type.small, height: 1.45, color: p.muted)),
      ],
    ]);
  }

  bool get _hasPhone => _saved.any((x) => (x as Map)['phone'] != null);
}
