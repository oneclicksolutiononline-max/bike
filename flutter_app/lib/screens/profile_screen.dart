import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../state/account.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import 'number_check.dart';
import '../widgets/cockpit.dart';
import '../widgets/ios_ui.dart';
import 'camera_screen.dart';
import 'crop_screen.dart';
import 'modals.dart' show showBikeSheet;
import 'profile_fields.dart';
import '../widgets/media_image.dart';
import '../widgets/words.dart';
import '../l10n/tongue.dart';
import '../layout.dart';

class Avatar extends StatelessWidget {
  final Account account;
  final double size;
  const Avatar({super.key, required this.account, this.size = 60});

  @override
  Widget build(BuildContext context) {
    final key = account['photo_key'];
    final letters = Center(
      child: Text(account.initials,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
              fontSize: size * 0.38,
              fontWeight: FontWeight.w600,
              color: Colors.white)),
    );
    return ClipOval(
      child: Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(
            gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF6A6E76), Color(0xFF1E2024)])),
        child: key == null
            ? letters
            : Image(
                image: MediaImage(account.api, key),
                gaplessPlayback: true,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => letters),
      ),
    );
  }
}

/// Takes or picks a photo, lets the person cut it, and saves it.
Future<void> changePhoto(
    BuildContext context, Account account, ValueChanged<bool> onBusy) async {
  final f = await takePhoto(context, hint: 'Take a photo or pick one');
  if (f == null || !context.mounted) return;
  final cut = await cropPhoto(context, f, circle: true);
  if (cut == null || !context.mounted) return;
  onBusy(true);
  String? error;
  try {
    final key = await account.api.uploadFile(cut, 'profile');
    error = await account.save({'photo_key': key});
  } catch (_) {
    error = 'The photo could not be uploaded.';
  }
  onBusy(false);
  if (error != null && context.mounted) showSnack(context, error, error: true);
}

class ProfileScreen extends StatefulWidget {
  final Account account;
  final BikeStore store;
  const ProfileScreen({super.key, required this.account, required this.store});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _uploading = false;

  /// Whether numbers are checked at all, and the one that was.
  Map _number = const {};

  @override
  void initState() {
    super.initState();
    unawaited(_askNumber());
  }

  Future<void> _askNumber() async {
    final r = await a.api.get('/api/number');
    if (mounted && r.ok) setState(() => _number = r.data);
  }

  Future<void> _checkNumber() async {
    if (!await NumberCheckScreen.open(context, a.api) || !mounted) return;
    await _askNumber();
    // The server wrote the number into the details.
    final r = await a.api.get('/api/profile');
    if (r.ok) await a.set(Map<String, dynamic>.from(r.data['profile'] as Map));
  }

  Account get a => widget.account;

  Future<void> _photo() => changePhoto(
      context, a, (busy) => mounted ? setState(() => _uploading = busy) : null);

  Future<void> _basics() async {
    final form = ProfileForm()
      ..fill({
        for (final k in [
          'first_name',
          'surname',
          'birth_date',
          'country',
          'phone'
        ])
          k: a[k]
      });
    await _sheet('Personal details',
        ProfileFormFields(form: form, email: a.email), () => form.values);
  }

  Future<void> _text(String field, {bool number = false}) async {
    final c = TextEditingController(text: a[field] ?? '');
    await _sheet(
        profileLabels[field]!,
        TextField(
            controller: c,
            autofocus: true,
            keyboardType: number ? TextInputType.phone : TextInputType.text,
            textCapitalization: field == 'licence_number'
                ? TextCapitalization.characters
                : TextCapitalization.words,
            decoration: InputDecoration(labelText: tr(profileLabels[field]!))),
        () => {field: c.text.trim()});
  }

  Future<void> _sheet(String title, Widget fields,
      Map<String, dynamic> Function() values) async {
    var busy = false;
    await showBikeSheet<void>(
      context,
      title,
      StatefulBuilder(
        builder: (ctx, setS) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            fields,
            const SizedBox(height: 16),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      setS(() => busy = true);
                      final error = await a.save(values());
                      if (!ctx.mounted) return;
                      if (error == null) {
                        Navigator.pop(ctx);
                      } else {
                        setS(() => busy = false);
                        showSnack(ctx, error, error: true);
                      }
                    },
              child: Text(busy ? 'Saving' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _blood() => pushPage(
      context,
      'Blood group',
      ChoicePage<String>(
        title: 'Blood group',
        options: {
          for (final g in ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'])
            g: g
        },
        value: a['blood_group'],
        onChanged: (g) async {
          final error = await a.save({'blood_group': g});
          if (error != null && mounted) showSnack(context, error, error: true);
        },
      ));

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: a,
      builder: (context, _) {
        final p = context.palette;
        final done = a.completion;
        Widget row(String field, VoidCallback edit, {String? shown}) => RowTile(
            title: profileLabels[field]!,
            value: shown ?? a[field] ?? 'Add',
            chevron: true,
            onTap: edit);
        return AppPage(
          title: 'My details',
          children: [
            Center(
              child: Semantics(
                button: true,
                label: tr('Change photo'),
                excludeSemantics: true,
                child: GestureDetector(
                  onTap: _uploading ? null : _photo,
                  child: Column(children: [
                    Stack(alignment: Alignment.center, children: [
                      Avatar(account: a, size: 104),
                      if (_uploading)
                        const CupertinoActivityIndicator(
                            color: Colors.white, radius: 15),
                    ]),
                    const SizedBox(height: 10),
                    Text(a['photo_key'] == null ? 'Add photo' : 'Change photo',
                        style:
                            TextStyle(fontSize: Type.label, color: p.accent)),
                  ]),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(own(a.name),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: Type.large,
                    letterSpacing: -0.8,
                    fontWeight: FontWeight.w700)),
            Text(a.email,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: Type.label, color: p.muted)),
            const SizedBox(height: 18),
            if (done < 100)
              Section(
                children: [
                  RowTile(
                    title: 'Profile $done% complete',
                    subtitle:
                        'Still to add: ${a.missing.map((m) => profileLabels[m]!).join(', ')}',
                    below: LifeBar(
                        fraction: done / 100, color: BikeColors.primary),
                  ),
                ],
              ),
            Section(header: 'Personal', children: [
              row('first_name', _basics),
              row('surname', _basics),
              row('birth_date', _basics,
                  shown: a['birth_date'] == null
                      ? null
                      : Fmt.date(a['birth_date'])),
              row('country', _basics),
              row('phone', _basics),
              if (_number['on'] == true)
                RowTile(
                    title: 'Check my number',
                    subtitle: _number['number'] == null
                        ? 'With one SMS from your own SIM'
                        : null,
                    value: _number['number'] == null ? null : 'Checked',
                    chevron: true,
                    onTap: _checkNumber),
              row('city', () => _text('city')),
            ]),
            Section(
              header: 'For an emergency',
              children: [
                row('blood_group', _blood),
                row('emergency_name', () => _text('emergency_name')),
                row('emergency_phone',
                    () => _text('emergency_phone', number: true)),
                row('licence_number', () => _text('licence_number')),
              ],
            ),
          ],
        );
      },
    );
  }
}
