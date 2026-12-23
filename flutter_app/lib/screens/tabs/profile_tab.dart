import 'dart:convert';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../services/app_lock.dart';
import '../../services/gps_tracker.dart';
import '../../services/updater_service.dart';
import '../../state/account.dart';
import '../../state/bike_store.dart';
import '../../theme.dart';
import '../../utils.dart';
import '../../widgets/ios_ui.dart';
import '../../widgets/motion.dart';
import '../../widgets/profile_header.dart';
import '../ai_assistant_screen.dart';
import '../api_integrations_screen.dart';
import '../garage_screens.dart';
import '../profile_screen.dart';
import '../ride_actions.dart';
import '../search_screen.dart';
import '../updates_screen.dart';

/// The person first, then their bike and papers, then the app's settings.
class ProfileTab extends StatefulWidget {
  final BikeStore store;
  final Account account;
  final RideActions actions;
  final ValueChanged<int> goTo;
  final GpsTracker gps;
  final UpdaterService updater;
  final ValueNotifier<ThemeMode> themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  final VoidCallback onLogout;
  final ScrollController scroll;

  const ProfileTab({
    super.key,
    required this.store,
    required this.account,
    required this.actions,
    required this.goTo,
    required this.gps,
    required this.updater,
    required this.themeMode,
    required this.onThemeChanged,
    required this.onLogout,
    required this.scroll,
  });

  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> {
  bool _uploading = false;

  /// The dark top has scrolled away from under the status bar.
  bool _past = false;

  BikeStore get store => widget.store;
  Account get account => widget.account;
  RideActions get actions => widget.actions;
  UpdaterService get updater => widget.updater;
  ValueNotifier<ThemeMode> get themeMode => widget.themeMode;

  @override
  void initState() {
    super.initState();
    widget.scroll.addListener(_scrolled);
  }

  @override
  void dispose() {
    widget.scroll.removeListener(_scrolled);
    super.dispose();
  }

  void _scrolled() {
    final past = widget.scroll.hasClients && widget.scroll.offset > 170;
    if (past != _past) setState(() => _past = past);
  }

  static const _themes = {
    ThemeMode.light: 'Light',
    ThemeMode.dark: 'Dark',
    ThemeMode.system: 'Same as phone',
  };

  Future<void> _backup(BuildContext context) async {
    final res = await store.api.get('/api/backup/export');
    if (!context.mounted) return;
    if (!res.ok) {
      showSnack(context, res.error, error: true);
      return;
    }
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/my-bike-backup-${Fmt.todayYmd()}.json');
    await f.writeAsString(const JsonEncoder.withIndent('  ').convert(res.data),
        flush: true);
    await Share.shareXFiles([XFile(f.path)], text: 'My Bike backup');
  }

  Future<void> _syncNow(BuildContext context) async {
    await store.sync.flush(force: true);
    await store.refresh();
    if (!context.mounted) return;
    final left = store.sync.pendingCount;
    final offline = !store.status.value.online;
    showSnack(
        context,
        offline
            ? 'You are offline. Entries stay safe on this phone.'
            : left == 0
                ? 'Everything is synced'
                : '$left still waiting to sync',
        error: offline || left > 0);
  }

  Future<void> _lock(BuildContext context, bool on) async {
    if (on && !await AppLock.available()) {
      if (context.mounted) {
        showSnack(context,
            'Set a PIN, pattern, fingerprint or face on your phone first.',
            error: true);
      }
      return;
    }
    await AppLock.set(on);
  }

  Future<void> _signOut(BuildContext context) async {
    await store.sync.flush(force: true);
    if (!context.mounted) return;
    final waiting = store.sync.pendingCount;
    if (await confirmDialog(context,
        title: 'Sign out?',
        message: waiting > 0
            ? '$waiting entries on this phone have not synced and will be lost.'
            : 'Your data stays in your account. You can sign in again any time.',
        action: 'Sign out',
        destructive: true)) {
      widget.onLogout();
    }
  }

  void _details() => pushPage(
      context, 'My details', ProfileScreen(account: account, store: store));

  /// The reminder of [kind] that comes first, as a few words.
  String? _next(String kind) {
    for (final a in store.bikeAlerts.cast<Map>()) {
      if (a['kind'] != kind) continue;
      final km = a['km_left'] as num?, days = a['days_left'] as num?;
      if ((km ?? 1) <= 0 || (days ?? 1) < 0) return 'Overdue';
      if (km != null) return '${km.round()} km left';
      if (days == 0) return 'Today';
      if (days != null) return '$days ${days == 1 ? 'day' : 'days'} left';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([
          store,
          store.sync,
          store.status,
          account,
          updater,
          themeMode,
          widget.gps,
          AppLock.enabled,
        ]),
        builder: (context, _) {
          final p = context.palette;
          final pad = MediaQuery.paddingOf(context);
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: _past && !p.isDark
                ? SystemUiOverlayStyle.dark
                : SystemUiOverlayStyle.light,
            child: Scaffold(
              body: Stack(children: [
                CustomScrollView(
                  controller: widget.scroll,
                  physics: const BouncingScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics()),
                  slivers: [
                    CupertinoSliverRefreshControl(onRefresh: store.refresh),
                    SliverToBoxAdapter(
                      child: ProfileHeader(
                        account: account,
                        store: store,
                        photo: (size) => Avatar(account: account, size: size),
                        busy: _uploading,
                        onPhoto: () => changePhoto(
                            context,
                            account,
                            (busy) => mounted
                                ? setState(() => _uploading = busy)
                                : null),
                        onDetails: _details,
                        onSearch: () => openSearch(context,
                            store: store,
                            actions: actions,
                            account: account,
                            goTo: widget.goTo),
                      ),
                    ),
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(16, 24, 16, pad.bottom + 24),
                      sliver: SliverList.list(children: [
                        for (final (i, c) in _body(context).indexed)
                          Reveal(index: i + 2, child: c)
                      ]),
                    ),
                  ],
                ),
                // Keeps the clock readable over the lists.
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: pad.top,
                  child: IgnorePointer(
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 200),
                      opacity: _past ? 1 : 0,
                      child: ColoredBox(color: p.bg.withValues(alpha: .94)),
                    ),
                  ),
                ),
              ]),
            ),
          );
        },
      );

  List<Widget> _body(BuildContext context) {
    final p = context.palette;
    final known = store.isLoaded(DataSection.garage);
    final docs = store.docs.where((d) => d['is_current'] == 1).length;
    final services =
        store.services.where((x) => x['status'] != 'completed').length;
    final waiting = store.sync.pendingCount;
    final riding = actions.recordingHere;
    final update = updater.availableUpdate;
    return [
      Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Row(children: [
          const Expanded(
            child: Text('Vehicles',
                style: TextStyle(
                    fontSize: 21,
                    letterSpacing: -.7,
                    fontWeight: FontWeight.w700)),
          ),
          if (store.mileageKmpl != null)
            Text('${store.mileageKmpl!.toStringAsFixed(1)} km per litre',
                style: TextStyle(fontSize: 14.5, color: p.muted)),
        ]),
      ),
      VehicleCard(
          store: store,
          onTap: () =>
              pushPage(context, 'Vehicles', VehiclesScreen(store: store))),
      const SizedBox(height: 10),
      IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: GarageTile(
              icon: CupertinoIcons.doc_text,
              title: 'Documents',
              value: _next('document') ?? (known ? '$docs saved' : ' '),
              onTap: () => pushPage(
                  context, 'Documents', DocumentsScreen(store: store))),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: GarageTile(
              icon: CupertinoIcons.wrench,
              title: 'Service',
              value: _next('service') ?? (known ? '$services planned' : ' '),
              onTap: () =>
                  pushPage(context, 'Service', ServicesScreen(store: store))),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: GarageTile(
              icon: CupertinoIcons.cube_box,
              title: 'Saved',
              value: known
                  ? '${store.items.length + store.vendors.length} saved'
                  : ' ',
              onTap: () =>
                  pushPage(context, 'Saved', SavedListsScreen(store: store))),
        ),
      ])),
      const SizedBox(height: 14),
      Section(children: [
        RowTile(
            icon: CupertinoIcons.mic,
            title: 'Voice entry',
            chevron: true,
            onTap: () => actions.voiceEntry(context)),
        RowTile(
            icon: CupertinoIcons.sparkles,
            title: 'AI Assistant',
            chevron: true,
            onTap: () => pushPage(
                context,
                'AI Assistant',
                AiAssistantScreen(
                    api: store.api,
                    email: account.email,
                    bikeId: store.bikeId))),
        RowTile(
            icon: Icons.key_outlined,
            title: 'API keys',
            chevron: true,
            onTap: () => pushPage(context, 'API keys',
                ApiIntegrationsScreen(api: store.api, email: account.email))),
      ]),
      Section(children: [
        RowTile(
            icon: CupertinoIcons.moon,
            title: 'Appearance',
            value: _themes[themeMode.value],
            chevron: true,
            onTap: () => pushPage(
                context,
                'Appearance',
                ChoicePage<ThemeMode>(
                    title: 'Appearance',
                    options: _themes,
                    value: themeMode.value,
                    onChanged: widget.onThemeChanged))),
        RowTile(
            icon: CupertinoIcons.lock,
            title: 'App lock',
            subtitle: 'Fingerprint, face or phone PIN',
            trailing: CupertinoSwitch(
                value: AppLock.enabled.value,
                activeTrackColor: BikeColors.activeGreen,
                onChanged: (v) => _lock(context, v))),
      ]),
      Section(children: [
        RowTile(
            icon: CupertinoIcons.arrow_down_circle,
            title: 'App updates',
            value: update?.versionName,
            badge: update != null,
            chevron: true,
            onTap: () => pushPage(context, 'Updates',
                UpdatesScreen(updater: updater, actions: actions))),
        RowTile(
            icon: CupertinoIcons.arrow_2_circlepath,
            title: 'Sync now',
            value: waiting > 0
                ? '$waiting waiting'
                : store.status.value.online
                    ? 'Synced'
                    : 'Offline',
            onTap: () => _syncNow(context)),
        RowTile(
            icon: CupertinoIcons.square_arrow_up,
            title: 'Export backup',
            chevron: true,
            onTap: () => _backup(context)),
      ]),
      Section(
        footer: riding ? 'End the trip before you sign out.' : null,
        children: [
          RowTile(
              title: 'Sign out',
              destructive: !riding,
              onTap: riding ? null : () => _signOut(context)),
        ],
      ),
      Text(
          'My Bike ${updater.installedVersionName} (${updater.installedVersionCode})',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: p.muted)),
    ];
  }
}
