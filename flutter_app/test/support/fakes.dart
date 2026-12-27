import 'dart:convert';
import 'dart:io';
import 'package:intl/intl.dart';
import 'package:my_bike/api_client.dart';
import 'package:my_bike/data/answer_cache.dart';
import 'package:my_bike/services/sync_engine.dart';

String ymd(int daysFromToday) => DateFormat('yyyy-MM-dd')
    .format(DateTime.now().add(Duration(days: daysFromToday)));

String isoAt(int daysFromToday, int hour, int minute) {
  final d = DateTime.now().add(Duration(days: daysFromToday));
  return DateTime(d.year, d.month, d.day, hour, minute)
      .toUtc()
      .toIso8601String();
}

/// Entirely fictional sample data. Records requests so tests can assert on
/// what the app asked the server for.
class FakeApi extends BikeApi {
  final List<String> requests = [];
  final List<String> writes = [];
  num latestOdoM = 24863400;

  /// Everyone with a link of their own, and whom to tell after a crash.
  final List<Map<String, dynamic>> people = [];
  Map<String, dynamic> help = {'people': [], 'key': null};
  static Map<String, dynamic> _person(
          String id, String name, int m, int cost, int balance) =>
      {
        'id': id,
        'name': name,
        'url': 'https://bike.example/ride#$id',
        'month_m': m,
        'month_cost_paise': cost,
        'month_petrol_paise': 20000,
        'balance_paise': balance,
      };
  void withPeople() => people.addAll([
        _person('p1', 'Ravi', 86200, 18400, 6600),
        _person('p2', 'Asha', 31000, 6500, -6500),
      ]);

  /// Phones that are signed in.
  final List<Map<String, dynamic>> devices = [];

  /// The ways that are ridden again and again, once a test wants them.
  bool usualWays = false;

  /// An answered report, once a test wants it.
  bool feedback = false;

  /// What /api/erase says about old records that wait.
  Map<String, dynamic>? eraseWaiting;

  /// Where the server says the bike stands.
  Map<String, dynamic>? parked;

  /// A day that was closed: seven kilometres are in no trip.
  void closeTheDay() {
    Map<String, dynamic> r(
            String id, String kind, int day, int odo, num meter, num trips,
            {num miss = 0, bool first = false}) =>
        {
          'id': id,
          'kind': kind,
          'date': ymd(day),
          'at': isoAt(day, kind == 'start' ? 8 : 20, 5),
          'odo_m': odo * 1000,
          'from_here': first,
          if (!first) 'meter_m': meter * 1000,
          if (!first) 'trips_m': trips * 1000,
          'missing_m': miss * 1000,
          'over_m': 0,
          'waiting_m': 0,
        };
    meterBook = [
      r('m1', 'start', -1, 45000, 0, 0, first: true),
      r('m2', 'close', -1, 45032, 32, 32),
      r('m3', 'start', 0, 45032, 0, 0),
      r('m4', 'close', 0, 45074, 42, 35, miss: 7),
    ];
    meter = {
      'used': true,
      'start': meterBook[2],
      'close': meterBook[3],
      'last': meterBook[3],
      'missing': meterBook[3],
    };
  }

  /// What the server knows of the meter, and the readings of the month.
  Map<String, dynamic>? meter;
  List<Map<String, dynamic>> meterBook = const [];
  List<Map<String, dynamic>> signs = const [], ask = const [];
  Map<String, dynamic>? openRide;

  /// A lent vehicle, as Home and as the live page of it get it.
  Map<String, dynamic>? share, lentNow, lentDone;
  bool hasBike = true;
  bool failGets = false;
  bool offline = false;
  final Map<String, Map<String, dynamic>> bodies = {};
  final Map<String, ApiResult> replies = {};

  /// Answers of the real server about made-up people (make-app-samples.mjs).
  static final Map<String, dynamic> business =
      jsonDecode(File('test/support/business.json').readAsStringSync())
          as Map<String, dynamic>;

  /// Which of the sample plans this person has: 'plan paid', 'plan trial',
  /// 'plan none', or nothing.
  String plan = '';

  Map<String, dynamic> _reply(String path, Map<String, dynamic> body) {
    if (path == '/api/rides/start') {
      return {
        'ok': true,
        'ride': {'id': 'srv_1', 'status': 'open'},
      };
    }
    if (path == '/api/routes/compute') {
      return {
        'ok': true,
        'routes': [
          {
            'distance_m': 14200,
            'duration_sec': 2280,
            'static_duration_sec': 1860,
            'description': 'Baner Road',
            'encoded_polyline': '_p~iF~ps|U_ulLnnqC',
            'badges': ['fastest'],
          },
          {
            'distance_m': 12900,
            'duration_sec': 2520,
            'static_duration_sec': 2460,
            'description': 'Pashan Road',
            'route_token': 'pashan',
            'encoded_polyline': '_p~iF~ps|U_ulLnnqC',
            'badges': ['shortest'],
          },
        ],
      };
    }
    if (path == '/api/shares') {
      share = {
        'id': 'share_1',
        'status': 'waiting',
        'rider_name':
            '${body['rider_name']}'.isEmpty ? null : body['rider_name'],
        'url': 'https://bike.example/ride#abc',
        'expires_at': isoAt(1, 14, 30),
      };
      return {'ok': true, 'share': share};
    }
    if (path == '/api/people') {
      people.add(_person('p${people.length + 1}', '${body['name']}', 0, 0, 0));
      return {'ok': true, 'person': people.last};
    }
    if (path.startsWith('/api/people/')) {
      final p = people.firstWhere((x) => x['id'] == path.split('/')[3]);
      if (writes.last == 'DELETE $path' && path.split('/').length == 4) {
        people.remove(p);
      }
      if (path.endsWith('/money')) {
        final n = (num.parse('${body['amount']}') * 100).round();
        p['balance_paise'] =
            (p['balance_paise'] as int) + (body['kind'] == 'gave' ? n : -n);
      }
      return {'ok': true, 'person': p, 'url': 'https://bike.example/ride#new'};
    }
    if (path == '/api/help') {
      help = {'people': body['people'], 'key': 'K' * 22};
      return {'ok': true, ...help};
    }
    if (path.endsWith('/cancel')) share = null;
    if (path.endsWith('/close') && openRide?['rider_name'] != null) {
      final ride = {
        ..._ride('srv_9', 'personal', '${body['start_place']}',
            '${body['place']}', 5400, 9, 0),
        'trip_no': 3,
        'rider_name': openRide!['rider_name'],
        'gap_m': 900,
      };
      openRide = share = lentNow = null;
      lentDone = ride;
      return {'ok': true, 'ride': ride};
    }
    if (path.endsWith('/close')) {
      return {
        'ok': true,
        'ride': {
          ..._ride(
              'srv_1',
              'personal',
              '${body['start_place']}',
              '${body['place']}',
              (body['gps_distance_m'] as num).toInt(),
              9,
              0),
          'trip_no': 3,
          'elapsed_sec': body['elapsed_sec'],
        },
      };
    }
    return {'ok': true};
  }

  List<Map<String, dynamic>> get todayTrips => [
        _ride('r1', 'rapido', 'Baner', 'Hinjawadi', 18400, 8, 40, no: 2),
        _ride('r2', 'personal', 'Home', 'Market', 24200, 7, 5),
      ];

  /// Empty by default: a route line needs the native map view.
  String tripPolyline = '';

  final Map<String, dynamic> bike = {
    'id': 'bike_1',
    'name': 'Shine 125',
    'reg_number': 'MH 00 XX 0000',
    'tank_capacity_ml': 10500,
    'distance_mode': 'both',
    'meter_working': 1,
    'default_fuel_price_paise': 10540,
    'expected_mileage_kmpl': 55,
  };

  /// More that is due, after the two that are always there.
  final List<Map<String, dynamic>> moreDue = [];
  static Map<String, dynamic> dueOf(int n) => {
        'id': 'm$n',
        'kind': n.isEven ? 'document' : 'service',
        'severity': n == 1 ? 'error' : 'warning',
        'title': n == 1
            ? 'Brake shoes and cable, front and rear'
            : 'Insurance policy $n',
        'subtitle': n == 1 ? '412 km late · 9 days late' : 'Expires in $n days',
        'bike_name': 'Shine 125',
        'section': n.isEven ? 'documents' : 'services',
        'ref_id': 'x$n',
        'life': .3,
      };

  List<Map<String, dynamic>> get alerts => [
        {
          'id': 'a1',
          'kind': 'service',
          'severity': 'warning',
          'title': 'Engine oil change',
          'subtitle': '137 km left · 6 days left',
          'km_left': 137,
          'days_left': 6,
          'bike_name': 'Shine 125',
          'section': 'services',
          'ref_id': 's1',
          'life': 0.07,
        },
        {
          'id': 'a2',
          'kind': 'document',
          'severity': 'info',
          'title': 'PUC certificate (PUC)',
          'subtitle': 'Expires in 21 days',
          'days_left': 21,
          'bike_name': 'Shine 125',
          'section': 'documents',
          'ref_id': 'dPUC',
          'life': 0.12,
        },
        ...moreDue,
      ];

  @override
  Future<void> init() async {}

  /// Stands for the live connection: call it to say something changed.
  void Function()? push;
  bool live = false;
  @override
  bool get isLive => live;
  @override
  void connect(void Function() onChange) => push = onChange;
  @override
  void disconnect() => push = null;
  @override
  Future<ApiResult?> kept(String cacheKey) async => null;
  int checks = 0;
  bool changed = true;
  @override
  Future<bool?> check() async {
    checks++;
    return failGets ? null : changed;
  }

  @override
  Future<ApiResult> get(String path, {String? cacheKey}) async {
    requests.add(path);
    if (failGets) {
      isOffline = true;
      return ApiResult(0, false, {'offline': true, 'error': 'Offline'});
    }
    isOffline = false;
    lastSyncAt = DateTime.now();
    return ApiResult(200, true, _body(path));
  }

  final uploads = <String>[];
  @override
  Future<ApiResult> upload(File file, String category,
      {String? bikeId, String? uploadId}) async {
    if (offline) {
      return ApiResult(0, false, {'offline': true, 'error': 'Offline'});
    }
    uploads.add('$category/$uploadId');
    return replies['/api/media/upload'] ??
        ApiResult(201, true, {'ok': true, 'key': '$category/$uploadId.jpg'});
  }

  /// The ids each change was sent under.
  final keys = <String?>[];
  @override
  Future<ApiResult> send(String method, String path,
      {Map<String, dynamic>? body,
      String? idemKey,
      Duration timeout = const Duration(seconds: 25)}) async {
    writes.add('$method $path');
    keys.add(idemKey);
    bodies[path] = body ?? const {};
    if (offline) {
      return ApiResult(0, false, {'offline': true, 'error': 'Offline'});
    }
    return replies[path] ?? ApiResult(200, true, _reply(path, body ?? {}));
  }

  /// With which proof each change was sent.
  final proofs = <String>[];
  @override
  Future<ApiResult> sendWithExtraHeaders(String method, String path,
      {Map<String, dynamic>? body,
      required Map<String, String> extraHeaders,
      String? idemKey}) async {
    proofs.add('$method $path ${extraHeaders['X-Step-Up-Token']}');
    bodies[path] = body ?? const {};
    return replies[path] ?? ApiResult(200, true, const {'ok': true});
  }

  Map<String, dynamic> _body(String path) {
    if (path == '/api/plan') return business[plan] ?? const {'ok': true};
    if (path.startsWith('/api/admin/') ||
        path.startsWith('/api/integrations')) {
      final p = path.split('?').first;
      return (business[p.startsWith('/api/admin/users/')
              ? '/api/admin/person'
              : p] as Map<String, dynamic>?) ??
          const {'ok': false};
    }
    if (path.startsWith('/api/search')) {
      final q = Uri.parse(path).queryParameters['q']!.toLowerCase();
      return {
        'results': [
          for (final r in [
            {
              'kind': 'maintenance',
              'id': 'b1',
              'date': ymd(-12),
              'title': 'Sample Auto Garage',
              'detail': 'Engine oil, Oil filter',
              'amount_paise': 84000,
            },
            {
              'kind': 'ride',
              'id': 'r1',
              'date': ymd(0),
              'trip_no': 2,
              'title': 'Baner → Hinjawadi',
              'distance_m': 18400,
            },
          ])
            if ('${r['title']} ${r['detail']}'.toLowerCase().contains(q)) r
        ],
      };
    }
    if (path.startsWith('/api/trips/months')) {
      return {
        'months': [
          for (final (i, km) in [74, 612, 540].indexed)
            {
              'month': DateFormat('yyyy-MM').format(
                  DateTime(DateTime.now().year, DateTime.now().month - i)),
              'trips': 3 + i * 20,
              'days': 2 + i * 9,
              'distance_m': km * 1000,
              'fuel_cost_paise': km * 190,
            },
        ],
      };
    }
    if (path.startsWith('/api/habits')) {
      return {
        'places': [
          {
            'label': 'Hinjawadi',
            'kind': 'work',
            'lat': 18.59,
            'lng': 73.74,
            'trips': 41,
            'usual_now': true,
            'usual_minute': 9 * 60 + 5,
            'usual_sec': 1920,
            'quickest_sec': 1560,
            'slowest_sec': 2820,
          },
          {
            'label': 'Swargate',
            'lat': 18.5,
            'lng': 73.86,
            'trips': 9,
            'usual_sec': 900,
          },
        ],
      };
    }
    if (path.contains('near=restaurant')) {
      return {
        'places': [
          {
            'label': 'Hotel Shreyas',
            'address': 'Baner Road',
            'lat': 18.506,
            'lng': 73.8,
            'open_now': true,
            'rating': 4.3,
            'phone': '020 1234 5678',
          },
          {
            'label': 'Vaishali',
            'address': 'FC Road',
            'lat': 18.49,
            'lng': 73.81,
            'open_now': false,
          },
        ],
      };
    }
    if (path.startsWith('/api/meter?')) {
      return {'ok': true, 'readings': meterBook};
    }
    if (path.startsWith('/api/journeys?')) {
      return {
        'list': [
          {
            'kind': 'journey',
            'id': 'jrn_1',
            'client_id': 'j1',
            'mode': 'auto',
            'business_date': ymd(0),
            'start_at': '2026-12-23T04:45:00.000Z',
            'end_at': '2026-12-23T05:10:00.000Z',
            'start_place': 'Baner',
            'end_place': 'Shivajinagar',
            'distance_m': 6200,
            'fare_paise': 8000,
          },
          {
            'kind': 'ride',
            'id': 'ride_1',
            'bike_id': 'bike_1',
            'bike_name': 'Shine 125',
            'mode': 'bike',
            'business_date': ymd(0),
            'start_at': '2026-12-23T03:10:00.000Z',
            'end_at': '2026-12-23T03:50:00.000Z',
            'start_place': 'Home',
            'end_place': 'Baner',
            'distance_m': 9100,
            'est_fuel_cost_paise': 1700,
          },
          {
            'kind': 'journey',
            'id': 'jrn_2',
            'mode': 'bus',
            'business_date': ymd(-1),
            'start_at': '2026-12-22T13:00:00.000Z',
            'end_at': '2026-12-22T13:40:00.000Z',
            'distance_m': 11000,
            'fare_paise': 2000,
            'note': 'With Ravi',
          },
        ],
        'totals': {
          'auto': {'n': 1, 'distance_m': 6200, 'paid_paise': 8000},
          'bus': {'n': 1, 'distance_m': 11000, 'paid_paise': 2000},
          'bike': {'n': 1, 'distance_m': 9100, 'paid_paise': 1700},
        },
        'keep_days': 60,
      };
    }
    if (path.startsWith('/api/places/suggest')) {
      return {
        'places': path.contains('q=zz')
            ? []
            : [
                {
                  'place_id': 'g1',
                  'label': 'Thane Railway Station',
                  'address': 'Thane West',
                  'distance_m': 6200,
                  'sort': 'station',
                },
                {'place_id': 'g2', 'label': 'Thane West', 'sort': 'area'},
              ],
      };
    }
    if (path.startsWith('/api/places/pick')) {
      return {
        'place': {'place_id': 'g1', 'lat': 18.56, 'lng': 73.78},
      };
    }
    if (path.startsWith('/api/places')) {
      return {
        'places': path.contains('search')
            ? [
                {
                  'label': 'Sample Fuels',
                  'address': 'Main Road, Baner',
                  'lat': 18.56,
                  'lng': 73.78,
                  'distance_m': 800,
                },
              ]
            : [
                {'label': 'Home', 'kind': 'home', 'lat': 18.5, 'lng': 73.8},
              ],
      };
    }
    if (path.startsWith('/api/transactions')) {
      return {
        'totals': {
          'fuel_paise': 189700,
          'maint_paise': 84000,
          'other_paise': 10000,
          'spent_paise': 283700,
          'income_paise': 145000,
        },
        'entries': [
          {
            'id': 'i1',
            'kind': 'income',
            'direction': 'in',
            'date': ymd(0),
            'title': 'Rapido',
            'amount_paise': 61400,
            'note': 'Evening rides',
          },
          {
            'id': 'f0',
            'kind': 'fuel',
            'direction': 'out',
            'date': ymd(-1),
            'title': 'City Fuel Station',
            'qty_ml': 5200,
            'rate_paise': 10540,
            'amount_paise': 54808,
            'photos': ['receipt/a.jpg'],
          },
          {
            'id': 'e1',
            'kind': 'expense',
            'direction': 'out',
            'date': ymd(-1),
            'title': 'parking',
            'amount_paise': 2000,
          },
          {
            'id': 'b1',
            'kind': 'maintenance',
            'direction': 'out',
            'date': ymd(-12),
            'title': 'Sample Auto Garage',
            'amount_paise': 84000,
            'labour_paise': 24000,
            'items': [
              {
                'name': 'Engine oil',
                'qty': 1,
                'unit_rate_paise': 42000,
                'total_paise': 42000
              },
              {
                'name': 'Oil filter',
                'qty': 2,
                'unit_rate_paise': 9000,
                'total_paise': 18000
              },
            ],
          },
        ],
      };
    }
    if (path == '/api/rides/srv_9' && lentDone != null) {
      return {'ok': true, 'ride': lentDone};
    }
    if (path == '/api/help') return {'ok': true, ...help};
    if (path.startsWith('/api/rides/usual')) {
      return {
        'ok': true,
        'routes': [
          if (usualWays) ...[
            {
              'ride_id': 'w1',
              'from': 'Shivajinagar',
              'from_kind': null,
              'to': 'Baner',
              'to_kind': 'home',
              'distance_m': 9200,
              'trips': 3,
              'last': true,
              'track_polyline': 'ocbpBo`vaMgE~{BwQfpA_Xn}@_q@~WwQfw@wj@~W_Xnd@'
            },
            {
              'ride_id': 'w2',
              'from': 'Baner',
              'from_kind': 'home',
              'to': 'Hinjawadi',
              'to_kind': 'work',
              'distance_m': 12400,
              'trips': 24,
              'last': false,
              'track_polyline':
                  '__hpB_diaMwQfEwQvj@cB~p@ka@~W_q@vQwQfw@wj@~WgE~p@'
            },
            {
              'ride_id': 'w3',
              'from': 'Hinjawadi',
              'from_kind': 'work',
              'to': 'Baner',
              'to_kind': 'home',
              'distance_m': 12700,
              'trips': 22,
              'last': false,
              'track_polyline':
                  'w`npB_q`aMfE_q@vj@_XvQgw@~p@wQja@_XbB_q@vQwj@vQgE'
            },
            {
              'ride_id': 'w4',
              'from': 'Baner',
              'from_kind': 'home',
              'to': 'Aundh',
              'to_kind': null,
              'distance_m': 4300,
              'trips': 6,
              'last': false,
              'track_polyline': '__hpB_diaMnKwj@_X_q@fEwcA'
            },
          ]
        ]
      };
    }
    if (path == '/api/backup/export') {
      return {
        'ok': true,
        'version': 2,
        'data': {'bikes': const [], 'media_files': const []}
      };
    }
    if (path == '/api/feedback') {
      return {
        'ok': true,
        'reports': [
          if (feedback)
            {
              'id': 'rep_1',
              'kind': 'idea',
              'text': 'A darker map for the night would be nice.',
              'photos': const [],
              'created_at': '2026-12-20T09:00:00.000Z',
              'answer': 'Good idea. It comes with one of the next versions.',
              'answered_at': '2026-12-21T09:00:00.000Z',
              'read_at': null,
            }
        ]
      };
    }
    if (path == '/api/erase') {
      return {
        'ok': true,
        'days': 7,
        'paying': false,
        'riding': false,
        'can_close': true,
        'waiting': eraseWaiting,
        'counts': {
          'trips': eraseWaiting == null ? 212 : 0,
          'petrol': eraseWaiting == null ? 31 : 0,
          'bills': eraseWaiting == null ? 9 : 0,
          'expenses': eraseWaiting == null ? 24 : 0,
          'income': eraseWaiting == null ? 48 : 0,
          'services': eraseWaiting == null ? 4 : 0,
          'journeys': eraseWaiting == null ? 17 : 0,
          'documents': 3,
          'photos': eraseWaiting == null ? 41 : 3,
          'vehicles': 1,
          'people': 2,
        }
      };
    }
    if (path == '/api/auth/devices') return {'ok': true, 'devices': devices};
    if (path.startsWith('/api/people?')) {
      return {
        'ok': true,
        'me': {'month_m': 214000, 'month_cost_paise': 45200},
        'people': people,
      };
    }
    if (path.startsWith('/api/people/')) {
      return {
        'ok': true,
        'person': people.firstWhere((x) => x['id'] == path.split('/')[3]),
        'entries': [
          {
            'id': 't1',
            'kind': 'trip',
            'business_date': isoAt(0, 9, 0).substring(0, 10),
            'distance_m': 12400,
            'amount_paise': 2640
          },
          {
            'id': 'f1',
            'kind': 'petrol',
            'business_date': isoAt(-1, 9, 0).substring(0, 10),
            'amount_paise': 20000
          },
          {
            'id': 'm1',
            'kind': 'gave',
            'business_date': isoAt(-3, 9, 0).substring(0, 10),
            'amount_paise': 5000,
            'note': 'cash'
          },
        ],
      };
    }
    if (path.startsWith('/api/shares/live')) {
      return lentNow ?? {'ok': true, 'share': null};
    }
    if (path.startsWith('/api/dashboard')) {
      if (!hasBike) {
        return {'ok': true, 'bikes': [], 'selected_bike': null, 'alerts': []};
      }
      return {
        'ok': true,
        'bikes': [bike],
        'selected_bike': bike,
        'latest_reading': {'reading_at': isoAt(0, 9, 12)},
        'latest_odo_m': latestOdoM,
        'open_ride': openRide,
        'share': share,
        'today': indiaToday(),
        'today_trips': todayTrips,
        'last_trip': todayTrips.first,
        'parked': parked,
        if (meter != null) 'meter': meter,
        if (meter != null) 'current_odo_m': 45035000,
        'signs': signs,
        'ask': ask,
        'today_income_paise': 61400,
        'lifetime': {
          'since': ymd(-90),
          'fuel_paise': 912400,
          'fuel_ml': 86500,
          'maint_paise': 340000,
          'other_paise': 46000,
          'spent_paise': 1298400,
          'income_paise': 1480000,
          'balance_paise': 181600,
          'distance_m': 4712000,
          'trips': 212,
        },
        'today_completed_m': 42600,
        'today_est_fuel_paise': 8160,
        'today_net_earnings_paise': 61400,
        'month_summary': {
          'fuel_paise': 189700,
          'fuel_ml': 18000,
          'maint_paise': 84000,
          'other_paise': 10000,
          'income_paise': 145000,
        },
        'fuel_analytics': {
          'active_mileage_kmpl': 55.2,
          'active_fuel_price_paise': 10540,
          'estimated_fuel_percent': 64,
          'estimated_fuel_ml': 6700,
        },
        'bike_alerts': alerts,
        'alerts': alerts,
        'alert_count': alerts.length,
        'ai': {'claude_configured': false},
      };
    }
    if (path.startsWith('/api/history')) {
      return {
        'days': [
          {'date': ymd(0), 'trips': 2, 'distance_m': 42600},
          {'date': ymd(-1), 'trips': 1, 'distance_m': 31800},
        ],
        'totals': {
          'trips': 3,
          'days': 2,
          'distance_m': 74400,
          'fuel_cost_paise': 14136,
        },
        'groups': [
          {
            'date': ymd(0),
            'trips': 2,
            'total_distance_m': 42600,
            'items': [
              ...todayTrips,
            ],
          },
          {
            'date': ymd(-1),
            'trips': 1,
            'total_distance_m': 31800,
            'items': [
              _ride('r3', 'other_work', 'Kothrud', 'Wakad', 31800, 10, 15),
              {
                'kind': 'fuel',
                'id': 'f1',
                'qty_ml': 5200,
                'amount_paise': 54808,
                'pump_name': 'City Fuel Station',
                'odo_m': 24790000,
              },
              {
                'kind': 'expense',
                'id': 'e1',
                'category': 'parking',
                'amount_paise': 2000,
              },
            ],
          },
        ],
      };
    }
    if (path.startsWith('/api/fuel')) {
      return {
        'fuel_logs': [
          for (final (i, q) in [5200, 6100, 4800, 7000].indexed)
            {
              'id': 'f$i',
              'business_date': ymd(-1 - i * 7),
              'qty_ml': q,
              'rate_paise': 10540,
              'amount_paise': (q * 10540 / 1000).round(),
              'odo_m': 24790000 - i * 310000,
              'is_full_tank': i.isEven ? 1 : 0,
              'pump_name': 'City Fuel Station',
            },
        ],
      };
    }
    if (path.startsWith('/api/maintenance')) {
      return {
        'bills': [
          {
            'vendor_name': 'Sample Auto Garage',
            'business_date': ymd(-12),
            'total_paise': 84000,
            'items': [
              {'item_name': 'Engine oil'},
              {'item_name': 'Oil filter'},
            ],
          },
        ],
      };
    }
    if (path.startsWith('/api/reports')) {
      final month = DateFormat('yyyy-MM').format(DateTime.now());
      return {
        'from': '$month-01',
        'to': '$month-28',
        'work': {
          'received_paise': 1188000,
          'costs_paise': 4000,
          'petrol_paise': 116100,
          'wear_paise': 43800,
          'real_paise': 1024100,
          'per_km_paise': 1684,
          'per_hour_paise': 14600,
          'slots': [
            {'slot': 'morning', 'trips': 9, 'per_hour_paise': 12800},
            {'slot': 'afternoon', 'trips': 2, 'per_hour_paise': null},
            {'slot': 'evening', 'trips': 14, 'per_hour_paise': 18900},
          ],
          'best_slot': 'evening',
          'days_without_trip': 2,
        },
        'summary': {
          'total_distance_m': 912400,
          'personal_distance_m': 304100,
          'work_distance_m': 608300,
          'total_rides': 38,
          'gross_receipts_paise': 1284000,
          'deductions_paise': 96000,
          'est_fuel_used_paise': 174200,
          'net_earnings_paise': 1013800,
          'earn_per_work_km_paise': 1667,
          'earn_per_paid_km_paise': 2110,
          'earn_per_work_hour_paise': 19800,
          'total_fuel_paise': 189700,
          'total_fuel_ml': 18000,
          'total_maint_paise': 84000,
          'total_ride_exp_paise': 6000,
          'total_spend_paise': 279700,
          'other_income_paise': 145000,
          'total_income_paise': 1333000,
        },
        'daily': [
          for (final (i, km) in [184, 236, 291, 201].indexed)
            {
              'date': '$month-${(i * 7 + 3).toString().padLeft(2, '0')}',
              'distance_m': km * 1000,
            },
        ],
      };
    }
    if (path.startsWith('/api/documents')) {
      return {
        'documents': [
          for (final (t, n, label, st, days) in [
            ('RC', 'Registration', 'Valid', 'ok', null),
            ('INSURANCE', 'Insurance policy', '142 days left', 'ok', 142),
            ('PUC', 'PUC certificate', '21 days left', 'soon', 21),
          ])
            {
              'id': 'd$t',
              'title': n,
              'doc_type': t,
              'doc_number': 'SAMPLE00001234',
              'is_current': 1,
              'computed': {'label': label, 'status': st, 'days_left': days},
            },
        ],
      };
    }
    if (path.startsWith('/api/services')) {
      return {
        'services': [
          {
            'id': 's1',
            'title': 'Engine oil change',
            'status': 'active',
            'interval_km': 3000,
            'interval_days': 90,
            'computed': {
              'label': '137 km left · 6 days left',
              'status': 'due',
              'km_left': 137,
              'days_left': 6,
            },
          },
          {
            'id': 's2',
            'title': 'Chain clean & lube',
            'status': 'active',
            'interval_km': 600,
            'computed': {
              'label': '420 km left',
              'status': 'ok',
              'km_left': 420
            },
          },
        ],
      };
    }
    if (path.startsWith('/api/items')) {
      return {
        'items': [
          {'name': 'Engine oil', 'last_rate_paise': 42000},
          {'name': 'Oil filter', 'last_rate_paise': 9000},
        ],
      };
    }
    if (path.startsWith('/api/vendors')) {
      return {
        'vendors': [
          {'name': 'Sample Auto Garage', 'type': 'garage'},
          {'name': 'City Fuel Station', 'type': 'pump'},
        ],
      };
    }
    if (path.startsWith('/api/ai/status')) {
      return {
        'enabled': true,
        'claude_configured': false,
        'used_this_month': 42,
        'monthly_limit': 500,
        'model_id': 'sample-model',
        'available_models': [
          {'id': 'sample-model', 'label': 'Claude (Balanced)'},
        ],
      };
    }
    if (path.startsWith('/api/integrations')) {
      return {
        'master_key_configured': true,
        'integrations': [
          {
            'id': 'anthropic',
            'label': 'Anthropic Claude API',
            'status': 'not_configured',
            'configured': false,
          },
          for (final (id, label, ok) in [
            ('google_routes', 'Google Routes API', true),
            ('google_places', 'Google Places API', true),
            ('google_geocoding', 'Google Geocoding API', false),
          ])
            {
              'id': id,
              'label': label,
              'status': ok ? 'connected' : 'not_configured',
              'configured': ok,
              'enabled': true,
              'last_tested_at': DateTime.now().toIso8601String(),
              'masked_key': ok ? 'AIza••••••1234' : null,
            },
        ],
      };
    }
    if (path.startsWith('/api/rides/')) {
      return {
        'ride': {
          ..._ride('r1', 'rapido', 'Baner', 'Hinjawadi', 18400, 8, 40,
              no: path.endsWith('srv_1') ? 3 : 2),
          'business_date': ymd(0),
          'elapsed_sec': 2820,
          'moving_sec': 2460,
          'gps_distance_m': 18400,
          'est_fuel_ml': 333,
          'est_fuel_cost_paise': 3510,
          'net_earnings_paise': 21400,
          'fuel_price_used_paise': 10540,
          'track_polyline': tripPolyline,
          'idle_sec': 360,
          'stats': {
            'max_kmh': 61.3,
            'slow_kmh': 9.4,
            'stops': 4,
            'profile': [
              for (var i = 0; i < 40; i++) 18 + 14 * ((i * 7) % 5) / 2
            ],
          },
          'usual': {
            'trips': 12,
            'elapsed_sec': 2100,
            'moving_sec': 1920,
            'idle_sec': 120,
            'distance_m': 18100,
          },
        },
        'jobs': [
          {
            'platform': 'rapido',
            'paid_m': 16200,
            'pickup_m': 2200,
            'net_receipts_paise': 24910,
            'net_earnings_paise': 21400,
          },
        ],
      };
    }
    return {'ok': true};
  }

  Map<String, dynamic> _ride(String id, String purpose, String a, String b,
          int m, int hour, int minute,
          {int no = 1}) =>
      {
        'kind': 'ride',
        'id': id,
        'ride_purpose': purpose,
        'start_place': a,
        'end_place': b,
        'distance_m': m,
        'distance_source': 'gps',
        'status': 'closed',
        'trip_no': no,
        'est_fuel_cost_paise': (m * 0.19).round(),
        'est_fuel_ml': (m / 55.2).round(),
        'end_at': isoAt(0, hour, minute + 40),
        'start_at': isoAt(0, hour, minute),
        'business_date': ymd(0),
      };
}

/// The real queue on a database in memory; says what is still waiting in it.
class FakeSync extends SyncEngine {
  FakeSync(super.api);
  int flushes = 0;

  @override
  Future<void> flush({bool force = false, bool early = false}) {
    flushes++;
    return super.flush(force: force, early: early);
  }
}
