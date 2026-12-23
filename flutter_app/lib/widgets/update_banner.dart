import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../services/updater_service.dart';
import '../theme.dart';
import 'words.dart';
import '../l10n/tongue.dart';
import '../layout.dart';

/// Card above the tab bar that takes an update from "available" to
/// "installed" without leaving the current page.
class UpdateBanner extends StatelessWidget {
  final UpdaterService updater;
  final bool isRideActive;
  const UpdateBanner(
      {super.key, required this.updater, required this.isRideActive});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) {
        final p = context.palette;
        final news = updater.whatsNewBanner;
        // Never cover the ride controls.
        final show = !isRideActive && (news != null || updater.showBanner);
        final name = updater.availableUpdate?.versionName;
        final (title, detail) = switch (updater.state) {
          UpdaterState.downloading => (
              'Updating to $name',
              '${(updater.downloadProgress * 100).round()}% downloaded, carry on'
            ),
          UpdaterState.verifying => (
              'Updating to $name',
              'Checking the download'
            ),
          UpdaterState.readyToInstall => (
              '$name is ready',
              'My Bike closes for a moment'
            ),
          _ => ('Update $name', updater.statusMessage ?? 'One moment'),
        };
        final closes = news != null ||
            switch (updater.state) {
              UpdaterState.downloading ||
              UpdaterState.verifying ||
              UpdaterState.available ||
              UpdaterState.error =>
                true,
              _ => false,
            };
        return AnimatedSize(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
          alignment: Alignment.bottomCenter,
          child: !show
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                  child: Material(
                    color: p.isDark
                        ? const Color(0xFF22303C)
                        : const Color(0xFF14202B),
                    elevation: 8,
                    shadowColor: Colors.black38,
                    borderRadius: BorderRadius.circular(28),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 40,
                            height: 40,
                            child: updater.state == UpdaterState.downloading &&
                                    news == null
                                ? CircularProgressIndicator(
                                    value: updater.downloadProgress,
                                    strokeWidth: 4,
                                    strokeCap: StrokeCap.round,
                                    color: BikeColors.primary,
                                    backgroundColor: const Color(0xFF3A4650))
                                : const Icon(
                                    CupertinoIcons.arrow_down_circle_fill,
                                    color: BikeColors.primary,
                                    size: 36),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                    news != null
                                        ? 'My Bike is up to date'
                                        : title,
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: Type.body,
                                        letterSpacing: -0.3,
                                        fontWeight: FontWeight.w600)),
                                Text(news ?? detail,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: Type.small,
                                        color: Color(0xFFB9C6D0))),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (news == null &&
                              updater.state != UpdaterState.downloading)
                            UpdateAction(
                                updater: updater,
                                isRideActive: isRideActive,
                                compact: true),
                          if (closes)
                            IconButton(
                              tooltip: tr('Close'),
                              visualDensity: VisualDensity.compact,
                              onPressed: news != null
                                  ? updater.dismissWhatsNew
                                  : updater.hideBanner,
                              icon: const Icon(CupertinoIcons.xmark,
                                  size: 17, color: Color(0xFFB9C6D0)),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }
}

/// The one button that fits the updater's current step.
class UpdateAction extends StatelessWidget {
  final UpdaterService updater;
  final bool isRideActive;
  final bool compact;
  const UpdateAction(
      {super.key,
      required this.updater,
      required this.isRideActive,
      this.compact = false});

  @override
  Widget build(BuildContext context) {
    final style = compact
        ? FilledButton.styleFrom(
            minimumSize: const Size(0, 36),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            shape: const StadiumBorder(),
            textStyle: const TextStyle(
                fontFamily: BikeTheme.fontFamily,
                fontSize: Type.label,
                fontWeight: FontWeight.w600))
        : null;
    Widget button(String label, VoidCallback onTap) =>
        FilledButton(style: style, onPressed: onTap, child: Text(label));

    switch (updater.state) {
      case UpdaterState.downloading:
        final pct = '${(updater.downloadProgress * 100).round()}%';
        if (compact) {
          return Row(mainAxisSize: MainAxisSize.min, children: [
            Text(pct,
                style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()])),
            IconButton(
                tooltip: tr('Cancel download'),
                onPressed: updater.cancelDownload,
                icon: Icon(CupertinoIcons.stop_circle,
                    color: context.palette.accent)),
          ]);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                  minHeight: 6,
                  value: updater.downloadProgress > 0
                      ? updater.downloadProgress
                      : null),
            ),
            const SizedBox(height: 8),
            Text('Downloading $pct', textAlign: TextAlign.center),
            TextButton(
                onPressed: updater.cancelDownload, child: const Text('Cancel')),
          ],
        );
      case UpdaterState.checking:
      case UpdaterState.verifying:
      case UpdaterState.installing:
        return const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: CupertinoActivityIndicator());
      case UpdaterState.readyToInstall:
      case UpdaterState.needsPermission:
        return button('Install',
            () => updater.installVerifiedUpdate(isRideActive: isRideActive));
      case UpdaterState.idle:
      case UpdaterState.upToDate:
      case UpdaterState.available:
      case UpdaterState.error:
        final waiting = updater.waitingForWifi;
        return button(
            waiting
                ? (compact ? 'Use data' : 'Download on mobile data')
                : updater.state == UpdaterState.error
                    ? 'Retry'
                    : 'Update',
            () => updater.downloadAndVerify(
                isRideActive: isRideActive, allowMobileData: waiting));
    }
  }
}
