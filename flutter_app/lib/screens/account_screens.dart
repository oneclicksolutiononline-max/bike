import 'dart:async';
import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:share_plus/share_plus.dart';
import '../api_client.dart';
import '../l10n/tongue.dart';
import '../services/app_lock.dart';
import '../data/local_db.dart';
import '../services/auto_backup.dart';
import '../services/backup_service.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';
import '../widgets/words.dart';
import 'modals.dart' show showBikeSheet;
import 'plan_screens.dart' show allow;

/// Every phone this account is signed in on.
class DevicesScreen extends StatefulWidget {
  final BikeApi api;

  /// After this phone was signed out as well.
  final VoidCallback onSignedOut;
  const DevicesScreen(
      {super.key, required this.api, required this.onSignedOut});
  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  List<Map>? _devices;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await widget.api.get('/api/auth/devices');
    if (!mounted) return;
    setState(() {
      _failed = !r.ok;
      if (r.ok) _devices = ((r.data['devices'] as List?) ?? []).cast<Map>();
    });
  }

  Future<void> _signOut(Map d) async {
    if (!await confirmDialog(context,
        title: 'Sign out this phone?',
        message: '${d['device']}',
        action: 'Sign out',
        destructive: true)) {
      return;
    }
    final r = await widget.api
        .send('POST', '/api/auth/devices/sign-out', body: {'id': d['id']});
    if (!mounted) return;
    showSnack(context, r.ok ? 'Signed out' : r.error, error: !r.ok);
    await _load();
  }

  Future<void> _everywhere() async {
    if (!await confirmDialog(context,
        title: 'Sign out everywhere?',
        message:
            'Every phone is signed out at once, this one too. Entries that have not synced stay locked on their phones.',
        action: 'Sign out everywhere',
        destructive: true)) {
      return;
    }
    final r = await widget.api
        .send('POST', '/api/auth/sign-out-everywhere', body: const {});
    if (!mounted) return;
    if (!r.ok) return showSnack(context, r.error, error: true);
    widget.onSignedOut();
  }

  @override
  Widget build(BuildContext context) {
    final list = _devices;
    return AppPage(title: 'Signed-in phones', onRefresh: _load, children: [
      if (list == null)
        _failed ? const LoadFailed() : const LoadingBlock()
      else ...[
        Section(
          footer:
              'Do you not know one of them? Sign it out. It then shows nothing of your account any more.',
          children: [
            for (final d in list)
              RowTile(
                icon: CupertinoIcons.device_phone_portrait,
                title: own('${d['device']}'),
                subtitle: d['current'] == true
                    ? 'This phone'
                    : 'Last used ${Fmt.todayRelativeTime('${d['seen_at']}')}',
                trailing: d['current'] == true
                    ? null
                    : TextButton(
                        onPressed: () => _signOut(d),
                        child: const Text('Sign out')),
              ),
          ],
        ),
        Section(children: [
          RowTile(
              title: 'Sign out everywhere',
              destructive: true,
              onTap: _everywhere),
        ]),
      ],
    ]);
  }
}

const _kinds = {
  'bikes': 'Vehicles',
  'rides': 'Trips',
  'fuel_logs': 'Petrol',
  'maintenance_bills': 'Maintenance',
  'ride_expenses': 'Other expenses',
  'income_entries': 'Income',
  'ride_jobs': 'Paid jobs',
  'documents': 'Documents',
  'service_schedules': 'Service',
  'media_files': 'Photos',
};

class BackupScreen extends StatefulWidget {
  final BikeStore store;
  const BackupScreen({super.key, required this.store});
  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _photos = true;
  String? _busy;

  /// The one that is made by itself: whether this phone can, is told to, and
  /// when it last did.
  bool _can = false, _weekly = false;
  DateTime? _last;

  @override
  void initState() {
    super.initState();
    AutoBackup.changed.addListener(_look);
    unawaited(_look());
  }

  @override
  void dispose() {
    AutoBackup.changed.removeListener(_look);
    super.dispose();
  }

  Future<void> _look() async {
    final me = LocalDb.owner;
    final can = await AutoBackup.possible();
    final on = can && await AutoBackup.isOn(me);
    final last = await AutoBackup.last(me);
    if (mounted) {
      setState(() {
        _can = can;
        _weekly = on;
        _last = last;
      });
    }
  }

  Future<void> _setWeekly(bool on) async {
    if (!on) return AutoBackup.turnOff(LocalDb.owner);
    if (!await allow(context, widget.store.plans, 'backup')) return;
    if (!await _sure() || !mounted) return;
    final password = await _askPassword(context, twice: true);
    if (password == null || !mounted) return;
    await AutoBackup.turnOn(LocalDb.owner, password: password, photos: _photos);
    await _run('Making the backup', () async {
      final made = await AutoBackup.make(api, LocalDb.owner);
      if (!mounted) return;
      showSnack(
          context,
          made
              ? 'The first one is in Download, My Bike'
              : _photos
                  ? 'Switched on. The first one is made on Wi-Fi.'
                  : 'Switched on. The first one is made when you are online.');
    });
  }

  BikeApi get api => widget.store.api;

  /// The phone's own lock first, where it has one.
  Future<bool> _sure() async =>
      !await AppLock.available() || await AppLock.confirm(tr('Backup'));

  Future<void> _run(String what, Future<void> Function() work) async {
    setState(() => _busy = what);
    try {
      await work();
    } on BackupProblem catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } catch (_) {
      if (mounted) {
        showSnack(context,
            'It did not work. Check the space on the phone and the internet, then try again.',
            error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _make() async {
    if (!await allow(context, widget.store.plans, 'backup')) return;
    if (!await _sure() || !mounted) return;
    final password = await _askPassword(context, twice: true);
    if (password == null) return;
    await _run('Making the backup', () async {
      final f = await BackupService.make(api,
          password: password,
          withPhotos: _photos,
          onProgress: (n, all) =>
              mounted ? setState(() => _busy = '$n of $all photos') : null);
      AppLock.excuseOnce();
      await Share.shareXFiles([XFile(f.path)], text: tr('My Bike backup'));
      // The app it was given to may still be reading it.
      Future.delayed(const Duration(minutes: 5), BackupService.tidy);
    });
  }

  Future<void> _restore() async {
    AppLock.excuseOnce();
    final picked = await openFile();
    if (picked == null || !mounted) return;
    final file = File(picked.path);
    await _run('Reading the backup', () async {
      final info = await BackupService.look(file);
      if (!mounted) return;
      final password =
          info.locked ? await _askPassword(context, twice: false) : '';
      if (password == null) return;
      final records = await BackupService.read(file, password);
      final found = await BackupService.preview(api, records);
      if (!mounted) return;
      final fresh = found.values.fold(0, (a, b) => a + b.fresh);
      final go = await showBikeSheet<bool>(
          context, 'Restore', _Preview(info: info, found: found));
      if (go != true || !mounted) return;
      setState(() => _busy = 'Restoring');
      final lost = await BackupService.restore(api, file, password, records);
      await widget.store.refresh();
      if (!mounted) return;
      showSnack(
          context,
          lost > 0
              ? '$lost photos could not be restored'
              : '$fresh records added');
    });
  }

  @override
  Widget build(BuildContext context) => AppPage(
        title: 'Backup and restore',
        children: [
          Section(
            header: 'Backup',
            footer:
                'The file is locked with a password you choose. Without it nobody can open the backup, and My Bike cannot help either.',
            children: [
              RowTile(
                  title: 'With photos and papers',
                  trailing: CupertinoSwitch(
                      value: _photos,
                      activeTrackColor: BikeColors.activeGreen,
                      onChanged: _busy == null
                          ? (v) => setState(() => _photos = v)
                          : null)),
              RowTile(
                  icon: CupertinoIcons.square_arrow_up,
                  title: 'Make a backup',
                  chevron: true,
                  onTap: _busy == null ? _make : null),
            ],
          ),
          if (_can)
            Section(
              header: 'Every week by itself',
              footer: _weekly
                  ? '${_last == null ? 'Not made yet.' : 'Last made on ${Fmt.date(Fmt.ymd(_last!))}.'} It is made when you open My Bike. The three newest are kept in Download, My Bike, also when the app is removed. Remember the password.'
                  : 'You choose a password once. The files are kept in Download, My Bike, on this phone.',
              children: [
                RowTile(
                    title: 'Weekly backup',
                    trailing: CupertinoSwitch(
                        value: _weekly,
                        activeTrackColor: BikeColors.activeGreen,
                        onChanged: _busy == null
                            ? (v) => unawaited(_setWeekly(v))
                            : null)),
              ],
            ),
          Section(
            header: 'Restore',
            footer:
                'You see what will be added first. Records that are already here are never changed or doubled.',
            children: [
              RowTile(
                  icon: CupertinoIcons.arrow_down_doc,
                  title: 'Choose a backup file',
                  chevron: true,
                  onTap: _busy == null ? _restore : null),
            ],
          ),
          if (_busy != null)
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const CupertinoActivityIndicator(),
              const SizedBox(width: 10),
              Flexible(child: Text(_busy!)),
            ]),
        ],
      );
}

class _Preview extends StatelessWidget {
  final BackupInfo info;
  final Map<String, ({int all, int fresh})> found;
  const _Preview({required this.info, required this.found});

  @override
  Widget build(BuildContext context) {
    final fresh = found.values.fold(0, (a, b) => a + b.fresh);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Section(
        header: info.made == null ? null : Fmt.date(Fmt.ymd(info.made!)),
        children: [
          for (final k in _kinds.entries)
            if ((found[k.key]?.all ?? 0) > 0)
              RowTile(
                  title: k.value,
                  value: '${found[k.key]!.fresh} new of ${found[k.key]!.all}'),
        ],
      ),
      const SizedBox(height: 8),
      FilledButton(
          onPressed: fresh == 0 ? null : () => Navigator.pop(context, true),
          child: Text(fresh == 0 ? 'Everything is already here' : 'Restore')),
    ]);
  }
}

Future<String?> _askPassword(BuildContext context, {required bool twice}) {
  final one = TextEditingController(), two = TextEditingController();
  return showBikeSheet<String>(
    context,
    twice ? 'Choose a password' : 'Password of the backup',
    StatefulBuilder(builder: (ctx, setS) {
      final ok = twice
          ? one.text.length >= 8 && one.text == two.text
          : one.text.isNotEmpty;
      TextField field(TextEditingController c, String label) => TextField(
          controller: c,
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          onChanged: (_) => setS(() {}),
          decoration: InputDecoration(labelText: tr(label)));
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        field(one, twice ? 'Password, at least 8 letters' : 'Password'),
        if (twice) ...[
          const SizedBox(height: 10),
          field(two, 'Password again')
        ],
        const SizedBox(height: 14),
        FilledButton(
            onPressed: ok ? () => Navigator.pop(ctx, one.text) : null,
            child: const Text('Continue')),
      ]);
    }),
  );
}
