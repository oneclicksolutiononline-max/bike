import 'dart:convert';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../l10n/app_localizations.dart';
import '../../services/app_lock.dart';
import '../../services/gps_tracker.dart';
import '../../services/updater_service.dart';
import '../../state/account.dart';
import '../../state/bike_store.dart';
import '../../theme.dart';
import '../../utils.dart';
import '../../widgets/ios_ui.dart';
import '../ai_assistant_screen.dart';
import '../api_integrations_screen.dart';
import '../garage_screens.dart';
import '../profile_screen.dart';
import '../ride_actions.dart';
import '../search_screen.dart';
import '../updates_screen.dart';

/// Laid out like the phone's own Settings: profile first, sign out last.
class MoreTab extends StatelessWidget {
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

  const MoreTab({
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
      onLogout();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        store,
        store.sync,
        store.status,
        account,
        updater,
        themeMode,
        gps,
        AppLock.enabled,
      ]),
      builder: (context, _) {
        final p = context.palette;
        final docs = store.docs.where((d) => d['is_current'] == 1).length;
        final services =
            store.services.where((x) => x['status'] != 'completed').length;
        String? count(int n) =>
            store.isLoaded(DataSection.garage) ? '$n' : null;
        final waiting = store.sync.pendingCount;
        final riding = actions.recordingHere;
        final update = updater.availableUpdate;
        return AppPage(
          title: l.tabMore,
          controller: scroll,
          onRefresh: store.refresh,
          children: [
            Semantics(
              button: true,
              label: 'Search',
              excludeSemantics: true,
              child: GestureDetector(
                onTap: () => openSearch(context,
                    store: store,
                    actions: actions,
                    account: account,
                    goTo: goTo),
                child: Container(
                  height: 42,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                      color: p.fill, borderRadius: BorderRadius.circular(12)),
                  child: Row(children: [
                    Icon(CupertinoIcons.search, size: 19, color: p.muted),
                    const SizedBox(width: 8),
                    Text('Search',
                        style: TextStyle(fontSize: 16.5, color: p.muted)),
                  ]),
                ),
              ),
            ),
            const SizedBox(height: 22),
            Section(grouped: true, children: [
              InkWell(
                onTap: () => pushPage(context, 'Profile',
                    ProfileScreen(account: account, store: store)),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(children: [
                    Avatar(account: account),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(account.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 21,
                                  letterSpacing: -0.6,
                                  fontWeight: FontWeight.w600)),
                          const SizedBox(height: 2),
                          Text(
                              account.completion < 100
                                  ? 'Profile ${account.completion}% complete'
                                  : account.email,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 14.5, color: p.muted)),
                        ],
                      ),
                    ),
                    Icon(CupertinoIcons.chevron_forward,
                        size: 15, color: p.muted.withValues(alpha: 0.6)),
                  ]),
                ),
              ),
            ]),
            Section(grouped: true, children: [
              RowTile(
                  icon: Icons.two_wheeler_rounded,
                  tile: BikeColors.blue,
                  title: 'Vehicles',
                  value: store.bike?['name']?.toString(),
                  chevron: true,
                  onTap: () => pushPage(
                      context, 'Vehicles', VehiclesScreen(store: store))),
              RowTile(
                  icon: CupertinoIcons.doc_fill,
                  tile: BikeColors.indigo,
                  title: 'Documents',
                  value: count(docs),
                  chevron: true,
                  onTap: () => pushPage(
                      context, 'Documents', DocumentsScreen(store: store))),
              RowTile(
                  icon: CupertinoIcons.wrench_fill,
                  tile: BikeColors.primary,
                  title: 'Service schedule',
                  value: count(services),
                  chevron: true,
                  onTap: () => pushPage(
                      context, 'Service', ServicesScreen(store: store))),
              RowTile(
                  icon: CupertinoIcons.cube_box_fill,
                  tile: BikeColors.gray,
                  title: 'Saved parts and garages',
                  value: count(store.items.length + store.vendors.length),
                  chevron: true,
                  onTap: () => pushPage(
                      context, 'Saved', SavedListsScreen(store: store))),
            ]),
            Section(grouped: true, children: [
              RowTile(
                  icon: CupertinoIcons.moon_fill,
                  tile: BikeColors.indigo,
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
                          onChanged: onThemeChanged))),
              RowTile(
                  icon: CupertinoIcons.lock_fill,
                  tile: BikeColors.green,
                  title: 'App lock',
                  subtitle: 'Fingerprint, face or phone PIN',
                  trailing: CupertinoSwitch(
                      value: AppLock.enabled.value,
                      activeTrackColor: BikeColors.activeGreen,
                      onChanged: (v) => _lock(context, v))),
            ]),
            Section(grouped: true, children: [
              RowTile(
                  icon: CupertinoIcons.mic_fill,
                  tile: BikeColors.red,
                  title: 'Voice entry',
                  chevron: true,
                  onTap: () => actions.voiceEntry(context)),
              RowTile(
                  icon: CupertinoIcons.sparkles,
                  tile: BikeColors.purple,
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
                  icon: Icons.key_rounded,
                  tile: BikeColors.gray,
                  title: 'API keys',
                  chevron: true,
                  onTap: () => pushPage(
                      context,
                      'API keys',
                      ApiIntegrationsScreen(
                          api: store.api, email: account.email))),
            ]),
            Section(grouped: true, children: [
              RowTile(
                  icon: CupertinoIcons.arrow_down_circle_fill,
                  tile: BikeColors.green,
                  title: 'App updates',
                  value: update == null ? null : update.versionName,
                  badge: update != null,
                  chevron: true,
                  onTap: () => pushPage(context, 'Updates',
                      UpdatesScreen(updater: updater, actions: actions))),
              RowTile(
                  icon: CupertinoIcons.arrow_2_circlepath,
                  tile: BikeColors.teal,
                  title: 'Sync now',
                  value: waiting > 0
                      ? '$waiting waiting'
                      : store.status.value.online
                          ? 'Synced'
                          : 'Offline',
                  onTap: () => _syncNow(context)),
              RowTile(
                  icon: CupertinoIcons.square_arrow_up_fill,
                  tile: BikeColors.blue,
                  title: 'Export backup',
                  chevron: true,
                  onTap: () => _backup(context)),
            ]),
            Section(
              grouped: true,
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
          ],
        );
      },
    );
  }
}
