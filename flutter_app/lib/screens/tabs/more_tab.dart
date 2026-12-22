import 'dart:convert';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../l10n/app_localizations.dart';
import '../../services/gps_tracker.dart';
import '../../services/updater_service.dart';
import '../../state/bike_store.dart';
import '../../theme.dart';
import '../../utils.dart';
import '../../widgets/ios_ui.dart';
import '../ai_assistant_screen.dart';
import '../api_integrations_screen.dart';
import '../garage_screens.dart';
import '../ride_actions.dart';
import '../updates_screen.dart';

class MoreTab extends StatelessWidget {
  final BikeStore store;
  final RideActions actions;
  final GpsTracker gps;
  final UpdaterService updater;
  final ValueNotifier<ThemeMode> themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  final VoidCallback onLogout;
  final ScrollController scroll;

  const MoreTab({
    super.key,
    required this.store,
    required this.actions,
    required this.gps,
    required this.updater,
    required this.themeMode,
    required this.onThemeChanged,
    required this.onLogout,
    required this.scroll,
  });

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
    final left = store.sync.pendingCount + store.sync.attentionCount;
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

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(
          [store, store.sync, store.status, updater, themeMode, gps]),
      builder: (context, _) {
        final docs = store.docs.where((d) => d['is_current'] == 1).length;
        final services =
            store.services.where((x) => x['status'] != 'completed').length;
        String? count(int n) =>
            store.isLoaded(DataSection.garage) ? '$n' : null;
        final waiting = store.sync.pendingCount + store.sync.attentionCount;
        final riding = actions.recordingHere;
        return AppPage(
          title: l.tabMore,
          controller: scroll,
          onRefresh: store.refresh,
          children: [
            Section(header: 'My bike', children: [
              RowTile(
                  icon: Icons.two_wheeler_rounded,
                  title: 'Vehicles',
                  value: store.bike?['name']?.toString(),
                  chevron: true,
                  onTap: () => pushPage(
                      context, 'Vehicles', VehiclesScreen(store: store))),
              RowTile(
                  icon: CupertinoIcons.doc_fill,
                  color: BikeColors.indigo,
                  title: 'Documents',
                  value: count(docs),
                  chevron: true,
                  onTap: () => pushPage(
                      context, 'Documents', DocumentsScreen(store: store))),
              RowTile(
                  icon: CupertinoIcons.wrench_fill,
                  color: BikeColors.orange,
                  title: l.serviceScheduleTitle,
                  value: count(services),
                  chevron: true,
                  onTap: () => pushPage(
                      context, 'Service', ServicesScreen(store: store))),
              RowTile(
                  icon: CupertinoIcons.cube_box_fill,
                  color: BikeColors.gray,
                  title: 'Saved parts & garages',
                  value: count(store.items.length + store.vendors.length),
                  chevron: true,
                  onTap: () => pushPage(
                      context, 'Saved', SavedListsScreen(store: store))),
            ]),
            Section(header: 'Assistant', children: [
              RowTile(
                  icon: CupertinoIcons.mic_fill,
                  color: BikeColors.red,
                  title: l.voiceEntryTitle,
                  chevron: true,
                  onTap: () => actions.voiceEntry(context)),
              RowTile(
                  icon: CupertinoIcons.sparkles,
                  color: BikeColors.purple,
                  title: l.secAiAssistant,
                  chevron: true,
                  onTap: () => pushPage(context, 'AI Assistant',
                      AiAssistantScreen(api: store.api, bikeId: store.bikeId))),
              RowTile(
                  icon: Icons.key_rounded,
                  color: BikeColors.gray,
                  title: 'API keys',
                  chevron: true,
                  onTap: () => pushPage(context, 'API keys',
                      ApiIntegrationsScreen(api: store.api))),
            ]),
            Section(header: 'App', children: [
              RowTile(
                  icon: CupertinoIcons.arrow_down_circle_fill,
                  color: BikeColors.activeGreen,
                  title: l.appUpdates,
                  value: updater.availableUpdate == null
                      ? 'v${updater.installedVersionName}'
                      : 'v${updater.availableUpdate!.versionName} ready',
                  badge: updater.availableUpdate != null,
                  chevron: true,
                  onTap: () => pushPage(context, 'Updates',
                      UpdatesScreen(updater: updater, actions: actions))),
              RowTile(
                  icon: CupertinoIcons.arrow_2_circlepath,
                  color: BikeColors.teal,
                  title: l.syncNow,
                  value: waiting > 0
                      ? '$waiting waiting'
                      : store.status.value.online
                          ? l.synced
                          : 'Offline',
                  onTap: () => _syncNow(context)),
              RowTile(
                  icon: CupertinoIcons.square_arrow_up_fill,
                  title: 'Export backup',
                  subtitle: 'All records as a JSON file, without photos',
                  onTap: () => _backup(context)),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Row(children: [
                      IconTile(CupertinoIcons.moon_fill, BikeColors.indigo),
                      SizedBox(width: 14),
                      Text('Appearance',
                          style: TextStyle(
                              fontSize: 16,
                              letterSpacing: -0.3,
                              fontWeight: FontWeight.w500)),
                    ]),
                    const SizedBox(height: 12),
                    AppSegmented<ThemeMode>(
                      options: {
                        ThemeMode.light: l.themeLight,
                        ThemeMode.dark: l.themeDark,
                        ThemeMode.system: l.themeSystem,
                      },
                      value: themeMode.value,
                      onChanged: onThemeChanged,
                    ),
                  ],
                ),
              ),
            ]),
            Section(
              footer: riding ? '${l.endRideBeforeLogout}.' : null,
              children: [
                RowTile(
                  title: l.logout,
                  destructive: !riding,
                  onTap: riding
                      ? null
                      : () async {
                          if (await confirmDialog(context,
                              title: 'Log out of My Bike?',
                              message:
                                  'You will need your PIN to open it again.',
                              action: l.logout,
                              destructive: true)) {
                            onLogout();
                          }
                        },
                ),
              ],
            ),
            Text(
                'My Bike ${updater.installedVersionName} (${updater.installedVersionCode})',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: context.palette.muted)),
          ],
        );
      },
    );
  }
}
