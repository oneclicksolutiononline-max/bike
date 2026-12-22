import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/l10n/app_localizations.dart';
import 'package:my_bike/screens/garage_sheets.dart';
import 'package:my_bike/screens/modals.dart';
import 'package:my_bike/state/bike_store.dart';
import 'package:my_bike/theme.dart';
import 'support/app.dart';
import 'support/fakes.dart';

/// Opens each sheet on a narrow phone with enlarged text. A layout error or
/// overflow in any of them fails the test.
void main() {
  setUp(mockPlugins);

  final api = FakeApi();
  final sync = FakeSync(api);
  final sheets = <String, void Function(BuildContext, BikeStore)>{
    'add bike': (c, s) => openBikeSheet(c, api, onSaved: () {}),
    'edit bike': (c, s) =>
        openBikeSheet(c, api, existing: api.bike, onSaved: () {}),
    for (final mode in ['gps_only', 'both', 'odo_only']) ...{
      'start ride $mode': (c, s) => openStartRideSheet(c, api,
          sync: sync,
          bike: api.bike,
          latestOdoM: 24863400,
          defaultMode: mode,
          defaultPurpose: 'personal'),
      'end ride $mode': (c, s) => openEndRideReviewSheet(c, api,
          sync: sync,
          bike: api.bike,
          openRide: {'id': 'r9', 'start_odo_m': 24863400},
          gpsDistanceM: 12400,
          elapsedSec: 1800,
          movingSec: 1500,
          pausedSec: 60,
          gapCount: 1,
          distanceMode: mode,
          mileageKmpl: 55,
          fuelPricePaise: 10540),
    },
    'fuel': (c, s) => openFuelSheet(c, api,
        bike: api.bike, latestOdoM: 24863400, onSaved: () {}),
    'maintenance': (c, s) => openMaintSheet(c, api,
        bike: api.bike, latestOdoM: 24863400, onSaved: () {}),
    'job': (c, s) => openJobSheet(c, api,
        rideId: 'r9', mileageKmpl: 55, fuelPricePaise: 10540, onSaved: () {}),
    'expense': (c, s) => openExpenseSheet(c, api, rideId: 'r9', onSaved: () {}),
    'stop': (c, s) => openAddStopSheet(c, api,
        rideId: 'r9', lat: 18.5, lng: 73.8, onSaved: () {}),
    'offer calculator': (c, s) =>
        openOfferCalculatorSheet(c, mileageKmpl: 55, fuelPricePaise: 10540),
    'voice': (c, s) => openVoiceSheet(c, api, onParsed: (_) {}),
    'document': openDocumentSheet,
    'renew document': (c, s) => openDocumentSheet(c, s,
        renew: {'id': 'd1', 'doc_type': 'PUC', 'title': 'PUC certificate'}),
    'service': openServiceSheet,
  };

  for (final e in sheets.entries) {
    testWidgets('${e.key} sheet fits a small phone', (t) async {
      t.view.physicalSize = const Size(1080, 2100);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      final store = BikeStore(api: api, sync: sync);
      await store.load(DataSection.home);
      await t.pumpWidget(MaterialApp(
        theme: BikeTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (c, child) => MediaQuery.withClampedTextScaling(
            minScaleFactor: 1.15, child: child!),
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
                onPressed: () => e.value(c, store), child: const Text('open')),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Close'), findsOneWidget);
      expect(t.takeException(), isNull);
      store.dispose();
    });
  }
}
