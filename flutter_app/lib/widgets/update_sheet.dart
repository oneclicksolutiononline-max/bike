import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../services/updater_service.dart';
import '../theme.dart';
import '../utils.dart';
import 'words.dart';
import '../layout.dart';

/// Tells about a new version as soon as the app opens. The download then runs
/// behind the pages.
Future<void> showUpdateSheet(
    BuildContext context, UpdaterService updater) async {
  final upd = updater.availableUpdate;
  if (upd == null) return;
  final go = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x8A080C10),
    builder: (_) => _UpdateSheet(updater: updater, update: upd),
  );
  if (go != true) await updater.dismissUpdate();
}

class _UpdateSheet extends StatelessWidget {
  final UpdaterService updater;
  final UpdateManifest update;
  const _UpdateSheet({required this.updater, required this.update});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Material(
          color: p.isDark ? const Color(0xFF1B1E22) : const Color(0xFFF6F7F9),
          borderRadius: BorderRadius.circular(34),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Image.asset('assets/bike/icon.webp',
                          width: 62, height: 62)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('New update is ready',
                            style: TextStyle(
                                fontSize: Type.large,
                                letterSpacing: -.8,
                                fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text(
                            'My Bike ${update.versionName}, ${Fmt.bytesHuman(update.sizeBytes)}',
                            style: TextStyle(
                                fontSize: Type.label, color: p.muted)),
                      ],
                    ),
                  ),
                ]),
                if (update.news.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.fromLTRB(2, 18, 0, 8),
                    child: Text('What is new',
                        style: TextStyle(
                            fontSize: Type.heading,
                            letterSpacing: -.5,
                            fontWeight: FontWeight.w700)),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(24)),
                    child: Column(children: [
                      for (final line in update.news)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 1),
                                child: Icon(CupertinoIcons.checkmark_alt,
                                    size: 19, color: p.accent),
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
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Update now')),
                const SizedBox(height: 10),
                Text('You can keep using the app while it updates.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: Type.small, color: p.muted)),
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text('Later',
                        style: TextStyle(
                            fontSize: Type.body,
                            fontWeight: FontWeight.w600,
                            color: p.text))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
