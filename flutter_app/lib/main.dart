import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api_client.dart';
import 'screens/modals.dart';
import 'screens/pin_screen.dart';
import 'services/export_service.dart';
import 'services/notification_service.dart';
import 'services/ocr_service.dart';
import 'theme.dart';
import 'utils.dart';
import 'widgets/fuel_arc_gauge.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.init();
  runApp(const MyBikeNativeApp());
}

class MyBikeNativeApp extends StatefulWidget {
  const MyBikeNativeApp({super.key});
  @override
  State<MyBikeNativeApp> createState() => _MyBikeNativeAppState();
}

class _MyBikeNativeAppState extends State<MyBikeNativeApp> {
  final BikeApi _api = BikeApi();
  ThemeMode _themeMode = ThemeMode.system;
  bool _booted = false;
  bool _pinSet = false;
  bool _authed = false;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    await _api.init();
    final prefs = await SharedPreferences.getInstance();
    final t = prefs.getString('mb_theme') ?? 'system';
    _themeMode = t == 'dark' ? ThemeMode.dark : (t == 'light' ? ThemeMode.light : ThemeMode.system);
    final res = await _api.get('/api/auth/status');
    setState(() {
      _booted = true;
      _pinSet = res.data['pin_set'] == true;
      _authed = res.data['authenticated'] == true;
    });
  }

  Future<void> _setTheme(ThemeMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('mb_theme', mode == ThemeMode.dark ? 'dark' : (mode == ThemeMode.light ? 'light' : 'system'));
    setState(() => _themeMode = mode);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'My Bike',
      debugShowCheckedModeBanner: false,
      theme: BikeTheme.light(),
      darkTheme: BikeTheme.dark(),
      themeMode: _themeMode,
      home: !_booted
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : !_authed
              ? PinUnlockScreen(
                  api: _api,
                  pinSet: _pinSet,
                  onUnlocked: () => setState(() {
                    _pinSet = true;
                    _authed = true;
                  }),
                )
              : HomeShell(
                  api: _api,
                  themeMode: _themeMode,
                  onThemeChanged: _setTheme,
                  onLogout: () async {
                    await _api.send('POST', '/api/auth/logout');
                    await _api.clearSession();
                    setState(() => _authed = false);
                  },
                ),
    );
  }
}

class HomeShell extends StatefulWidget {
  final BikeApi api;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  final VoidCallback onLogout;

  const HomeShell({
    super.key,
    required this.api,
    required this.themeMode,
    required this.onThemeChanged,
    required this.onLogout,
  });

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0; // 0 Today, 1 Trips, 2 Care, 3 Reports, 4 Garage
  int _careSub = 0; // 0 Fuel, 1 Maintenance
  String? _bikeId;
  Map<String, dynamic>? _dash;
  List _history = [];
  Map<String, dynamic>? _fuel;
  List _bills = [];
  List _docs = [];
  List _services = [];
  List _items = [];
  List _vendors = [];
  Map<String, dynamic>? _report;
  String _reportPeriod = 'monthly';
  bool _loading = true;
  bool _fromCache = false;
  final Set<String> _revealedDocs = {};

  @override
  void initState() {
    super.initState();
    _initLoad();
  }

  Future<void> _initLoad() async {
    final prefs = await SharedPreferences.getInstance();
    _bikeId = prefs.getString('mb_selected_bike');
    await _refreshAll();
  }

  Future<void> _refreshAll() async {
    setState(() => _loading = true);
    final bq = _bikeId != null ? '?bike_id=${Uri.encodeComponent(_bikeId!)}' : '';
    final dRes = await widget.api.get('/api/dashboard$bq', cacheKey: 'dashboard');
    if (dRes.ok) {
      _dash = dRes.data;
      _fromCache = dRes.fromCache;
      final sel = _dash?['selected_bike'] as Map?;
      if (sel != null) {
        _bikeId = sel['id']?.toString();
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('mb_selected_bike', _bikeId!);
      }
      final alerts = (_dash?['alerts'] as List?) ?? [];
      await NotificationService.syncAlertSummary(alerts);
    }

    if (_bikeId != null) {
      final q = '?bike_id=${Uri.encodeComponent(_bikeId!)}';
      if (_tab == 1) {
        final r = await widget.api.get('/api/history$q&month=${Fmt.thisMonth()}', cacheKey: 'history');
        if (r.ok) _history = (r.data['groups'] as List?) ?? [];
      } else if (_tab == 2) {
        final f = await widget.api.get('/api/fuel$q', cacheKey: 'fuel');
        final m = await widget.api.get('/api/maintenance$q', cacheKey: 'maint');
        if (f.ok) _fuel = f.data;
        if (m.ok) _bills = (m.data['bills'] as List?) ?? [];
      } else if (_tab == 3) {
        final r = await widget.api.get(
          '/api/reports$q&period=$_reportPeriod&month=${Fmt.thisMonth()}&date=${Fmt.todayYmd()}',
          cacheKey: 'report',
        );
        if (r.ok) _report = r.data;
      } else if (_tab == 4) {
        final d = await widget.api.get('/api/documents$q', cacheKey: 'docs');
        final s = await widget.api.get('/api/services$q', cacheKey: 'svcs');
        final i = await widget.api.get('/api/items', cacheKey: 'items');
        final v = await widget.api.get('/api/vendors', cacheKey: 'vendors');
        if (d.ok) _docs = (d.data['documents'] as List?) ?? [];
        if (s.ok) _services = (s.data['services'] as List?) ?? [];
        if (i.ok) _items = (i.data['items'] as List?) ?? [];
        if (v.ok) _vendors = (v.data['vendors'] as List?) ?? [];
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  Map<String, dynamic>? get _selectedBike => _dash?['selected_bike'] as Map<String, dynamic>?;
  num get _latestOdoM => (_dash?['latest_odo_m'] as num?) ?? 0;
  Map<String, dynamic>? get _openRide => _dash?['open_ride'] as Map<String, dynamic>?;

  void _handleVoiceParsed(Map<String, dynamic> p) {
    final bike = _selectedBike;
    if (bike == null) return;
    final intent = p['intent']?.toString() ?? 'note';
    if (intent == 'refuel') {
      openFuelSheet(context, widget.api, bike: bike, latestOdoM: _latestOdoM, prefill: p, onSaved: _refreshAll);
    } else if (intent == 'maintenance') {
      openMaintSheet(context, widget.api, bike: bike, latestOdoM: _latestOdoM, onSaved: _refreshAll);
    } else if (intent == 'ride_close' && _openRide != null) {
      openRideSheet(context, widget.api, bike: bike, latestOdoM: _latestOdoM, openRide: _openRide, isClose: true, prefill: p, onSaved: _refreshAll);
    } else {
      openRideSheet(context, widget.api, bike: bike, latestOdoM: _latestOdoM, isClose: false, prefill: p, onSaved: _refreshAll);
    }
  }

  Future<void> _openAddDoc({Map<String, dynamic>? renewFrom}) async {
    final bike = _selectedBike;
    if (bike == null) return;
    final typeCtrl = ValueNotifier<String>(renewFrom?['doc_type']?.toString() ?? 'PUC');
    final titleCtrl = TextEditingController(text: renewFrom?['title']?.toString() ?? '');
    final numCtrl = TextEditingController(text: renewFrom?['doc_number']?.toString() ?? '');
    final expCtrl = TextEditingController();
    final costCtrl = TextEditingController(text: '0');
    String? fileKey;
    String? scanMsg;
    bool busy = false;
    final picker = ImagePicker();

    await showBikeSheet(
      context,
      renewFrom != null ? 'Renew Document' : 'Add Government Document',
      StatefulBuilder(builder: (ctx, setS) {
        Future<void> scanDoc() async {
          final x = await picker.pickImage(source: ImageSource.camera, maxWidth: 1400, imageQuality: 80);
          if (x == null) return;
          final f = File(x.path);
          setS(() => scanMsg = 'Uploading & scanning expiry date...');
          try {
            fileKey = await widget.api.uploadFile(f, 'doc', bikeId: bike['id']?.toString());
          } catch (_) {}
          final res = await OcrService.scanDocument(f, widget.api);
          if (res.docType != null) typeCtrl.value = res.docType!;
          if (res.title != null) titleCtrl.text = res.title!;
          if (res.docNumber != null) numCtrl.text = res.docNumber!;
          if (res.expiryDate != null) expCtrl.text = res.expiryDate!;
          if (res.amount != null) costCtrl.text = res.amount!.toString();
          if (!ctx.mounted) return;
          setS(() => scanMsg = res.message);
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OutlinedButton.icon(onPressed: scanDoc, icon: const Icon(Icons.document_scanner_rounded), label: const Text('Scan Document (Auto Expiry)')),
            if (scanMsg != null) ...[
              const SizedBox(height: 8),
              Text(scanMsg!, style: const TextStyle(fontSize: 12, color: BikeColors.primary, fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: 10),
            ValueListenableBuilder<String>(
              valueListenable: typeCtrl,
              builder: (_, val, __) => DropdownButtonFormField<String>(
                value: ['RC', 'PUC', 'INSURANCE', 'LICENSE', 'INVOICE', 'WARRANTY', 'OTHER'].contains(val) ? val : 'OTHER',
                decoration: const InputDecoration(labelText: 'Document Type'),
                items: const ['RC', 'PUC', 'INSURANCE', 'LICENSE', 'INVOICE', 'WARRANTY', 'OTHER']
                    .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                    .toList(),
                onChanged: (v) => typeCtrl.value = v ?? 'OTHER',
              ),
            ),
            const SizedBox(height: 10),
            TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Title * (e.g. PUC Certificate)')),
            const SizedBox(height: 10),
            TextField(controller: numCtrl, decoration: const InputDecoration(labelText: 'Document No. (masked by default)')),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: expCtrl,
                  readOnly: true,
                  decoration: const InputDecoration(labelText: 'Expiry Date'),
                  onTap: () async {
                    final d = await showDatePicker(context: ctx, initialDate: DateTime.now().add(const Duration(days: 180)), firstDate: DateTime(2020), lastDate: DateTime(2045));
                    if (d != null) expCtrl.text = d.toIso8601String().substring(0, 10);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: costCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Cost (₹)'))),
            ]),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      setS(() => busy = true);
                      final r = await widget.api.send('POST', '/api/documents', body: {
                        'bike_id': bike['id'],
                        'doc_type': typeCtrl.value,
                        'title': titleCtrl.text.trim().isEmpty ? typeCtrl.value : titleCtrl.text.trim(),
                        'doc_number': numCtrl.text.trim(),
                        'expiry_date': expCtrl.text.trim().isEmpty ? null : expCtrl.text.trim(),
                        'cost': costCtrl.text.trim(),
                        'file_key': fileKey,
                        'renew_from_id': renewFrom?['id'],
                      });
                      if (!ctx.mounted) return;
                      if (r.ok) {
                        Navigator.pop(ctx);
                        _refreshAll();
                        showSnack(context, 'Document saved!');
                      } else {
                        setS(() => busy = false);
                        showSnack(ctx, r.error, error: true);
                      }
                    },
              child: Text(busy ? 'Saving...' : 'Save Document'),
            ),
          ],
        );
      }),
    );
  }

  Future<void> _openAddService() async {
    final bike = _selectedBike;
    if (bike == null) return;
    final titleCtrl = TextEditingController();
    final dateCtrl = TextEditingController();
    final kmCtrl = TextEditingController();
    final intDaysCtrl = TextEditingController();
    final intKmCtrl = TextEditingController();
    bool busy = false;

    await showBikeSheet(
      context,
      'Add Service Reminder',
      StatefulBuilder(builder: (ctx, setS) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Service Title * (e.g. 1st Service)')),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: dateCtrl,
                  readOnly: true,
                  decoration: const InputDecoration(labelText: 'Due Date'),
                  onTap: () async {
                    final d = await showDatePicker(context: ctx, initialDate: DateTime.now().add(const Duration(days: 30)), firstDate: DateTime.now(), lastDate: DateTime(2035));
                    if (d != null) dateCtrl.text = d.toIso8601String().substring(0, 10);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: kmCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Due Odo (km)'))),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: TextField(controller: intDaysCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Repeat Days'))),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: intKmCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Repeat km'))),
            ]),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (titleCtrl.text.trim().isEmpty) return;
                      setS(() => busy = true);
                      final r = await widget.api.send('POST', '/api/services', body: {
                        'bike_id': bike['id'],
                        'title': titleCtrl.text.trim(),
                        'due_date': dateCtrl.text.trim().isEmpty ? null : dateCtrl.text.trim(),
                        'due_odo_km': kmCtrl.text.trim().isEmpty ? null : kmCtrl.text.trim(),
                        'interval_days': intDaysCtrl.text.trim().isEmpty ? null : intDaysCtrl.text.trim(),
                        'interval_km': intKmCtrl.text.trim().isEmpty ? null : intKmCtrl.text.trim(),
                      });
                      if (!ctx.mounted) return;
                      if (r.ok) {
                        Navigator.pop(ctx);
                        _refreshAll();
                        showSnack(context, 'Service alert set!');
                      } else {
                        setS(() => busy = false);
                        showSnack(ctx, r.error, error: true);
                      }
                    },
              child: Text(busy ? 'Saving...' : 'Save Reminder'),
            ),
          ],
        );
      }),
    );
  }

  void _openBikePicker() {
    final bikes = (_dash?['bikes'] as List?) ?? [];
    showBikeSheet(
      context,
      'Your Garage',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...bikes.map((raw) {
            final b = raw as Map<String, dynamic>;
            final active = b['id'] == _bikeId;
            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor: active ? BikeColors.primary : Colors.grey.withValues(alpha: 0.15),
                child: Icon(Icons.two_wheeler_rounded, color: active ? Colors.white : null),
              ),
              title: Text('${b['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('${b['reg_number'] ?? 'No plate'} · ${b['tank_capacity_ml'] != null ? '${(b['tank_capacity_ml'] as num) / 1000} L tank' : 'Set tank size'}'),
              trailing: active ? const Icon(Icons.check_circle_rounded, color: BikeColors.primary) : null,
              onTap: () {
                Navigator.pop(context);
                setState(() => _bikeId = b['id']?.toString());
                _refreshAll();
              },
            );
          }),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(context);
              openBikeSheet(context, widget.api, onSaved: _refreshAll);
            },
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add New Bike'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final alertCount = (_dash?['alert_count'] as num?)?.toInt() ?? 0;
    final bike = _selectedBike;

    return Scaffold(
      extendBody: true,
      appBar: AppBar(
        titleSpacing: 16,
        title: GestureDetector(
          onTap: _openBikePicker,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(color: BikeColors.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                child: const Icon(Icons.two_wheeler_rounded, color: BikeColors.primary, size: 20),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Flexible(child: Text(bike?['name']?.toString() ?? 'My Bike', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800))),
                      const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
                    ]),
                    Text(
                      _fromCache ? 'Offline snapshot' : (bike?['reg_number']?.toString() ?? 'Tap to switch bike'),
                      style: TextStyle(fontSize: 11.5, color: _fromCache ? BikeColors.warning : Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Voice log',
            onPressed: () => openVoiceSheet(context, widget.api, onParsed: _handleVoiceParsed),
            icon: const Icon(Icons.mic_rounded),
          ),
          Stack(
            children: [
              IconButton(
                tooltip: 'Alerts',
                onPressed: () {
                  final alerts = (_dash?['alerts'] as List?) ?? [];
                  showBikeSheet(
                    context,
                    'Alerts (${alerts.length})',
                    alerts.isEmpty
                        ? const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('All clear! No overdue items.')))
                        : Column(
                            children: alerts.map((raw) {
                              final a = raw as Map;
                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.warning_amber_rounded, color: severityColor('${a['severity']}')),
                                title: Text('${a['title']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: Text('${a['bike_name']} · ${a['subtitle']}'),
                              );
                            }).toList(),
                          ),
                  );
                },
                icon: const Icon(Icons.notifications_outlined),
              ),
              if (alertCount > 0)
                Positioned(
                  right: 8,
                  top: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(color: BikeColors.danger, borderRadius: BorderRadius.circular(99)),
                    child: Text('$alertCount', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refreshAll,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: _loading && _dash == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  key: ValueKey('$_tab-$_careSub'),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
                  children: _buildTabBody(),
                ),
        ),
      ),
      bottomNavigationBar: _FloatingPillNav(
        selectedIndex: _tab,
        onTap: (i) {
          HapticFeedback.selectionClick();
          setState(() => _tab = i);
          _refreshAll();
        },
      ),
    );
  }

  List<Widget> _buildTabBody() {
    if (_selectedBike == null) {
      return [
        const SizedBox(height: 60),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const Icon(Icons.two_wheeler_rounded, size: 52, color: BikeColors.primary),
                const SizedBox(height: 12),
                const Text('Welcome to My Bike', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                const Text('Add your bike name, tank size, and opening odometer to begin.', textAlign: TextAlign.center),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: () => openBikeSheet(context, widget.api, onSaved: _refreshAll),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add First Bike'),
                ),
              ],
            ),
          ),
        ),
      ];
    }

    switch (_tab) {
      case 0:
        return _buildTodayTab();
      case 1:
        return _buildTripsTab();
      case 2:
        return _buildCareTab();
      case 3:
        return _buildReportsTab();
      default:
        return _buildGarageTab();
    }
  }

  List<Widget> _buildTodayTab() {
    final bike = _selectedBike!;
    final fa = (_dash?['fuel_analytics'] as Map?) ?? {};
    final ms = (_dash?['month_summary'] as Map?) ?? {};
    final open = _openRide;
    final pct = (fa['estimated_fuel_percent'] as num?)?.toDouble();
    final fuelTxt = fa['estimated_fuel_ml'] != null ? '${Fmt.litres(fa['estimated_fuel_ml'])} L' : 'No data';
    final rangeTxt = fa['estimated_range_km'] != null ? '~${fa['estimated_range_km']} km' : '';
    final mileage = fa['active_mileage_kmpl'] != null ? '${(fa['active_mileage_kmpl'] as num).toStringAsFixed(1)} km/L' : '—';
    final bikeAlerts = (_dash?['bike_alerts'] as List?) ?? [];
    final activity = (_dash?['recent_activity'] as List?) ?? [];

    return [
      // Signature Midnight Cockpit Hero Card (exclusive to Native App!)
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0C1524), Color(0xFF172748)],
          ),
          boxShadow: [
            BoxShadow(color: const Color(0xFF0C1524).withValues(alpha: 0.25), blurRadius: 20, offset: const Offset(0, 10)),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: (open != null ? const Color(0xFF2FE0A6) : Colors.white).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      open != null ? '● RIDE ACTIVE' : 'IDLE',
                      style: TextStyle(
                        color: open != null ? const Color(0xFF2FE0A6) : Colors.white70,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text('ODOMETER', style: TextStyle(color: Colors.white54, fontSize: 10.5, letterSpacing: 1.1, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(
                    Fmt.km(_latestOdoM),
                    style: const TextStyle(color: Colors.white, fontSize: 36, fontWeight: FontWeight.w800, height: 1.05, fontFeatures: [FontFeature.tabularFigures()]),
                  ),
                  const Text('km total', style: TextStyle(color: Colors.white60, fontSize: 12.5)),
                  const SizedBox(height: 10),
                  Text(
                    'Avg: $mileage',
                    style: const TextStyle(color: Color(0xFF8DB0FF), fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            FuelArcGauge(percent: pct, fuelText: fuelTxt, rangeText: rangeTxt),
          ],
        ),
      ),
      const SizedBox(height: 14),

      // 1-Tap Cockpit Action Bar
      Row(
        children: [
          Expanded(
            child: _QuickActionTile(
              icon: open != null ? Icons.stop_circle_rounded : Icons.play_circle_rounded,
              label: open != null ? 'End Ride' : 'Start Ride',
              color: open != null ? BikeColors.success : BikeColors.primary,
              onTap: () => openRideSheet(context, widget.api, bike: bike, latestOdoM: _latestOdoM, openRide: open, isClose: open != null, onSaved: _refreshAll),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _QuickActionTile(
              icon: Icons.local_gas_station_rounded,
              label: 'Refuel',
              color: BikeColors.warning,
              onTap: () => openFuelSheet(context, widget.api, bike: bike, latestOdoM: _latestOdoM, onSaved: _refreshAll),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _QuickActionTile(
              icon: Icons.build_rounded,
              label: 'Add Part',
              color: const Color(0xFF7C3AED),
              onTap: () => openMaintSheet(context, widget.api, bike: bike, latestOdoM: _latestOdoM, onSaved: _refreshAll),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _QuickActionTile(
              icon: Icons.mic_rounded,
              label: 'Voice',
              color: const Color(0xFF0891B2),
              onTap: () => openVoiceSheet(context, widget.api, onParsed: _handleVoiceParsed),
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),

      // Today + Month Stats Grid
      Row(
        children: [
          Expanded(child: _StatCard(label: 'Today Done', value: '${Fmt.km(_dash?['today_completed_m'])} km', sub: '${_dash?['today_ride_count'] ?? 0} rides')),
          const SizedBox(width: 10),
          Expanded(child: _StatCard(label: 'This Month', value: '${Fmt.km(ms['distance_m'])} km', sub: Fmt.rsShort((ms['fuel_paise'] as num? ?? 0) + (ms['maint_paise'] as num? ?? 0)))),
        ],
      ),
      const SizedBox(height: 14),

      if (bikeAlerts.isNotEmpty) ...[
        ...bikeAlerts.take(2).map((raw) {
          final a = raw as Map;
          final col = severityColor('${a['severity']}');
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: col.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: col.withValues(alpha: 0.28)),
              ),
              child: Row(
                children: [
                  Icon(Icons.warning_amber_rounded, color: col),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${a['title']}', style: TextStyle(fontWeight: FontWeight.w700, color: col)),
                        Text('${a['subtitle']}', style: const TextStyle(fontSize: 12.5)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ],

      // Recent Activity
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Recent Activity', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              if (activity.isEmpty)
                const Text('No logs yet — tap Start Ride above!', style: TextStyle(color: Colors.grey))
              else
                ...activity.map((raw) {
                  final it = raw as Map;
                  final kind = it['kind'];
                  if (kind == 'ride') {
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const CircleAvatar(child: Icon(Icons.two_wheeler_rounded, size: 18)),
                      title: Text('${it['start_place'] ?? 'Ride'}${it['end_place'] != null ? ' → ${it['end_place']}' : ''}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text('${Fmt.date(it['business_date']?.toString())} · ${Fmt.km(it['start_odo_m'])} km'),
                      trailing: Text(it['distance_m'] != null ? '${Fmt.km(it['distance_m'])} km' : 'Open', style: const TextStyle(fontWeight: FontWeight.w800)),
                    );
                  } else if (kind == 'fuel') {
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(backgroundColor: BikeColors.warning.withValues(alpha: 0.15), child: const Icon(Icons.local_gas_station_rounded, size: 18, color: BikeColors.warning)),
                      title: Text('Fuel · ${Fmt.litres(it['qty_ml'])} L', style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(Fmt.date(it['business_date']?.toString())),
                      trailing: Text(Fmt.rsShort(it['amount_paise']), style: const TextStyle(fontWeight: FontWeight.w800)),
                    );
                  }
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(backgroundColor: BikeColors.danger.withValues(alpha: 0.15), child: const Icon(Icons.build_rounded, size: 18, color: BikeColors.danger)),
                    title: Text('${it['vendor_name'] ?? 'Maintenance'}', style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(Fmt.date(it['business_date']?.toString())),
                    trailing: Text(Fmt.rsShort(it['total_paise']), style: const TextStyle(fontWeight: FontWeight.w800)),
                  );
                }),
            ],
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildTripsTab() {
    if (_history.isEmpty) {
      return [const Card(child: Padding(padding: EdgeInsets.all(28), child: Center(child: Text('No entries logged this month yet.'))))];
    }
    return _history.expand<Widget>((raw) {
      final grp = raw as Map;
      final items = (grp['items'] as List?) ?? [];
      return [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(Fmt.date(grp['date']?.toString()), style: const TextStyle(fontWeight: FontWeight.w800)),
              Text('${Fmt.km(grp['total_distance_m'])} km', style: const TextStyle(fontWeight: FontWeight.w700, color: BikeColors.primary)),
            ],
          ),
        ),
        ...items.map((rawIt) {
          final it = rawIt as Map;
          if (it['kind'] == 'ride') {
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  leading: const Icon(Icons.two_wheeler_rounded, color: BikeColors.primary),
                  title: Text('${it['start_place'] ?? 'Start'}${it['end_place'] != null ? ' → ${it['end_place']}' : ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${Fmt.km(it['start_odo_m'])}${it['end_odo_m'] != null ? ' → ${Fmt.km(it['end_odo_m'])}' : ''} km${it['close_method'] == 'rollover' ? ' · Auto-closed' : ''}'),
                  trailing: Text(it['distance_m'] != null ? '${Fmt.km(it['distance_m'])} km' : 'Active', style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            );
          }
          if (it['kind'] == 'fuel') {
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  leading: const Icon(Icons.local_gas_station_rounded, color: BikeColors.warning),
                  title: Text('Fuel · ${Fmt.litres(it['qty_ml'])} L', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${it['pump_name'] ?? 'Pump'} · ODO ${Fmt.km(it['odo_m'])} km'),
                  trailing: Text(Fmt.rsShort(it['amount_paise']), style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            );
          }
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: ListTile(
                leading: const Icon(Icons.build_rounded, color: BikeColors.danger),
                title: Text('${it['vendor_name'] ?? 'Maintenance'}', style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('Bill #${it['bill_number'] ?? '-'}'),
                trailing: Text(Fmt.rsShort(it['total_paise']), style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          );
        }),
      ];
    }).toList();
  }

  List<Widget> _buildCareTab() {
    final bike = _selectedBike!;
    return [
      SegmentedButton<int>(
        segments: const [
          ButtonSegment(value: 0, label: Text('Fuel'), icon: Icon(Icons.local_gas_station_rounded)),
          ButtonSegment(value: 1, label: Text('Parts & Maint.'), icon: Icon(Icons.build_rounded)),
        ],
        selected: {_careSub},
        onSelectionChanged: (s) => setState(() => _careSub = s.first),
      ),
      const SizedBox(height: 12),
      if (_careSub == 0) ...[
        FilledButton.icon(
          onPressed: () => openFuelSheet(context, widget.api, bike: bike, latestOdoM: _latestOdoM, onSaved: _refreshAll),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add Fuel (Photos + Auto Amount)'),
        ),
        const SizedBox(height: 12),
        ...((_fuel?['fuel_logs'] as List?) ?? []).map((raw) {
          final f = raw as Map;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: ListTile(
                leading: const Icon(Icons.local_gas_station_rounded, color: BikeColors.warning),
                title: Row(children: [
                  Text(Fmt.date(f['business_date']?.toString()), style: const TextStyle(fontWeight: FontWeight.w700)),
                  if (f['is_full_tank'] == 1) ...[const SizedBox(width: 6), const StatusBadge(label: 'Full Tank', color: BikeColors.primary)],
                ]),
                subtitle: Text('${Fmt.litres(f['qty_ml'])} L × ${Fmt.rs(f['rate_paise'])} · ${Fmt.km(f['odo_m'])} km'),
                trailing: Text(Fmt.rsShort(f['amount_paise']), style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          );
        }),
      ] else ...[
        FilledButton.icon(
          onPressed: () => openMaintSheet(context, widget.api, bike: bike, latestOdoM: _latestOdoM, onSaved: _refreshAll),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add Part / Maintenance'),
        ),
        const SizedBox(height: 12),
        ..._bills.map((raw) {
          final b = raw as Map;
          final items = (b['items'] as List?) ?? [];
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: ListTile(
                leading: const Icon(Icons.build_rounded, color: BikeColors.danger),
                title: Text('${b['vendor_name'] ?? 'Maintenance'}', style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${Fmt.date(b['business_date']?.toString())} · ${items.map((x) => x['item_name']).join(', ')}'),
                trailing: Text(Fmt.rsShort(b['total_paise']), style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          );
        }),
      ],
    ];
  }

  List<Widget> _buildReportsTab() {
    final s = (_report?['summary'] as Map?) ?? {};
    final daily = (_report?['daily'] as List?) ?? [];
    final bikeName = _selectedBike?['name']?.toString() ?? 'Bike';

    return [
      SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'daily', label: Text('Daily')),
          ButtonSegment(value: 'monthly', label: Text('Monthly')),
        ],
        selected: {_reportPeriod},
        onSelectionChanged: (sel) {
          setState(() => _reportPeriod = sel.first);
          _refreshAll();
        },
      ),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: FilledButton.icon(
            onPressed: _report == null ? null : () => ExportService.shareExcel(_report!, bikeName),
            icon: const Icon(Icons.table_chart_rounded),
            label: const Text('Excel (.xlsx)'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _report == null ? null : () => ExportService.printPdf(_report!, bikeName),
            icon: const Icon(Icons.print_rounded),
            label: const Text('Print / PDF'),
          ),
        ),
      ]),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: _StatCard(label: 'Distance', value: '${Fmt.km(s['total_distance_m'])} km', sub: '${s['total_rides'] ?? 0} rides')),
        const SizedBox(width: 10),
        Expanded(child: _StatCard(label: 'Total Spend', value: Fmt.rsShort(s['total_spend_paise']), sub: s['cost_per_km_rs'] != null ? '₹${s['cost_per_km_rs']}/km' : 'N/A')),
      ]),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Daily Breakdown', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              if (daily.isEmpty)
                const Text('No entries for this period.')
              else
                ...daily.map((raw) {
                  final d = raw as Map;
                  final places = ((d['places'] as List?) ?? []).join(' → ');
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(Fmt.date(d['date']?.toString()), style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(places.isEmpty ? '—' : places),
                    trailing: Text('${Fmt.km(d['distance_m'])} km', style: const TextStyle(fontWeight: FontWeight.w800)),
                  );
                }),
            ],
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildGarageTab() {
    final ai = (_dash?['ai'] as Map?) ?? {};
    final currentDocs = _docs.where((d) => d['is_current'] == 1).toList();

    return [
      // Documents
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('RC, PUC & Insurance', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                TextButton.icon(onPressed: () => _openAddDoc(), icon: const Icon(Icons.add_rounded, size: 18), label: const Text('Add')),
              ],
            ),
            if (currentDocs.isEmpty)
              const Text('Upload your documents — expiry dates auto-fetch via AI.', style: TextStyle(fontSize: 12.5, color: Colors.grey))
            else
              ...currentDocs.map((raw) {
                final d = raw as Map<String, dynamic>;
                final id = '${d['id']}';
                final comp = (d['computed'] as Map?) ?? {};
                final rev = _revealedDocs.contains(id);
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${d['title']} (${d['doc_type']})', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      StatusBadge(label: '${comp['label'] ?? 'Verify'}', color: severityColor('${comp['status']}')),
                      if (d['doc_number'] != null)
                        GestureDetector(
                          onTap: () => setState(() => rev ? _revealedDocs.remove(id) : _revealedDocs.add(id)),
                          child: Text('No.: ${rev ? d['doc_number'] : Fmt.maskDoc(d['doc_number']?.toString())} ${rev ? '' : '(tap)'}', style: const TextStyle(fontSize: 12)),
                        ),
                    ],
                  ),
                  trailing: TextButton(onPressed: () => _openAddDoc(renewFrom: d), child: const Text('Renew')),
                );
              }),
          ]),
        ),
      ),
      const SizedBox(height: 12),

      // Service Schedule
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Service Schedule', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                TextButton.icon(onPressed: _openAddService, icon: const Icon(Icons.add_rounded, size: 18), label: const Text('Add')),
              ],
            ),
            if (_services.isEmpty)
              const Text('Add your service due date or odometer target.', style: TextStyle(fontSize: 12.5, color: Colors.grey))
            else
              ..._services.map((raw) {
                final s = raw as Map;
                final comp = (s['computed'] as Map?) ?? {};
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${s['title']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: StatusBadge(label: '${comp['label'] ?? ''}', color: severityColor('${comp['status']}')),
                  trailing: s['status'] != 'completed'
                      ? IconButton(
                          icon: const Icon(Icons.check_circle_outline_rounded, color: BikeColors.success),
                          onPressed: () async {
                            await widget.api.send('POST', '/api/services/${s['id']}/complete', body: {'completed_date': Fmt.todayYmd(), 'completed_odo_km': (_latestOdoM / 1000).toStringAsFixed(1)});
                            _refreshAll();
                          },
                        )
                      : null,
                );
              }),
          ]),
        ),
      ),
      const SizedBox(height: 12),

      // Auto-built Parts & Vendors count
      Card(
        child: ListTile(
          leading: const Icon(Icons.inventory_2_outlined, color: BikeColors.primary),
          title: const Text('Auto-Built Lists', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('${_items.length} parts · ${_vendors.length} vendors/pumps'),
        ),
      ),
      const SizedBox(height: 12),

      // Appearance & AI Status
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Theme', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(value: ThemeMode.system, label: Text('Auto')),
                ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                ButtonSegment(value: ThemeMode.dark, label: Text('OLED Dark')),
              ],
              selected: {widget.themeMode},
              onSelectionChanged: (s) => widget.onThemeChanged(s.first),
            ),
            const SizedBox(height: 12),
            Text(
              ai['claude_configured'] == true
                  ? '✅ Claude Vision AI Connected (${ai['used'] ?? 0}/${ai['limit'] ?? 50} today)'
                  : 'ℹ️ On-device ML Kit OCR active. Add ANTHROPIC_API_KEY secret on Cloudflare bike-api for cloud AI OCR.',
              style: const TextStyle(fontSize: 12.5),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(onPressed: widget.onLogout, icon: const Icon(Icons.logout_rounded), label: const Text('Log Out')),
          ]),
        ),
      ),
    ];
  }
}

class _QuickActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  const _QuickActionTile({required this.icon, required this.label, required this.color, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).cardTheme.color,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () {
          HapticFeedback.lightImpact();
          onTap();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: color.withValues(alpha: 0.2)),
          ),
          child: Column(
            children: [
              Icon(icon, color: color, size: 24),
              const SizedBox(height: 4),
              Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final String value;
  final String sub;
  const _StatCard({required this.label, required this.value, required this.sub});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(value, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()])),
            Text(sub, style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

/// Exclusive floating pill navigation bar for the Native App.
class _FloatingPillNav extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onTap;
  const _FloatingPillNav({required this.selectedIndex, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const tabs = [
      (Icons.speed_rounded, 'Today'),
      (Icons.route_rounded, 'Trips'),
      (Icons.local_gas_station_rounded, 'Care'),
      (Icons.bar_chart_rounded, 'Reports'),
      (Icons.garage_rounded, 'Garage'),
    ];
    return SafeArea(
      child: Container(
        margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF131D30) : const Color(0xFF0C1524),
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.24), blurRadius: 20, offset: const Offset(0, 8)),
          ],
        ),
        child: Row(
          children: List.generate(tabs.length, (i) {
            final active = i == selectedIndex;
            return Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onTap(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: active ? BikeColors.primary : Colors.transparent,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(tabs[i].$1, color: active ? Colors.white : Colors.white60, size: 21),
                      const SizedBox(height: 2),
                      Text(
                        tabs[i].$2,
                        style: TextStyle(
                          color: active ? Colors.white : Colors.white60,
                          fontSize: 10.5,
                          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}
