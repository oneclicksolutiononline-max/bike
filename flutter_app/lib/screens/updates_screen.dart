import 'package:flutter/cupertino.dart' hide Text;
import '../l10n/app_localizations.dart';
import '../services/updater_service.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';
import '../widgets/update_banner.dart';
import 'ride_actions.dart';
import '../widgets/words.dart';
import '../layout.dart';

class UpdatesScreen extends StatefulWidget {
  final UpdaterService updater;
  final RideActions actions;
  const UpdatesScreen(
      {super.key, required this.updater, required this.actions});

  @override
  State<UpdatesScreen> createState() => _UpdatesScreenState();
}

class _UpdatesScreenState extends State<UpdatesScreen> {
  UpdaterService get updater => widget.updater;
  RideActions get actions => widget.actions;

  /// Only while this page is really on the screen, not behind another tab.
  void _watch(bool shown) =>
      WidgetsBinding.instance.addPostFrameCallback((_) => updater.watch(shown));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _watch(TickerMode.of(context));
  }

  @override
  void dispose() {
    _watch(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([updater, actions.gps]),
      builder: (context, _) {
        final p = context.palette;
        final upd = updater.availableUpdate;
        final checking = updater.state == UpdaterState.checking;
        final checked = updater.lastCheckedAt;
        return AppPage(
          title: l.appUpdates,
          children: [
            if (upd != null)
              Section(children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('My Bike ${upd.versionName}',
                          style: const TextStyle(
                              fontSize: Type.section,
                              letterSpacing: -0.5,
                              fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(
                          '${Fmt.date(upd.publishedAt)} · ${Fmt.bytesHuman(upd.sizeBytes)}',
                          style:
                              TextStyle(fontSize: Type.small, color: p.muted)),
                      if (upd.notes.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text(upd.notes,
                            style: const TextStyle(
                                fontSize: Type.label, height: 1.4)),
                      ],
                      if (updater.statusMessage != null) ...[
                        const SizedBox(height: 12),
                        Text(updater.statusMessage!,
                            style: TextStyle(
                                fontSize: Type.small,
                                color: updater.state == UpdaterState.error
                                    ? p.danger
                                    : p.muted)),
                      ],
                      const SizedBox(height: 16),
                      UpdateAction(
                          updater: updater,
                          isRideActive: actions.recordingHere),
                    ],
                  ),
                ),
              ])
            else
              EmptyState(
                icon: updater.state == UpdaterState.error
                    ? CupertinoIcons.exclamationmark_circle
                    : CupertinoIcons.checkmark_seal,
                title: updater.state == UpdaterState.error
                    ? 'Could not check for updates'
                    : 'My Bike ${updater.installedVersionName}',
                message: updater.statusMessage ??
                    (updater.state == UpdaterState.upToDate
                        ? l.upToDate
                        : null),
              ),
            Section(
              footer:
                  'My Bike looks for updates by itself while it is open. Every download is checked before Android asks you to install it.',
              children: [
                RowTile(
                  title: checking ? l.checkingDots : 'Check for updates',
                  subtitle:
                      '${l.lastCheckedLabel}: ${checked == null ? l.neverChecked : Fmt.todayRelativeTime(checked.toIso8601String())}',
                  trailing:
                      checking ? const CupertinoActivityIndicator() : null,
                  onTap: checking
                      ? null
                      : () => updater.checkForUpdate(manual: true),
                ),
                RowTile(
                  title: l.wifiOnly,
                  trailing: CupertinoSwitch(
                      value: updater.wifiOnly,
                      activeTrackColor: BikeColors.activeGreen,
                      onChanged: updater.setWifiOnly),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
