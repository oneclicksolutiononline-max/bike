import 'package:flutter/material.dart';
import '../l10n/app_localizations.dart';
import '../l10n/strings.dart';
import '../services/updater_service.dart';
import '../theme.dart';
import '../utils.dart';

/// In-app updates view (`More -> App updates`) backed by GitHub Releases update.json.
class AppUpdatesCard extends StatelessWidget {
  final UpdaterService updater;
  final AppStrings s;
  final bool isRideActive;

  const AppUpdatesCard({
    super.key,
    required this.updater,
    required this.s,
    required this.isRideActive,
  });

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) {
        final upd = updater.availableUpdate;
        final checkedStr = updater.lastCheckedAt != null
            ? Fmt.todayRelativeTime(updater.lastCheckedAt!.toIso8601String())
            : l.neverChecked;
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(children: [
                      const Icon(Icons.system_update_rounded,
                          color: BikeColors.primary),
                      const SizedBox(width: 8),
                      Text(s.appUpdates,
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w800)),
                    ]),
                    Text(
                        'v${updater.installedVersionName} (${updater.installedVersionCode})',
                        style: const TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w600)),
                  ],
                ),
                const SizedBox(height: 6),
                Text('${l.lastCheckedLabel}: $checkedStr',
                    style: const TextStyle(
                        fontSize: 12, color: BikeColors.lightMuted)),
                if (updater.statusMessage != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    updater.statusMessage!,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: updater.state == UpdaterState.error
                          ? BikeColors.danger
                          : BikeColors.primary,
                    ),
                  ),
                ],
                if (upd != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                        color: BikeColors.primarySoft,
                        borderRadius: BorderRadius.circular(12)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            '${l.newVersionLabel}: v${upd.versionName} (${l.buildLabel} ${upd.versionCode}) · ${Fmt.bytesHuman(upd.sizeBytes)}',
                            style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: BikeColors.lightText)),
                        const SizedBox(height: 4),
                        Text(s.isMr ? upd.notesMr : upd.notesEn,
                            style: const TextStyle(
                                fontSize: 12.5, color: BikeColors.lightText)),
                      ],
                    ),
                  ),
                ],
                if (updater.state == UpdaterState.downloading) ...[
                  const SizedBox(height: 10),
                  LinearProgressIndicator(
                      value: updater.downloadProgress > 0
                          ? updater.downloadProgress
                          : null),
                  const SizedBox(height: 6),
                  Text(
                      '${(updater.downloadProgress * 100).round()}% · ${Fmt.bytesHuman(updater.downloadedBytes)}',
                      style: const TextStyle(fontSize: 12)),
                ],
                const SizedBox(height: 10),
                if (updater.state == UpdaterState.downloading)
                  OutlinedButton(
                      onPressed: updater.cancelDownload, child: Text(s.cancel))
                else if (updater.state == UpdaterState.readyToInstall ||
                    updater.state == UpdaterState.needsPermission)
                  FilledButton.icon(
                    onPressed: () => updater.installVerifiedUpdate(
                        isRideActive: isRideActive),
                    icon: const Icon(Icons.install_mobile_rounded),
                    label: Text(s.install),
                  )
                else if (updater.state == UpdaterState.available && upd != null)
                  Row(children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => updater.downloadAndVerify(
                            isRideActive: isRideActive),
                        icon: const Icon(Icons.download_rounded),
                        label: Text(s.updateNow),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                        onPressed: updater.dismissUpdate, child: Text(s.later)),
                  ])
                else
                  OutlinedButton.icon(
                    onPressed: updater.state == UpdaterState.checking
                        ? null
                        : () => updater.checkForUpdate(manual: true),
                    icon: updater.state == UpdaterState.checking
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.refresh_rounded),
                    label: Text(updater.state == UpdaterState.checking
                        ? l.checkingDots
                        : s.checkNow),
                  ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title:
                      Text(s.wifiOnly, style: const TextStyle(fontSize: 13.5)),
                  value: updater.wifiOnly,
                  onChanged: updater.setWifiOnly,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
