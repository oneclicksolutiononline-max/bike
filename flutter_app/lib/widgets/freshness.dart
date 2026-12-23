import 'package:flutter/material.dart' hide Text;
import '../l10n/tongue.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import 'ios_ui.dart';
import 'words.dart';
import '../layout.dart';

/// Dot and word: live, offline, syncing or needing attention. Tapping it says
/// when the data was last read.
class FreshnessMark extends StatelessWidget {
  final BikeStore store;
  final DataSection section;
  const FreshnessMark({super.key, required this.store, required this.section});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([store.status, store.sync]),
        builder: (context, _) {
          final p = context.palette;
          final st = store.statusOf(section);
          final sync = store.sync;
          final at = st.at == null
              ? 'Not updated yet'
              : 'Updated ${Fmt.clock(st.at!)}';
          final waits = '${sync.pendingCount} waiting to sync';
          final (color, text, detail) = sync.attentionCount > 0
              ? (
                  p.danger,
                  'Check',
                  '${sync.attentionCount} saved on this phone could not sync'
                )
              : switch (st.state) {
                  Freshness.offline => (p.warning, 'Offline', at),
                  Freshness.failed => (
                      p.warning,
                      'Not updated',
                      'The server had a problem. $at'
                    ),
                  // Not worth a word before anything is shown at all.
                  Freshness.updating when store.isLoaded(section) => (
                      p.warning,
                      'Updating',
                      'Checking for newer figures'
                    ),
                  Freshness.updating => (p.success, '', at),
                  Freshness.live when sync.isSyncing && sync.pendingCount > 0 =>
                    (p.warning, 'Syncing', waits),
                  Freshness.live when sync.pendingCount > 0 => (
                      p.warning,
                      'Waiting',
                      waits
                    ),
                  Freshness.live => (p.success, '', at),
                };
          // Only worth a word when something is not as it should be.
          if (text.isEmpty) return const SizedBox();
          return Semantics(
            button: true,
            label: '${tr(text)}. ${tr(detail)}',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => showSnack(context, detail),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                child: Row(children: [
                  Container(
                      width: 8,
                      height: 8,
                      decoration:
                          BoxDecoration(color: color, shape: BoxShape.circle)),
                  const SizedBox(width: 6),
                  Text(text,
                      style: TextStyle(fontSize: Type.small, color: p.muted)),
                ]),
              ),
            ),
          );
        },
      );
}
