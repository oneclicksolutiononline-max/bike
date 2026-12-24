import 'dart:async';
import 'dart:io';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:uuid/uuid.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import '../services/faults.dart';
import '../services/sync_engine.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';
import '../widgets/words.dart';
import 'camera_screen.dart';

const _kinds = {
  'problem': 'Something is wrong',
  'idea': 'I have an idea',
  'other': 'Something else',
};

/// Writes to whoever runs My Bike, and shows what they answered.
class ReportScreen extends StatefulWidget {
  final BikeStore store;
  const ReportScreen({super.key, required this.store});

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  static const _most = 4;
  final _text = TextEditingController();
  final _photos = <({String id, File file})>[];
  String _kind = 'problem', _id = const Uuid().v4();
  String _version = '', _phone = '';
  bool _busy = false;
  List<Map> _sent = const [];

  BikeStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    unawaited(_about());
    unawaited(_load());
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _about() async {
    var version = '', phone = '';
    try {
      version = (await PackageInfo.fromPlatform()).version;
      phone = await const MethodChannel('com.mybike.my_bike/gps')
              .invokeMethod<String>('deviceName') ??
          '';
    } catch (_) {}
    if (mounted) {
      setState(() {
        _version = version;
        _phone = phone;
      });
    }
  }

  Future<void> _load() async {
    final r = await store.api.get('/api/feedback', cacheKey: 'feedback');
    if (!mounted || !r.ok) return;
    setState(() => _sent = [
          for (final x in (r.data['reports'] as List?) ?? const [])
            if (x is Map) x
        ]);
    // They are in sight now, so the bell need not say so any more.
    if (!r.fromCache &&
        _sent.any((x) => x['answer'] != null && x['read_at'] == null)) {
      await store.api.send('POST', '/api/feedback/read', body: const {});
      await store.refresh();
    }
  }

  Future<void> _add() async {
    final f = await takePhoto(context, hint: 'Take a photo or pick one');
    if (f == null || !mounted) return;
    setState(() => _photos.add((id: const Uuid().v4(), file: f)));
  }

  Future<void> _send() async {
    if (_busy) return;
    if (_text.text.trim().length < 3) {
      return showSnack(context, 'Write what is wrong or what you would like.',
          error: true);
    }
    setState(() => _busy = true);
    final r = await store.sync
        .submit(id: _id, type: 'report', path: '/api/feedback', body: {
      'client_id': _id,
      'kind': _kind,
      'text': _text.text.trim(),
      'version': _version,
      'device': _phone,
      'photos': [for (final x in _photos) 'file:${x.id}'],
    }, files: [
      for (final x in _photos) PendingFile(x.id, x.file.path, 'report', null)
    ]);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!r.ok) return showSnack(context, r.error, error: true);
    unawaited(HapticFeedback.mediumImpact());
    showSnack(
        context,
        r.kept
            ? 'Saved on this phone. It is sent once you are online.'
            : 'Thank you. The answer comes here.');
    setState(() {
      _text.clear();
      _photos.clear();
      _id = const Uuid().v4();
    });
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppPage(title: 'Report a problem', children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final MapEntry(:key, :value) in _kinds.entries)
          ChoiceChip(
              label: Text(value),
              selected: key == _kind,
              onSelected: (_) => setState(() => _kind = key)),
      ]),
      const SizedBox(height: 12),
      TextField(
          key: const ValueKey('report_text'),
          controller: _text,
          minLines: 5,
          maxLines: 12,
          maxLength: 4000,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
              alignLabelWithHint: true,
              counterText: '',
              labelText: tr('What happened, and what did you do before?'))),
      const SizedBox(height: 12),
      Wrap(spacing: 10, runSpacing: 10, children: [
        for (final x in _photos)
          Stack(clipBehavior: Clip.none, children: [
            ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.file(x.file,
                    width: 82, height: 82, fit: BoxFit.cover, cacheWidth: 246)),
            PositionedDirectional(
                top: -10,
                end: -10,
                child: IconButton(
                    tooltip: tr('Remove the photo'),
                    onPressed: () => setState(() => _photos.remove(x)),
                    icon: const Icon(CupertinoIcons.xmark_circle_fill,
                        color: Colors.white,
                        shadows: [Shadow(blurRadius: 6)]))),
          ]),
        if (_photos.length < _most)
          OutlinedButton.icon(
              onPressed: _busy ? null : _add,
              icon: const Icon(CupertinoIcons.camera, size: 20),
              label: const Text('Add a photo')),
      ]),
      const SizedBox(height: 14),
      FilledButton(
          onPressed: _busy ? null : _send,
          child: Text(_busy ? 'Sending' : 'Send')),
      const SizedBox(height: 10),
      if (_version.isNotEmpty && _phone.isNotEmpty)
        Text(
            'Sent with it: version $_version of My Bike and the kind of your phone, $_phone. Nothing else of yours.',
            style:
                TextStyle(fontSize: Type.small, height: 1.45, color: p.muted)),
      const SizedBox(height: 18),
      if (_sent.isNotEmpty) ...[
        Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text('What you sent',
                style: const TextStyle(
                    fontSize: Type.section, fontWeight: FontWeight.w700))),
        for (final x in _sent)
          Panel(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(own('${x['text']}'), style: const TextStyle(height: 1.45)),
              const SizedBox(height: 6),
              Text(Fmt.date('${x['created_at']}'.split('T').first),
                  style: TextStyle(fontSize: Type.small, color: p.muted)),
              if (x['answer'] != null) ...[
                const SizedBox(height: 12),
                Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                        color: p.fill, borderRadius: BorderRadius.circular(16)),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Answer of My Bike',
                              style: TextStyle(
                                  fontSize: Type.small,
                                  fontWeight: FontWeight.w700,
                                  color: p.accent)),
                          const SizedBox(height: 3),
                          Text(own('${x['answer']}'),
                              style: const TextStyle(height: 1.45)),
                        ])),
              ],
            ]),
          ),
      ],
      ValueListenableBuilder(
          valueListenable: Faults.on,
          builder: (context, on, _) => Section(
                  footer:
                      'It says what broke, in which version and on which kind of phone. Names, places and numbers are taken out first.',
                  children: [
                    RowTile(
                        title: 'Tell My Bike when the app has a fault',
                        trailing: CupertinoSwitch(
                            value: on,
                            activeTrackColor: BikeColors.activeGreen,
                            onChanged: (v) => unawaited(Faults.choose(v)))),
                  ])),
    ]);
  }
}
