import 'dart:math' as math;

/// Pure, deterministic integer-safe calculation engine for My Bike.
/// - Distances in metres (int)
/// - Fuel in millilitres (int)
/// - Money in paise (int)
class BikeCalc {
  static const double _earthRadiusM = 6371000.0;

  /// Geodesic distance between two WGS-84 coordinates (Haversine formula in metres).
  static double haversineMeters(
      double lat1, double lng1, double lat2, double lng2) {
    final dLat = _toRad(lat2 - lat1);
    final dLng = _toRad(lng2 - lng1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_toRad(lat1)) *
            math.cos(_toRad(lat2)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return _earthRadiusM * c;
  }

  static double _toRad(double deg) => deg * (math.pi / 180.0);

  /// Estimate fuel consumption & cost for a distance (metres).
  /// Rounds fuel to nearest mL and cost once to nearest paise from unrounded litres.
  /// Example: 10.19 km at 60 km/L and ₹105/L -> 170 mL and 1783 paise (₹17.83).
  static ({int? fuelMl, int? fuelCostPaise}) estimateFuelForDistance({
    required int? distanceM,
    required double? mileageKmpl,
    required int? fuelPricePaisePerL,
  }) {
    if (distanceM == null ||
        distanceM < 0 ||
        mileageKmpl == null ||
        mileageKmpl <= 0) {
      return (fuelMl: null, fuelCostPaise: null);
    }
    final exactLitres = (distanceM / 1000.0) / mileageKmpl;
    final fuelMl = (exactLitres * 1000.0).round();
    final costPaise = (fuelPricePaisePerL != null && fuelPricePaisePerL > 0)
        ? (exactLitres * fuelPricePaisePerL).round()
        : null;
    return (fuelMl: fuelMl, fuelCostPaise: costPaise);
  }

  /// True full-to-full mileage across valid fill cycles.
  /// Excludes the opening fill; sums intermediate partial fills + closing full fill.
  /// For multiple cycles: totalDistance / totalFuel (never average of averages).
  static ({double? mileageKmpl, List<MileageCycle> cycles})
      computeFullToFullMileage(
    List<FuelFillRecord> records, {
    bool useGps = false,
  }) {
    final sorted = records.where((r) {
      if (useGps) return r.gpsTotalM != null;
      return r.odoM != null;
    }).toList()
      ..sort((a, b) {
        final av = useGps ? a.gpsTotalM! : a.odoM!;
        final bv = useGps ? b.gpsTotalM! : b.odoM!;
        final c = av.compareTo(bv);
        return c != 0 ? c : a.filledAt.compareTo(b.filledAt);
      });

    final cycles = <MileageCycle>[];
    FuelFillRecord? prevFull;
    int midFuelMl = 0;
    bool complete = true;

    for (final f in sorted) {
      if (prevFull != null) {
        midFuelMl += f.qtyMl;
        if (useGps && !f.completeCoverage) complete = false;
        if (f.isFullTank) {
          final startM = useGps ? prevFull.gpsTotalM! : prevFull.odoM!;
          final endM = useGps ? f.gpsTotalM! : f.odoM!;
          final distM = endM - startM;
          if (complete && distM > 0 && midFuelMl > 0) {
            cycles.add(MileageCycle(
              distanceM: distM,
              fuelMl: midFuelMl,
              mileageKmpl:
                  ((distM / 1000.0) / (midFuelMl / 1000.0) * 100).round() /
                      100.0,
              isGpsEstimate: useGps,
            ));
          }
          prevFull = f;
          midFuelMl = 0;
          complete = !useGps || f.completeCoverage;
        }
      } else if (f.isFullTank) {
        prevFull = f;
        midFuelMl = 0;
        complete = !useGps || f.completeCoverage;
      }
    }

    int distSum = 0;
    int fuelSum = 0;
    for (final c in cycles) {
      distSum += c.distanceM;
      fuelSum += c.fuelMl;
    }
    final overall = fuelSum > 0
        ? ((distSum / 1000.0) / (fuelSum / 1000.0) * 100).round() / 100.0
        : null;
    return (mileageKmpl: overall, cycles: cycles);
  }

  /// Paid ride economics (Rapido / other work).
  /// When [isNetPayout] is true, caller passes only amounts *excluded* from that payout.
  /// Gross ₹205, 3+25+2=30 work km, 50 km/L, ₹105/L, ₹10 fee, ₹5 parking -> 0.60 L, ₹63 fuel, ₹127 net.
  /// Net payout ₹195 with same costs -> exact same ₹127 net.
  static JobEconomics computeJobEconomics({
    required int grossOrPayoutPaise,
    int tipsPaise = 0,
    int incentivePaise = 0,
    int deductionsPaise = 0,
    int tollsPaise = 0,
    int parkingPaise = 0,
    int otherCostPaise = 0,
    int pickupM = 0,
    int paidM = 0,
    int emptyReturnM = 0,
    int durationSec = 0,
    int waitSec = 0,
    required double? mileageKmpl,
    required int? fuelPricePaisePerL,
  }) {
    final int workM = math.max<int>(0, pickupM) +
        math.max<int>(0, paidM) +
        math.max<int>(0, emptyReturnM);
    final int netReceiptsPaise =
        grossOrPayoutPaise + tipsPaise + incentivePaise - deductionsPaise;
    final fuel = estimateFuelForDistance(
      distanceM: workM,
      mileageKmpl: mileageKmpl,
      fuelPricePaisePerL: fuelPricePaisePerL,
    );
    final int directCostsPaise = math.max<int>(0, tollsPaise) +
        math.max<int>(0, parkingPaise) +
        math.max<int>(0, otherCostPaise);
    final int? netEarningsPaise = fuel.fuelCostPaise != null
        ? (netReceiptsPaise - fuel.fuelCostPaise! - directCostsPaise)
        : null;
    final int totalSec =
        math.max<int>(0, durationSec) + math.max<int>(0, waitSec);

    final earnPerWorkKm = (netEarningsPaise != null && workM > 0)
        ? (netEarningsPaise / (workM / 1000.0)).round()
        : null;
    final earnPerPaidKm = (netEarningsPaise != null && paidM > 0)
        ? (netEarningsPaise / (paidM / 1000.0)).round()
        : null;
    final earnPerHour = (netEarningsPaise != null && totalSec > 0)
        ? (netEarningsPaise / (totalSec / 3600.0)).round()
        : null;

    return JobEconomics(
      workM: workM,
      paidM: math.max<int>(0, paidM),
      netReceiptsPaise: netReceiptsPaise,
      estFuelMl: fuel.fuelMl,
      estFuelCostPaise: fuel.fuelCostPaise,
      directExpensesPaise: directCostsPaise,
      netEarningsPaise: netEarningsPaise,
      earnPerWorkKmPaise: earnPerWorkKm,
      earnPerPaidKmPaise: earnPerPaidKm,
      earnPerWorkHourPaise: earnPerHour,
    );
  }

  /// Derive the missing third value from any two petrol inputs (qty mL, rate paise/L, amount paise).
  static ({int? qtyMl, int? ratePaise, int? amountPaise}) deriveFuelTriple({
    int? qtyMl,
    int? ratePaise,
    int? amountPaise,
  }) {
    if (qtyMl != null &&
        qtyMl > 0 &&
        ratePaise != null &&
        ratePaise > 0 &&
        amountPaise == null) {
      return (
        qtyMl: qtyMl,
        ratePaise: ratePaise,
        amountPaise: ((qtyMl / 1000.0) * ratePaise).round()
      );
    }
    if (qtyMl == null &&
        ratePaise != null &&
        ratePaise > 0 &&
        amountPaise != null &&
        amountPaise > 0) {
      return (
        qtyMl: ((amountPaise / ratePaise) * 1000.0).round(),
        ratePaise: ratePaise,
        amountPaise: amountPaise
      );
    }
    if (ratePaise == null &&
        qtyMl != null &&
        qtyMl > 0 &&
        amountPaise != null &&
        amountPaise > 0) {
      return (
        qtyMl: qtyMl,
        ratePaise: (amountPaise / (qtyMl / 1000.0)).round(),
        amountPaise: amountPaise
      );
    }
    return (qtyMl: qtyMl, ratePaise: ratePaise, amountPaise: amountPaise);
  }

  /// Decode Google Maps encoded polyline string into list of (lat, lng) pairs.
  static String encodePolyline(List<({double lat, double lng})> points) {
    final out = StringBuffer();
    var lastLat = 0, lastLng = 0;
    void write(int delta) {
      var v = delta < 0 ? ~(delta << 1) : delta << 1;
      while (v >= 0x20) {
        out.writeCharCode((0x20 | (v & 0x1f)) + 63);
        v >>= 5;
      }
      out.writeCharCode(v + 63);
    }

    for (final p in points) {
      final lat = (p.lat * 1e5).round(), lng = (p.lng * 1e5).round();
      write(lat - lastLat);
      write(lng - lastLng);
      lastLat = lat;
      lastLng = lng;
    }
    return out.toString();
  }

  /// The way of a trip as the server gives it: what is known, and straight
  /// guesses across the holes that no earlier trip could close.
  static ({
    List<List<({double lat, double lng})>> lines,
    List<List<({double lat, double lng})>> guesses
  }) wayOf(Map ride) {
    List<List<({double lat, double lng})>> all(Iterable list) => [
          for (final x in list)
            if ('$x'.isNotEmpty) decodePolyline('$x')
        ].where((l) => l.isNotEmpty).toList();
    final way = ride['way'];
    return way is Map
        ? (
            lines: all(way['lines'] as List? ?? const []),
            guesses: all(way['guesses'] as List? ?? const [])
          )
        : (
            lines: all('${ride['track_polyline'] ?? ''}'.split(' ')),
            guesses: []
          );
  }

  /// Drops points that lie within [toleranceM] of the line through their
  /// neighbours (Douglas-Peucker), keeping the shape of the route.
  static List<({double lat, double lng})> simplifyPath(
      List<({double lat, double lng})> pts,
      {double toleranceM = 6}) {
    if (pts.length < 3) return pts;
    final cosLat = math.cos(pts.first.lat * math.pi / 180);
    double x(int i) => pts[i].lng * 111320 * cosLat;
    double y(int i) => pts[i].lat * 110540;
    final keep = List<bool>.filled(pts.length, false)
      ..first = true
      ..last = true;
    final stack = [(0, pts.length - 1)];
    while (stack.isNotEmpty) {
      final (a, b) = stack.removeLast();
      var worst = 0.0, at = -1;
      final dx = x(b) - x(a), dy = y(b) - y(a);
      final len2 = dx * dx + dy * dy;
      for (var i = a + 1; i < b; i++) {
        final t = len2 == 0
            ? 0.0
            : (((x(i) - x(a)) * dx + (y(i) - y(a)) * dy) / len2)
                .clamp(0.0, 1.0);
        final ex = x(i) - x(a) - t * dx, ey = y(i) - y(a) - t * dy;
        final d = math.sqrt(ex * ex + ey * ey);
        if (d > worst) {
          worst = d;
          at = i;
        }
      }
      if (worst > toleranceM) {
        keep[at] = true;
        stack
          ..add((a, at))
          ..add((at, b));
      }
    }
    return [
      for (var i = 0; i < pts.length; i++)
        if (keep[i]) pts[i]
    ];
  }

  static List<({double lat, double lng})> decodePolyline(String encoded) {
    final pts = <({double lat, double lng})>[];
    int idx = 0;
    int lat = 0;
    int lng = 0;
    while (idx < encoded.length) {
      int b;
      int shift = 0;
      int result = 0;
      do {
        if (idx >= encoded.length) return pts;
        b = encoded.codeUnitAt(idx++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      final dLat = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      lat += dLat;

      shift = 0;
      result = 0;
      do {
        if (idx >= encoded.length) return pts;
        b = encoded.codeUnitAt(idx++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      final dLng = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      lng += dLng;

      pts.add((lat: lat / 1e5, lng: lng / 1e5));
    }
    return pts;
  }

  /// Validate a candidate update manifest URL strictly (HTTPS official GitHub releases only).
  static bool isAllowedUpdateUrl(String rawUrl,
      {String repo = 'oneclicksolutiononline-max/bike'}) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || uri.scheme != 'https') return false;
    final host = uri.host.toLowerCase();
    final allowedHosts = {
      'github.com',
      'objects.githubusercontent.com',
      'release-assets.githubusercontent.com',
      'github-releases.githubusercontent.com',
    };
    if (!allowedHosts.contains(host)) return false;
    if (host == 'github.com' && !uri.path.startsWith('/$repo/releases/'))
      return false;
    return true;
  }

  /// Determine whether a remote release is a valid newer build.
  static bool isNewerCompatibleRelease({
    required Map<String, dynamic> manifest,
    required String installedAppId,
    required int installedVersionCode,
    required int deviceSdk,
    required List<String> deviceAbis,
    required String channel,
  }) {
    if (manifest['schemaVersion'] != 1) return false;
    if (manifest['channel'] != channel) return false;
    if (manifest['applicationId'] != installedAppId) return false;
    final remoteCode = (manifest['versionCode'] as num?)?.toInt() ?? 0;
    if (remoteCode <= installedVersionCode) return false;
    final minSdk = (manifest['minSdk'] as num?)?.toInt() ?? 1;
    if (deviceSdk < minSdk) return false;
    final apkUrl = manifest['apkUrl']?.toString() ?? '';
    if (apkUrl.contains('/releases/latest/') || !isAllowedUpdateUrl(apkUrl))
      return false;
    final remoteAbis = ((manifest['supportedAbis'] as List?) ?? [])
        .map((e) => e.toString())
        .toSet();
    if (remoteAbis.isNotEmpty &&
        deviceAbis.isNotEmpty &&
        remoteAbis.intersection(deviceAbis.toSet()).isEmpty) {
      return false;
    }
    return true;
  }
}

class FuelFillRecord {
  final int? odoM;
  final int? gpsTotalM;
  final int qtyMl;
  final bool isFullTank;
  final bool completeCoverage;
  final DateTime filledAt;
  const FuelFillRecord({
    this.odoM,
    this.gpsTotalM,
    required this.qtyMl,
    required this.isFullTank,
    this.completeCoverage = true,
    required this.filledAt,
  });
}

class MileageCycle {
  final int distanceM;
  final int fuelMl;
  final double mileageKmpl;
  final bool isGpsEstimate;
  const MileageCycle({
    required this.distanceM,
    required this.fuelMl,
    required this.mileageKmpl,
    this.isGpsEstimate = false,
  });
}

class JobEconomics {
  final int workM;
  final int paidM;
  final int netReceiptsPaise;
  final int? estFuelMl;
  final int? estFuelCostPaise;
  final int directExpensesPaise;
  final int? netEarningsPaise;
  final int? earnPerWorkKmPaise;
  final int? earnPerPaidKmPaise;
  final int? earnPerWorkHourPaise;
  const JobEconomics({
    required this.workM,
    required this.paidM,
    required this.netReceiptsPaise,
    this.estFuelMl,
    this.estFuelCostPaise,
    required this.directExpensesPaise,
    this.netEarningsPaise,
    this.earnPerWorkKmPaise,
    this.earnPerPaidKmPaise,
    this.earnPerWorkHourPaise,
  });
}

class GpsSample {
  final double lat;
  final double lng;
  final double accuracyM;
  final double? speedMps;
  final double? bearing;
  final int timeMs;
  final int monoMs;
  final int segmentIndex;

  const GpsSample({
    required this.lat,
    required this.lng,
    required this.accuracyM,
    this.speedMps,
    this.bearing,
    required this.timeMs,
    required this.monoMs,
    required this.segmentIndex,
  });

  GpsSample inPart(int part) => GpsSample(
      lat: lat,
      lng: lng,
      accuracyM: accuracyM,
      speedMps: speedMps,
      bearing: bearing,
      timeMs: timeMs,
      monoMs: monoMs,
      segmentIndex: part);
}

enum GpsFilterOutcome {
  accepted,
  rejectedWeakAccuracy,
  rejectedStale,
  rejectedDrift,
  rejectedJump,
  gapStarted
}

class GpsFilterResult {
  final GpsFilterOutcome outcome;
  final double addedMeters;
  final bool moving;
  final bool isNewGap;
  const GpsFilterResult(this.outcome,
      {this.addedMeters = 0, this.moving = false, this.isNewGap = false});
}

/// Filters noisy/stale/duplicate/jumping/drifting GPS fixes and tracks gaps explicitly.
/// Never bridges a pause or midnight. Where the phone had no position on the way, the line is
/// broken and the straight distance counts, the least it can have been; the server finds the
/// road of earlier trips for it (app/way.js).
class GpsFixFilter {
  final double maxAccuracyM;
  final double
      maxPlausibleSpeedMps; // ~162 km/h for commuter motorcycle sanity cap
  final int maxGapMs;
  final double stationaryNoiseFloorM;
  final double bridgeableGapM;

  GpsSample? _lastAccepted;

  /// The last fix that was looked at, also when it did not count as movement.
  GpsSample? _lastHeard;
  double totalDistanceM = 0;
  int gapCount = 0;
  int movingMs = 0;
  int idleMs = 0;

  GpsFixFilter({
    this.maxAccuracyM = 35.0,
    this.maxPlausibleSpeedMps = 45.0,
    this.maxGapMs = 60000,
    this.stationaryNoiseFloorM = 4.0,
    this.bridgeableGapM = 200.0,
  });

  /// Call on pause/resume or midnight segment split so no phantom segment is added.
  void breakSegment() {
    _lastAccepted = null;
    _lastHeard = null;
  }

  /// Time from [a] to [b]. The clock that runs since the phone was started
  /// cannot be set; after a restart in the middle of a trip it begins anew.
  static int msBetween(int aTime, int aMono, int bTime, int bMono) {
    final byDay = bTime - aTime, byMono = bMono - aMono;
    if (aMono <= 0 || bMono <= 0) return byDay;
    return (byDay - byMono).abs() > 15 * 60000 && byMono < 0 ? byDay : byMono;
  }

  static int _since(GpsSample a, GpsSample b) =>
      msBetween(a.timeMs, a.monoMs, b.timeMs, b.monoMs);

  void restoreTotals(
      {required double distanceM,
      required int gaps,
      int movingMillis = 0,
      int idleMillis = 0}) {
    totalDistanceM = distanceM;
    gapCount = gaps;
    movingMs = movingMillis;
    idleMs = idleMillis;
  }

  GpsFilterResult ingest(GpsSample fix) {
    if (!fix.lat.isFinite ||
        !fix.lng.isFinite ||
        fix.lat.abs() > 90 ||
        fix.lng.abs() > 180) {
      return const GpsFilterResult(GpsFilterOutcome.rejectedStale);
    }
    final prev = _lastAccepted;
    if (fix.accuracyM <= 0 ||
        (fix.accuracyM > maxAccuracyM && !_movedAnyway(prev, fix))) {
      return const GpsFilterResult(GpsFilterOutcome.rejectedWeakAccuracy);
    }

    if (prev == null) {
      _lastAccepted = _lastHeard = fix;
      return const GpsFilterResult(GpsFilterOutcome.accepted);
    }

    // Enforce monotonic time & reject duplicates/stale fixes
    final dtMs = _since(prev, fix);
    if (dtMs <= 0) {
      return const GpsFilterResult(GpsFilterOutcome.rejectedStale);
    }
    // Only what passed since the last fix: standing still counts once.
    final tickMs = math.max(0, math.min(dtMs, _since(_lastHeard ?? prev, fix)));

    // Explicit segment break (pause/resume/midnight) -> never add straight line across segments
    if (fix.segmentIndex != prev.segmentIndex) {
      _lastAccepted = _lastHeard = fix;
      return const GpsFilterResult(GpsFilterOutcome.accepted);
    }

    final distM =
        BikeCalc.haversineMeters(prev.lat, prev.lng, fix.lat, fix.lng);
    final dtSec = dtMs / 1000.0;
    final impliedSpeedMps = distM / dtSec;

    // No fix for a while and somewhere else now: a hole. A short hop after a
    // pause in fixes (a red light, a garage) is ordinary movement.
    if (dtMs > maxGapMs && distM > bridgeableGapM) {
      gapCount += 1;
      // The line goes on in a new part; the next fix belongs to it too.
      _lastAccepted = _lastHeard = fix.inPart(fix.segmentIndex + 1);
      // Nobody rides that fast: it was carried there, or a fix was wrong.
      final ridden = impliedSpeedMps <= maxPlausibleSpeedMps;
      if (ridden) {
        totalDistanceM += distM;
        movingMs += tickMs;
      }
      return GpsFilterResult(GpsFilterOutcome.gapStarted,
          isNewGap: true, addedMeters: ridden ? distM : 0);
    }

    // Reject impossible teleport jump
    if (impliedSpeedMps > maxPlausibleSpeedMps && distM > 80.0) {
      return const GpsFilterResult(GpsFilterOutcome.rejectedJump);
    }

    // Stationary drift filter: ignore tiny movement within noise floor when speed is near zero
    final minMoveM =
        math.max(stationaryNoiseFloorM, math.min(12.0, fix.accuracyM * 0.45));
    final speedKnownLow = fix.speedMps != null && fix.speedMps! < 0.7;
    if (distM < minMoveM && (speedKnownLow || impliedSpeedMps < 0.8)) {
      idleMs += tickMs;
      _lastHeard = fix;
      return const GpsFilterResult(GpsFilterOutcome.rejectedDrift);
    }

    totalDistanceM += distM;
    final moving = impliedSpeedMps >= 1.0 ||
        (fix.speedMps != null && fix.speedMps! >= 1.0);
    if (moving) {
      movingMs += tickMs;
    } else {
      idleMs += tickMs;
    }
    _lastAccepted = _lastHeard = fix;
    return GpsFilterResult(GpsFilterOutcome.accepted,
        addedMeters: distM, moving: moving);
  }

  /// A phone in a pocket or a bag is often a little less exact than wanted.
  /// While riding, with the satellites' own speed to prove it, such a fix is
  /// far better than a hole in the way.
  bool _movedAnyway(GpsSample? prev, GpsSample fix) =>
      prev != null &&
      fix.accuracyM <= 80 &&
      (fix.speedMps ?? 0) >= 2 &&
      _since(prev, fix) >= 5000 &&
      BikeCalc.haversineMeters(prev.lat, prev.lng, fix.lat, fix.lng) >=
          fix.accuracyM;
}

/// One recorded position of a trip.
class TripPoint {
  final double lat;
  final double lng;
  final double? speedMps;
  final double accuracyM;
  final int timeMs;
  final int segment;
  const TripPoint(this.lat, this.lng, this.speedMps, this.accuracyM,
      this.timeMs, this.segment);
}

/// Speeds of a trip in km/h, and how often it stood still.
class TripStats {
  final double? max;

  /// Lowest average over any half kilometre. The plain minimum would always
  /// be zero, because every trip starts from standing.
  final double? slowest;
  final int stops;

  /// Average speed on equal parts of the way, first to last.
  final List<double> profile;
  const TripStats(
      {this.max, this.slowest, this.stops = 0, this.profile = const []});

  Map<String, dynamic> toJson() => {
        'max_kmh': max,
        'slow_kmh': slowest,
        'stops': stops,
        'profile': profile,
      };

  static TripStats? fromJson(Object? j) => j is! Map
      ? null
      : TripStats(
          max: (j['max_kmh'] as num?)?.toDouble(),
          slowest: (j['slow_kmh'] as num?)?.toDouble(),
          stops: (j['stops'] as num?)?.toInt() ?? 0,
          profile: [
              for (final v in (j['profile'] as List?) ?? const [])
                (v as num).toDouble()
            ]);

  static const _window = 500.0;

  static TripStats of(List<TripPoint> points) {
    // Distance and riding time so far, at each position.
    final way = <double>[0], time = <double>[0];
    var stops = 0;
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i];
      if (a.segment != b.segment) continue;
      final m = BikeCalc.haversineMeters(a.lat, a.lng, b.lat, b.lng);
      final sec = (b.timeMs - a.timeMs) / 1000;
      if (sec <= 0) continue;
      final stood = m / sec < 0.8;
      if (stood && sec >= 15) stops++;
      way.add(way.last + m);
      time.add(time.last + (stood ? 0 : sec));
    }
    // One wild reading is not a top speed: the middle of three counts.
    double? top;
    final speeds = [
      for (final p in points)
        if (p.speedMps != null && p.accuracyM <= 25 && p.speedMps! <= 45)
          p.speedMps! * 3.6
    ];
    for (var i = 2; i < speeds.length; i++) {
      final three = [speeds[i - 2], speeds[i - 1], speeds[i]]..sort();
      top = math.max(top ?? 0, three[1]);
    }
    double? slow;
    for (var from = 0, to = 0; to < way.length; to++) {
      while (way[to] - way[from + (from < to ? 1 : 0)] >= _window) {
        from++;
      }
      final m = way[to] - way[from], sec = time[to] - time[from];
      if (m >= _window && sec > 0) {
        slow = math.min(slow ?? double.infinity, m / sec * 3.6);
      }
    }
    final profile = <double>[];
    if (way.last >= 1000) {
      final parts = (way.last / 250).floor().clamp(8, 48);
      var i = 0;
      for (var n = 1; n <= parts; n++) {
        final from = i;
        while (i < way.length - 1 && way[i] < way.last * n / parts) {
          i++;
        }
        final sec = time[i] - time[from];
        final v = sec <= 0 ? 0.0 : (way[i] - way[from]) / sec * 3.6;
        profile.add(double.parse(math.min(v, 160.0).toStringAsFixed(1)));
      }
    }
    return TripStats(max: top, slowest: slow, stops: stops, profile: profile);
  }
}
