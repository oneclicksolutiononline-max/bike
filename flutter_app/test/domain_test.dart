import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/core/calc.dart';
import 'package:my_bike/l10n/strings.dart';
import 'package:my_bike/services/gpx_service.dart';

void main() {
  group('Fuel & Mileage Calculations', () {
    test('10.19 km GPS ride at 60 km/L and ₹105/L gives 170 mL and ₹17.83', () {
      final res = BikeCalc.estimateFuelForDistance(
        distanceM: 10190,
        mileageKmpl: 60.0,
        fuelPricePaisePerL: 10500,
      );
      expect(res.fuelMl, 170);
      expect(res.fuelCostPaise, 1783);
    });

    test('Full-to-full 300 km with 2 L intermediate + 4 L closing = 50 km/L',
        () {
      final r = BikeCalc.computeFullToFullMileage([
        FuelFillRecord(
            odoM: 1000000,
            qtyMl: 5000,
            isFullTank: true,
            filledAt: DateTime(2026, 12, 1)),
        FuelFillRecord(
            odoM: 1100000,
            qtyMl: 2000,
            isFullTank: false,
            filledAt: DateTime(2026, 12, 2)),
        FuelFillRecord(
            odoM: 1300000,
            qtyMl: 4000,
            isFullTank: true,
            filledAt: DateTime(2026, 12, 3)),
      ]);
      expect(r.mileageKmpl, 50.0);
      expect(r.cycles.length, 1);
    });

    test(
        'Multiple cycles use total distance / total fuel (T17: 420 / 9 = 46.67 km/L)',
        () {
      final r = BikeCalc.computeFullToFullMileage([
        FuelFillRecord(
            odoM: 1000000,
            qtyMl: 5000,
            isFullTank: true,
            filledAt: DateTime(2026, 12, 1)),
        FuelFillRecord(
            odoM: 1300000,
            qtyMl: 6000,
            isFullTank: true,
            filledAt: DateTime(2026, 12, 2)),
        FuelFillRecord(
            odoM: 1420000,
            qtyMl: 3000,
            isFullTank: true,
            filledAt: DateTime(2026, 12, 3)),
      ]);
      expect(r.mileageKmpl, 46.67);
    });

    test(
        'GPS-only cycle skips incomplete coverage and marks complete ones as estimate',
        () {
      final r = BikeCalc.computeFullToFullMileage([
        FuelFillRecord(
            gpsTotalM: 0,
            qtyMl: 4000,
            isFullTank: true,
            completeCoverage: true,
            filledAt: DateTime(2026, 12, 1)),
        FuelFillRecord(
            gpsTotalM: 100000,
            qtyMl: 2000,
            isFullTank: false,
            completeCoverage: false,
            filledAt: DateTime(2026, 12, 2)),
        FuelFillRecord(
            gpsTotalM: 200000,
            qtyMl: 2000,
            isFullTank: true,
            completeCoverage: true,
            filledAt: DateTime(2026, 12, 3)),
      ], useGps: true);
      expect(r.mileageKmpl, isNull);
    });

    test('Derives missing third fuel value', () {
      final d1 = BikeCalc.deriveFuelTriple(qtyMl: 2500, ratePaise: 10540);
      expect(d1.amountPaise, 26350);
      final d2 =
          BikeCalc.deriveFuelTriple(ratePaise: 10000, amountPaise: 25000);
      expect(d2.qtyMl, 2500);
    });
  });

  group('Paid Ride Economics (Rapido / Work)', () {
    test(
        'Gross ₹205, 3+25+2=30 km, 50 km/L, ₹105/L, ₹10 fee, ₹5 parking = ₹127 net',
        () {
      final e = BikeCalc.computeJobEconomics(
        grossOrPayoutPaise: 20500,
        deductionsPaise: 1000,
        parkingPaise: 500,
        pickupM: 3000,
        paidM: 25000,
        emptyReturnM: 2000,
        durationSec: 3600,
        mileageKmpl: 50.0,
        fuelPricePaisePerL: 10500,
      );
      expect(e.workM, 30000);
      expect(e.estFuelMl, 600);
      expect(e.estFuelCostPaise, 6300);
      expect(e.netReceiptsPaise, 19500);
      expect(e.netEarningsPaise, 12700);
    });

    test('Already-net payout ₹195 with same costs equals exact same ₹127 net',
        () {
      final e = BikeCalc.computeJobEconomics(
        grossOrPayoutPaise: 19500,
        parkingPaise: 500,
        pickupM: 3000,
        paidM: 25000,
        emptyReturnM: 2000,
        mileageKmpl: 50.0,
        fuelPricePaisePerL: 10500,
      );
      expect(e.netEarningsPaise, 12700);
      expect(
          e.earnPerWorkHourPaise, isNull); // zero duration returns null -> dash
    });

    test('Zero distance & missing mileage return null rates safely', () {
      final e = BikeCalc.computeJobEconomics(
        grossOrPayoutPaise: 10000,
        mileageKmpl: null,
        fuelPricePaisePerL: 10500,
      );
      expect(e.netEarningsPaise, isNull);
      expect(e.earnPerWorkKmPaise, isNull);
      expect(e.earnPerPaidKmPaise, isNull);
    });
  });

  group('GPS Fix Filter & Geodesic Simulation', () {
    test(
        'Clean simulated 1,000 m straight track measures ~1,000 m within 1% tolerance',
        () {
      final filter = GpsFixFilter();
      const baseLat = 19.0000;
      const baseLng = 72.8000;
      // ~100 m north per step (~0.00089932 deg lat)
      for (int i = 0; i <= 10; i++) {
        filter.ingest(GpsSample(
          lat: baseLat + i * 0.00089932,
          lng: baseLng,
          accuracyM: 5.0,
          speedMps: 10.0,
          timeMs: 1000000 + i * 10000,
          monoMs: 1000 + i * 10000,
          segmentIndex: 0,
        ));
      }
      expect(filter.totalDistanceM, inInclusiveRange(990.0, 1010.0));
      expect(filter.gapCount, 0);
    });

    test(
        'Rejects weak fix, stale duplicate, impossible jump, and stationary drift',
        () {
      final filter = GpsFixFilter();
      expect(
          filter
              .ingest(const GpsSample(
                  lat: 19.0,
                  lng: 72.8,
                  accuracyM: 5,
                  timeMs: 1000,
                  monoMs: 1000,
                  segmentIndex: 0))
              .outcome,
          GpsFilterOutcome.accepted);
      expect(
          filter
              .ingest(const GpsSample(
                  lat: 19.001,
                  lng: 72.8,
                  accuracyM: 80,
                  timeMs: 5000,
                  monoMs: 5000,
                  segmentIndex: 0))
              .outcome,
          GpsFilterOutcome.rejectedWeakAccuracy);
      expect(
          filter
              .ingest(const GpsSample(
                  lat: 19.001,
                  lng: 72.8,
                  accuracyM: 5,
                  timeMs: 1000,
                  monoMs: 1000,
                  segmentIndex: 0))
              .outcome,
          GpsFilterOutcome.rejectedStale);
      expect(
          filter
              .ingest(const GpsSample(
                  lat: 19.05,
                  lng: 72.85,
                  accuracyM: 5,
                  timeMs: 5000,
                  monoMs: 5000,
                  segmentIndex: 0))
              .outcome,
          GpsFilterOutcome.rejectedJump);
      expect(
          filter
              .ingest(const GpsSample(
                  lat: 19.00001,
                  lng: 72.80001,
                  accuracyM: 8,
                  speedMps: 0.1,
                  timeMs: 9000,
                  monoMs: 9000,
                  segmentIndex: 0))
              .outcome,
          GpsFilterOutcome.rejectedDrift);
      expect(filter.totalDistanceM, 0);
    });

    test(
        'A pause adds nothing; a hole on the way counts at least its straight line',
        () {
      final filter = GpsFixFilter(maxGapMs: 60000);
      filter.ingest(const GpsSample(
          lat: 19.0,
          lng: 72.8,
          accuracyM: 5,
          timeMs: 1000,
          monoMs: 1000,
          segmentIndex: 0));
      filter.breakSegment();
      filter.ingest(const GpsSample(
          lat: 19.05,
          lng: 72.85,
          accuracyM: 5,
          timeMs: 10000,
          monoMs: 10000,
          segmentIndex: 1));
      expect(filter.totalDistanceM, 0);

      final gapRes = filter.ingest(const GpsSample(
          lat: 19.06,
          lng: 72.86,
          accuracyM: 5,
          timeMs: 150000,
          monoMs: 150000,
          segmentIndex: 1));
      expect(gapRes.outcome, GpsFilterOutcome.gapStarted);
      expect(filter.gapCount, 1);
      expect(filter.totalDistanceM, closeTo(1530, 15));
      // Carried there by train or plane: a hole, but no ride.
      final carried = filter.ingest(const GpsSample(
          lat: 20.06,
          lng: 72.86,
          accuracyM: 5,
          timeMs: 300000,
          monoMs: 300000,
          segmentIndex: 2));
      expect(carried.isNewGap, true);
      expect(filter.totalDistanceM, closeTo(1530, 15));
    });

    GpsSample fix(double metres, int second,
            {double acc = 6, double? speed, int clock = 0, int? mono}) =>
        GpsSample(
            lat: 19 + metres / 110540,
            lng: 72.8,
            accuracyM: acc,
            speedMps: speed,
            timeMs: 1000000000 + second * 1000 + clock,
            monoMs: mono ?? 5000000 + second * 1000,
            segmentIndex: 0);

    test('The way of the server is drawn, and the recorded line without it',
        () {
      final line = BikeCalc.encodePolyline(
          [(lat: 18.5, lng: 73.8), (lat: 18.51, lng: 73.8)]);
      final old = BikeCalc.wayOf({'track_polyline': '$line $line'});
      expect((old.lines.length, old.guesses.length), (2, 0));
      final now = BikeCalc.wayOf({
        'track_polyline': '$line $line',
        'way': {
          'lines': [line],
          'guesses': [line, '']
        }
      });
      expect((now.lines.length, now.guesses.length), (1, 1));
      expect(BikeCalc.wayOf(const {}).lines, isEmpty);
    });

    test('Ten minutes at a standstill are ten minutes', () {
      final f = GpsFixFilter()..ingest(fix(0, 0, speed: 0));
      for (var s = 1; s <= 600; s++) {
        f.ingest(fix(0, s, speed: 0));
      }
      f.ingest(fix(20, 601, speed: 12));
      f.ingest(fix(40, 602, speed: 15));
      expect(f.idleMs, 600000);
      expect(f.movingMs, 2000);
    });

    test('A weak fix counts only when the satellites say that it moves', () {
      final f = GpsFixFilter()..ingest(fix(0, 0));
      expect(f.ingest(fix(150, 10, acc: 60)).outcome,
          GpsFilterOutcome.rejectedWeakAccuracy);
      expect(f.ingest(fix(150, 10, acc: 60, speed: 0.3)).outcome,
          GpsFilterOutcome.rejectedWeakAccuracy);
      expect(f.ingest(fix(150, 10, acc: 120, speed: 15)).outcome,
          GpsFilterOutcome.rejectedWeakAccuracy);
      expect(f.ingest(fix(150, 10, acc: 60, speed: 15)).outcome,
          GpsFilterOutcome.accepted);
    });

    test('The clock of the phone may be wrong, and the phone may restart', () {
      final f = GpsFixFilter()..ingest(fix(0, 0));
      // Two minutes ahead, then the satellites' own time again.
      expect(f.ingest(fix(20, 2, clock: 120000)).outcome,
          GpsFilterOutcome.accepted);
      expect(f.ingest(fix(40, 4)).outcome, GpsFilterOutcome.accepted);
      expect(
          f.ingest(fix(60, 40, mono: 900)).outcome, GpsFilterOutcome.accepted,
          reason: 'counting began anew');
    });
  });

  group('Updater Validation, Numerals & GPX', () {
    test('Normalizes Marathi Devanagari numerals', () {
      expect(AppStrings.normalizeDigits('२.५० लिटर, दर १०५.४०'),
          '2.50 लिटर, दर 105.40');
      expect(AppStrings.parseNum('१,३५०.५'), 1350.5);
    });

    test(
        'Rejects untrusted URLs, /releases/latest/ APK URLs, wrong appId, and downgrades',
        () {
      expect(
          BikeCalc.isAllowedUpdateUrl('https://evil.example/app.apk'), isFalse);
      expect(
          BikeCalc.isAllowedUpdateUrl(
              'http://github.com/oneclicksolutiononline-max/bike/releases/download/v2.0.0/a.apk'),
          isFalse);
      expect(
          BikeCalc.isAllowedUpdateUrl(
              'https://github.com/oneclicksolutiononline-max/bike/releases/download/v2.0.0/MyBike-v2.0.0.apk'),
          isTrue);

      final valid = {
        'schemaVersion': 1,
        'channel': 'stable',
        'applicationId': 'com.mybike.my_bike',
        'versionCode': 20001,
        'minSdk': 24,
        'supportedAbis': ['arm64-v8a'],
        'apkUrl':
            'https://github.com/oneclicksolutiononline-max/bike/releases/download/v2.0.1/MyBike-v2.0.1.apk',
      };
      expect(
        BikeCalc.isNewerCompatibleRelease(
          manifest: valid,
          installedAppId: 'com.mybike.my_bike',
          installedVersionCode: 20000,
          deviceSdk: 34,
          deviceAbis: ['arm64-v8a'],
          channel: 'stable',
        ),
        isTrue,
      );
      expect(
        BikeCalc.isNewerCompatibleRelease(
          manifest: {...valid, 'versionCode': 20000},
          installedAppId: 'com.mybike.my_bike',
          installedVersionCode: 20000,
          deviceSdk: 34,
          deviceAbis: ['arm64-v8a'],
          channel: 'stable',
        ),
        isFalse,
      );
      expect(
        BikeCalc.isNewerCompatibleRelease(
          manifest: {
            ...valid,
            'apkUrl':
                'https://github.com/oneclicksolutiononline-max/bike/releases/latest/download/MyBike.apk'
          },
          installedAppId: 'com.mybike.my_bike',
          installedVersionCode: 20000,
          deviceSdk: 34,
          deviceAbis: ['arm64-v8a'],
          channel: 'stable',
        ),
        isFalse,
      );
    });

    test('GPX export preserves separate segments across pause/gap', () {
      final xml = GpxService.buildGpx(rideName: 'Test Ride', points: [
        {
          'segment_index': 0,
          'lat': 19.0,
          'lng': 72.8,
          'time_ms': 1700000000000
        },
        {
          'segment_index': 1,
          'lat': 19.1,
          'lng': 72.9,
          'time_ms': 1700000060000
        },
      ]);
      expect(xml.split('<trkseg>').length - 1, 2);
      expect(xml.contains('lat="19.0" lon="72.8"'), isTrue);
    });
  });

  test('trip speeds: top without spikes, slowest half kilometre, stops', () {
    final pts = <TripPoint>[];
    var lat = 18.5, t = 0;
    void ride(int seconds, double mps) {
      for (var i = 0; i < seconds; i++) {
        t += 1000;
        lat += mps / 111195;
        pts.add(TripPoint(lat, 73.8, mps, 6, t, 0));
      }
    }

    pts.add(const TripPoint(18.5, 73.8, 0, 6, 0, 0));
    ride(100, 10);
    t += 60000; // A red light: nothing new is recorded.
    ride(200, 5);
    pts.add(TripPoint(lat, 73.8, 44, 6, t += 1000, 0)); // One wild reading.
    ride(100, 15);
    final s = TripStats.of(pts);
    expect(s.max, closeTo(54, .5));
    expect(s.slowest, closeTo(18, 1));
    expect(s.stops, 1);
    expect(s.profile.length, inInclusiveRange(8, 48));
    expect(s.profile.first, closeTo(36, 3));
    expect(s.profile.last, closeTo(54, 4));
    expect(TripStats.fromJson(s.toJson())!.profile, s.profile);
    expect(TripStats.of(const []).max, isNull);
  });
}
