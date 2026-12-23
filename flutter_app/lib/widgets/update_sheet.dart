import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../services/updater_service.dart';
import '../theme.dart';
import '../utils.dart';
import 'words.dart';
import '../layout.dart';

/// Tells about a new version, and shows live how it is fetched and installed.
/// It can be closed at any time; the update goes on without it.
Future<void> showUpdateSheet(BuildContext context, UpdaterService updater,
    {bool start = false}) async {
  if (updater.availableUpdate == null || updater.popupOpen) return;
  // Opened again by itself, because the file is there.
  final ready = updater.wantsToInstall;
  updater.popupOpen = true;
  if (start) unawaited(updater.start());
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x8A080C10),
    builder: (_) => _UpdateSheet(updater: updater, soon: ready),
  );
  updater.popupOpen = false;
  // Closed without an answer is "Later".
  if (!updater.wanted) updater.notNow();
}

class _UpdateSheet extends StatefulWidget {
  final UpdaterService updater;

  /// Everything is there: it installs in a few seconds unless someone objects.
  final bool soon;
  const _UpdateSheet({required this.updater, required this.soon});

  @override
  State<_UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends State<_UpdateSheet> {
  UpdaterService get updater => widget.updater;
  late final UpdateManifest update = updater.availableUpdate!;
  late int _left = widget.soon ? 8 : 0;
  Timer? _count;

  @override
  void initState() {
    super.initState();
    if (!widget.soon) return;
    _count = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _left--);
      if (_left > 0) return;
      t.cancel();
      unawaited(updater.installVerifiedUpdate());
    });
  }

  @override
  void dispose() {
    _count?.cancel();
    super.dispose();
  }

  void _close() => Navigator.pop(context);

  void _later() {
    updater.notNow();
    _close();
  }

  Widget _quiet(String label, VoidCallback onTap, {bool strong = false}) =>
      TextButton(
          onPressed: onTap,
          child: Text(label,
              style: TextStyle(
                  fontSize: Type.body,
                  fontWeight: FontWeight.w600,
                  color:
                      strong ? context.palette.accent : context.palette.text)));

  Widget _note(String text, {bool bad = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Text(text,
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: Type.label,
                height: 1.4,
                color: bad ? context.palette.danger : context.palette.muted)),
      );

  /// What can be done now, below the steps or the news.
  List<Widget> _foot() {
    final said = updater.statusMessage;
    switch (updater.state) {
      case UpdaterState.downloading:
        return [
          _note('You can close this and carry on. It goes on by itself.'),
          FilledButton(onPressed: _close, child: const Text('Close')),
          _quiet('Cancel download', () {
            updater.cancelDownload();
            _close();
          }),
        ];
      case UpdaterState.checking:
      case UpdaterState.verifying:
        return [
          _note('You can close this and carry on. It goes on by itself.'),
          FilledButton(onPressed: _close, child: const Text('Close')),
          const SizedBox(height: 10),
        ];
      case UpdaterState.installing:
        return [
          _note(
              'If Android asks, press Update. My Bike then closes for a moment and tells you when it is ready.'),
          _quiet('Close', _close),
        ];
      case UpdaterState.readyToInstall:
        return [
          _note(said ??
              (_left > 0
                  ? 'Installs in $_left seconds. My Bike closes for a moment.'
                  : 'Everything is ready. My Bike closes for a moment.')),
          FilledButton(
              onPressed: () {
                _count?.cancel();
                setState(() => _left = 0);
                updater.wanted = true;
                unawaited(updater.installVerifiedUpdate());
              },
              child: const Text('Install now')),
          _quiet('Later', _later),
        ];
      case UpdaterState.needsPermission:
        return [
          _note(
              'Allow My Bike to install its own updates. This is needed only once. Switch it on and come back; the update then starts by itself.'),
          FilledButton(
              onPressed: updater.openInstallPermission,
              child: const Text('Open the setting')),
          _quiet('Later', _later),
        ];
      case UpdaterState.idle:
      case UpdaterState.upToDate:
      case UpdaterState.available:
      case UpdaterState.error:
        if (updater.waitingForWifi) {
          return [
            _note(
                'You are on mobile data. The update is ${Fmt.bytesHuman(update.sizeBytes)}.'),
            FilledButton(
                onPressed: () =>
                    unawaited(updater.start(allowMobileData: true)),
                child: const Text('Use mobile data')),
            _quiet('Wait for Wi-Fi', _close),
          ];
        }
        final failed = updater.state == UpdaterState.error;
        return [
          if (said != null) _note(said, bad: failed),
          FilledButton(
              onPressed: () => unawaited(updater.start()),
              child: Text(failed ? 'Try again' : 'Update now')),
          _quiet('Later', _later),
        ];
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: updater,
        builder: (context, _) {
          final p = context.palette;
          final under = updateUnderWay(updater), foot = _foot();
          return SafeArea(
            child: Centred(
              most: 520,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Material(
                  color: p.isDark
                      ? const Color(0xFF1B1E22)
                      : const Color(0xFFF6F7F9),
                  borderRadius: BorderRadius.circular(34),
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // The buttons stay in sight; what is above them scrolls.
                        Flexible(
                          child: SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _head(p, under),
                                const SizedBox(height: 18),
                                AnimatedSize(
                                  duration: const Duration(milliseconds: 260),
                                  curve: Curves.easeOutCubic,
                                  alignment: Alignment.topCenter,
                                  child: under
                                      ? UpdateSteps(updater: updater)
                                      : updater.waitingForWifi ||
                                              updater.state ==
                                                  UpdaterState.needsPermission
                                          ? const SizedBox(
                                              width: double.infinity)
                                          : UpdateNews(update: update),
                                ),
                                const SizedBox(height: 16),
                                if (foot.first is! ButtonStyleButton)
                                  foot.removeAt(0),
                              ],
                            ),
                          ),
                        ),
                        ...foot,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );

  Widget _head(BikePalette p, bool under) => Row(children: [
        ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.asset('assets/bike/icon.webp', width: 62, height: 62)),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(under ? 'Updating My Bike' : 'New update is ready',
                  style: const TextStyle(
                      fontSize: Type.large,
                      letterSpacing: -.8,
                      fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(
                  'My Bike ${update.versionName}, ${Fmt.bytesHuman(update.sizeBytes)}',
                  style: TextStyle(fontSize: Type.label, color: p.muted)),
            ],
          ),
        ),
      ]);
}

/// Something is being done, or was, that the steps can show.
bool updateUnderWay(UpdaterService u) => const {
      UpdaterState.downloading,
      UpdaterState.verifying,
      UpdaterState.readyToInstall,
      UpdaterState.installing
    }.contains(u.state);

/// What the new version brings, one thing on each line.
class UpdateNews extends StatelessWidget {
  final UpdateManifest update;
  const UpdateNews({super.key, required this.update});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (update.news.isEmpty) return const SizedBox(width: double.infinity);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Padding(
        padding: EdgeInsets.fromLTRB(2, 0, 0, 8),
        child: Text('What is new',
            style: TextStyle(
                fontSize: Type.heading,
                letterSpacing: -.5,
                fontWeight: FontWeight.w700)),
      ),
      NewsLines(lines: update.news, color: p.surface),
    ]);
  }
}

class NewsLines extends StatelessWidget {
  final List<String> lines;
  final Color color;
  const NewsLines({super.key, required this.lines, required this.color});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        decoration: BoxDecoration(
            color: color, borderRadius: BorderRadius.circular(24)),
        child: Column(children: [
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(CupertinoIcons.checkmark_alt,
                        size: 19, color: context.palette.accent),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(line,
                        style: const TextStyle(
                            fontSize: Type.label,
                            height: 1.35,
                            letterSpacing: -.2)),
                  ),
                ],
              ),
            ),
        ]),
      );
}

/// Download, check, install: how far each of them is, live.
class UpdateSteps extends StatelessWidget {
  final UpdaterService updater;
  const UpdateSteps({super.key, required this.updater});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = updater.state;
    final now = switch (s) {
      UpdaterState.downloading => 0,
      UpdaterState.verifying => 1,
      UpdaterState.installing => 2,
      _ => 2,
    };
    final part = switch (s) {
      UpdaterState.downloading => updater.downloadProgress,
      UpdaterState.installing => updater.installProgress,
      _ => null,
    };
    final whole = updater.availableUpdate?.sizeBytes ?? 0;
    final name = switch (s) {
      UpdaterState.downloading => 'Downloading',
      UpdaterState.verifying => 'Checking the download',
      UpdaterState.installing => 'Installing',
      _ => 'Ready to install',
    };
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
            color: p.surface, borderRadius: BorderRadius.circular(24)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(name,
                      style: const TextStyle(
                          fontSize: Type.body, fontWeight: FontWeight.w600)),
                ),
                if (part != null)
                  Text('${(part * 100).round()}%',
                      style: const TextStyle(
                          fontSize: Type.section,
                          letterSpacing: -.6,
                          fontWeight: FontWeight.w700,
                          fontFeatures: [FontFeature.tabularFigures()])),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(
                  minHeight: 9,
                  color: BikeColors.primary,
                  backgroundColor: p.separator,
                  value: s == UpdaterState.readyToInstall ? 1 : part),
            ),
            if (s == UpdaterState.downloading && whole > 0) ...[
              const SizedBox(height: 8),
              Text(
                  '${Fmt.bytesHuman(updater.downloadedBytes)} of ${Fmt.bytesHuman(whole)}',
                  style: TextStyle(fontSize: Type.small, color: p.muted)),
            ],
            const SizedBox(height: 16),
            Row(children: [
              for (final (i, l) in ['Download', 'Check', 'Install'].indexed)
                Expanded(
                  child: Column(children: [
                    Icon(
                        i < now
                            ? CupertinoIcons.checkmark_circle_fill
                            : i == now
                                ? CupertinoIcons.arrow_right_circle_fill
                                : CupertinoIcons.circle,
                        size: 24,
                        color: i < now
                            ? BikeColors.activeGreen
                            : i == now
                                ? p.accent
                                : p.muted.withValues(alpha: .5)),
                    const SizedBox(height: 5),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(l,
                          style: TextStyle(
                              fontSize: Type.caption,
                              fontWeight:
                                  i == now ? FontWeight.w600 : FontWeight.w500,
                              color: i > now ? p.muted : p.text)),
                    ),
                  ]),
                ),
            ]),
          ],
        ),
      ),
    );
  }
}
