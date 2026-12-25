import 'dart:async';
import 'dart:convert';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:printing/printing.dart';
import '../api_client.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import '../services/consents.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';
import '../widgets/words.dart';
import 'approval_sheet.dart';
import 'language_screen.dart';

const approvalIcons = {
  'account': CupertinoIcons.person_crop_circle,
  'location': CupertinoIcons.location,
  'journeys': CupertinoIcons.map,
  'photos': CupertinoIcons.camera,
  'voice': CupertinoIcons.mic,
  'ai': CupertinoIcons.sparkles,
  'crash': CupertinoIcons.heart,
};

/// With a [purpose] it says how things stand today, otherwise what was answered.
String approvalText(Map? s, [String? purpose]) {
  final day = DateTime.tryParse('${s?['at']}')?.toLocal();
  final on = day == null ? '' : Fmt.date(Fmt.ymd(day));
  return switch (s?['choice']) {
    'given' when purpose != null && !Consents.today(purpose, s?['version']) =>
      'The words have changed. Please read them again.',
    'given' => 'Agreed on $on',
    'taken_back' => 'Taken back on $on',
    'refused' => 'Not agreed',
    _ => 'Not asked yet',
  };
}

/// Everything the person agreed to, with the day, and each can be taken back.
class ApprovalsScreen extends StatefulWidget {
  final BikeApi api;

  /// Taking back the first one means deleting the account.
  final VoidCallback onDelete;
  const ApprovalsScreen({super.key, required this.api, required this.onDelete});

  @override
  State<ApprovalsScreen> createState() => _ApprovalsScreenState();
}

class _ApprovalsScreenState extends State<ApprovalsScreen> {
  Map<String, dynamic>? _all;
  Map<String, Notice> _words = const {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Consents.changed.addListener(_changed);
    unawaited(_load());
  }

  @override
  void dispose() {
    Consents.changed.removeListener(_changed);
    super.dispose();
  }

  void _changed() => mounted ? setState(() {}) : null;

  Future<void> _load() async {
    final words = {for (final p in Consents.all) p: await Consents.notice(p)};
    if (mounted) setState(() => _words = words);
    final r = await Consents.refresh(widget.api);
    if (mounted) setState(() => _all = r);
  }

  /// One page for the person's own papers.
  Future<void> _receipt() async {
    setState(() => _busy = true);
    try {
      final r = await Consents.refresh(widget.api) ?? _all;
      if (r == null) throw StateError('offline');
      final html = await receiptHtml(r);
      // ignore: deprecated_member_use
      final pdf = await Printing.convertHtml(html: html);
      await Printing.sharePdf(bytes: pdf, filename: 'my-bike-approvals.pdf');
    } catch (_) {
      if (mounted) {
        showSnack(
            context, 'That did not work. Check the internet and try again.',
            error: true);
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => AppPage(
        title: 'My approvals',
        children: [
          if (_words.isEmpty)
            const LoadingBlock()
          else ...[
            Section(
              footer:
                  'Each one is asked before it is used. Tap one to read it, to agree or to take it back.',
              children: [
                for (final p in Consents.all)
                  RowTile(
                      icon: approvalIcons[p]!,
                      title: own(_words[p]!.title),
                      subtitle: approvalText(Consents.of(p), p),
                      subtitleColor:
                          Consents.has(p) ? context.palette.success : null,
                      chevron: true,
                      onTap: () => pushPage(
                          context,
                          own(_words[p]!.title),
                          _Approval(
                              api: widget.api,
                              purpose: p,
                              title: _words[p]!.title,
                              rows: [
                                for (final r
                                    in (_all?['rows'] as List?) ?? const [])
                                  if (r is Map && r['purpose'] == p) r
                              ],
                              onDelete: widget.onDelete))),
              ],
            ),
            Section(
              footer:
                  'A PDF with what you agreed to, when, on which phone, and a seal that shows if anything was changed later.',
              children: [
                RowTile(
                    icon: CupertinoIcons.doc_text,
                    title: 'Save my digital approval',
                    chevron: true,
                    onTap: _busy ? null : _receipt),
              ],
            ),
            if (_busy) const LoadingBlock(),
          ],
        ],
      );
}

class _Approval extends StatelessWidget {
  final BikeApi api;
  final String purpose, title;
  final List<Map> rows;
  final VoidCallback onDelete;
  const _Approval(
      {required this.api,
      required this.purpose,
      required this.title,
      required this.rows,
      required this.onDelete});

  Future<void> _back(BuildContext context) async {
    if (purpose == 'account') return onDelete();
    if (!await confirmDialog(context,
        title: 'Take it back?',
        message: purpose == 'location'
            ? 'My Bike closes until you allow it again. Your records stay.'
            : 'It stops now. You can agree again at any time.',
        action: 'Take back',
        destructive: true)) {
      return;
    }
    await Consents.takeBack(purpose, api);
    if (context.mounted) showSnack(context, 'Taken back');
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
      valueListenable: Consents.changed,
      builder: (context, _, __) {
        final has = Consents.has(purpose);
        return AppPage(title: own(title), children: [
          NoticeView(purpose: purpose),
          has
              ? OutlinedButton(
                  onPressed: () => unawaited(_back(context)),
                  style: OutlinedButton.styleFrom(
                      foregroundColor: context.palette.danger),
                  child: Text(purpose == 'account'
                      ? 'Take back and delete my account'
                      : 'Take back'))
              : FilledButton(
                  onPressed: () => unawaited(Consents.agree(purpose)),
                  child: const Text('I agree')),
          const SizedBox(height: 18),
          if (rows.isNotEmpty)
            Section(header: 'What was said', children: [
              for (final r in rows.reversed)
                RowTile(
                    title: approvalText(r),
                    subtitle: own([
                      Fmt.time('${r['at']}'),
                      if (r['device'] != null) '${r['device']}',
                      if (r['app_version'] != null)
                        'My Bike ${r['app_version']}',
                    ].join(' · '))),
            ]),
        ]);
      });
}

/// The words as they were shown, in the language of each answer.
Future<String> receiptHtml(Map data) async {
  final e = const HtmlEscape();
  final out = StringBuffer();
  for (final r in (data['rows'] as List).cast<Map>()) {
    // Words that were changed since come from the server, as they were.
    final old = r['words'] as Map?;
    final n = old == null && Consents.today('${r['purpose']}', r['version'])
        ? await Consents.notice('${r['purpose']}', lang: '${r['lang']}')
        : null;
    final parts = [
      ...?n?.parts,
      for (final x in (old?['parts'] as List? ?? const []).cast<Map>())
        (head: '${x['head']}', text: '${x['text']}')
    ];
    final at = DateTime.tryParse('${r['at']}')?.toLocal();
    out.write(
        '<section><h2>${e.convert('${n?.title ?? old?['title'] ?? r['purpose']}')}</h2>'
        '<p class="when"><b>${e.convert(tr(approvalText(r)))}</b>, ${e.convert('${at ?? ''}'.split('.').first)}, ${e.convert('${r['device'] ?? ''}')}, My Bike ${e.convert('${r['app_version'] ?? ''}')}</p>');
    for (final x in parts) {
      out.write('<p><b>${e.convert(x.head)}:</b> ${e.convert(x.text)}</p>');
    }
    out.write('<p class="seal">${r['version']} · ${r['seal']}</p></section>');
  }
  return '<!doctype html><html><head><meta charset="utf-8"><style>@page{size:A4;margin:16mm}body{font:11pt/1.5 sans-serif;color:#14181c}h1{font-size:22pt;margin:0}h2{font-size:13pt;margin:0 0 2pt}section{border-top:1px solid #ccd1d6;padding:9pt 0;break-inside:avoid}p{margin:2pt 0}.when{color:#c43c08}.seal{font:7.5pt monospace;color:#666;word-break:break-all}.by{color:#555}</style></head><body>'
      '<h1>My Bike</h1><p class="by">One Click Solution</p><h2>${e.convert(tr('My digital approval'))}</h2><p>${e.convert(tr(data['whole'] == true ? 'Nothing in it was changed later.' : 'Something in it does not fit together.'))}</p>$out</body></html>';
}

/// Every permission with its own button, before the app opens. It stays closed
/// without the two that everything is counted from; the others are free, and
/// asked for again where they are used.
class PermissionScreen extends StatefulWidget {
  final VoidCallback onDone, onSignOut, onDelete;
  const PermissionScreen(
      {super.key,
      required this.onDone,
      required this.onSignOut,
      required this.onDelete});

  @override
  State<PermissionScreen> createState() => _PermissionScreenState();
}

class _PermissionScreenState extends State<PermissionScreen>
    with WidgetsBindingObserver {
  static const _free = ['photos', 'voice', 'ai'];
  static const _short = {
    'account': ('My records', 'Trips, petrol, bills and papers, kept for you'),
    'location': ('Location', 'Counts kilometres and petrol, shows the way'),
    'photos': ('Camera and photos', 'Reads bills and keeps your papers'),
    'voice': ('Voice', 'Speak instead of typing'),
    'ai': ('Claude AI', 'Answers from your own records'),
  };

  Map<String, bool> _ok = const {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Consents.changed.addListener(_look);
    unawaited(_look());
  }

  @override
  void dispose() {
    Consents.changed.removeListener(_look);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The answer may have been given in Android's settings.
    if (state == AppLifecycleState.resumed) unawaited(_look());
  }

  static Future<bool> _phone(String purpose) async {
    try {
      return switch (purpose) {
        'location' => await Consents.locationAllowed(),
        'photos' => await Permission.camera.isGranted,
        'voice' => await Permission.microphone.isGranted,
        _ => true,
      };
    } catch (_) {
      return false;
    }
  }

  Future<void> _look() async {
    final ok = {
      for (final p in _short.keys) p: Consents.has(p) && await _phone(p)
    };
    if (mounted) setState(() => _ok = ok);
  }

  /// First in our words, then in Android's.
  Future<void> _allow(String purpose) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (await Consents.need(purpose) && !await _phone(purpose)) {
        final never = purpose == 'location'
            ? await Geolocator.requestPermission() ==
                LocationPermission.deniedForever
            : await (purpose == 'photos'
                    ? Permission.camera
                    : Permission.microphone)
                .request()
                .isPermanentlyDenied;
        if (never) await openAppSettings();
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() => _busy = false);
    await _look();
  }

  Widget _row(String purpose) {
    final p = context.palette;
    final (title, text) = _short[purpose]!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      child: Row(children: [
        Icon(approvalIcons[purpose], size: 24, color: p.text),
        const SizedBox(width: 14),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style: const TextStyle(
                    fontSize: Type.body, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(text,
                style: TextStyle(
                    fontSize: Type.label, height: 1.35, color: p.muted)),
          ]),
        ),
        const SizedBox(width: 10),
        _ok[purpose] == true
            ? Semantics(
                label: tr('Allowed'),
                child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Icon(CupertinoIcons.checkmark_circle_fill,
                        size: 28, color: p.success)))
            : ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 124),
                child: FilledButton(
                    key: ValueKey('allow_$purpose'),
                    onPressed: _busy ? null : () => unawaited(_allow(purpose)),
                    style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 16)),
                    child: const FittedBox(
                        fit: BoxFit.scaleDown, child: Text('Allow')))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final open = Consents.needed.every((p) => _ok[p] == true);
    return Scaffold(
      body: SafeArea(
        child: Centred(
          most: 560,
          child: Column(children: [
            Expanded(
              child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
                  children: [
                    Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: TextButton.icon(
                            onPressed: () => pushPage(
                                context, 'Language', const LanguageScreen()),
                            icon: const Icon(CupertinoIcons.globe, size: 19),
                            label: Text(own(Tongue.now.own)))),
                    const Text('Permissions',
                        style: TextStyle(
                            fontSize: Type.title,
                            height: 1.2,
                            letterSpacing: -.9,
                            fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Text(
                        'Tap Allow to read what each one is for, and decide. You can take it back later in your profile.',
                        style: TextStyle(
                            height: 1.45, color: context.palette.muted)),
                    const SizedBox(height: 20),
                    Section(
                        header: 'Needed',
                        footer: 'My Bike does not open without these two.',
                        children: [for (final p in Consents.needed) _row(p)]),
                    Section(
                        header: 'Your choice',
                        footer:
                            'Without one of these only that thing does not work. My Bike asks again when you use it.',
                        children: [for (final p in _free) _row(p)]),
                    Wrap(alignment: WrapAlignment.center, children: [
                      TextButton(
                          onPressed: widget.onSignOut,
                          child: const Text('Sign out')),
                      TextButton(
                          onPressed: widget.onDelete,
                          child: const Text('Delete my account')),
                    ]),
                  ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                      onPressed: open ? widget.onDone : null,
                      child: const Text('Open My Bike'))),
            ),
          ]),
        ),
      ),
    );
  }
}
