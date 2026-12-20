import 'dart:async';
import 'dart:convert';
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
import 'widgets/bike_visuals.dart';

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
  ThemeMode _themeMode = ThemeMode.light;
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
    final t = prefs.getString('mb_theme') ?? 'light';
    _themeMode = t == 'dark' ? ThemeMode.dark : (t == 'system' ? ThemeMode.system : ThemeMode.light);
    final res = await _api.get('/api/auth/status');
    setState(() {
      _booted = true;
      _pinSet = res.data['pin_set'] == true;
      _authed = res.data['authenticated'] == true;
    });
  }

  Future<void> _setTheme(ThemeMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('mb_theme', mode == ThemeMode.dark ? 'dark' : (mode == ThemeMode.system ? 'system' : 'light'));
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
  int _tab = 0; // 0 Home, 1 Trips, 2 Costs, 3 Reports, 4 More
  int _costsSub = 0; // 0 Fuel, 1 Maintenance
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
  String _reportPeriod = 'monthly'; // daily | monthly | range
  String _reportMonth = Fmt.thisMonth();
  String _reportDate = Fmt.todayYmd();
  DateTimeRange? _customRange;
  bool _loading = true;
  final Set<String> _revealedDocs = {};
  Timer? _tickTimer;

  @override
  void initState() {
    super.initState();
    _initLoad();
    // Live ride-time counter refresh every 30s while a ride is active
    _tickTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && _openRide != null && _tab == 0) setState(() {});
    });
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    super.dispose();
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
        final r = await widget.api.get('/api/history$q&month=$_reportMonth', cacheKey: 'history');
        if (r.ok) _history = (r.data['groups'] as List?) ?? [];
      } else if (_tab == 2) {
        final f = await widget.api.get('/api/fuel$q', cacheKey: 'fuel');
        final m = await widget.api.get('/api/maintenance$q', cacheKey: 'maint');
        if (f.ok) _fuel = f.data;
        if (m.ok) _bills = (m.data['bills'] as List?) ?? [];
      } else if (_tab == 3) {
        String rq = '/api/reports$q&period=$_reportPeriod';
        if (_reportPeriod == 'daily') {
          rq += '&date=$_reportDate';
        } else if (_reportPeriod == 'range' && _customRange != null) {
          rq += '&from=${_customRange!.start.toIso8601String().substring(0, 10)}&to=${_customRange!.end.toIso8601String().substring(0, 10)}';
        } else {
          rq += '&month=$_reportMonth';
        }
        final r = await widget.api.get(rq, cacheKey: 'report');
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

  Future<void> _openExportSheet() async {
    final rep = _report;
    if (rep == null) return;
    final bikeName = _selectedBike?['name']?.toString() ?? 'Bike';
    await showBikeSheet(
      context,
      'Export report',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(context);
              ExportService.shareExcel(rep, bikeName);
            },
            icon: const Icon(Icons.table_chart_rounded),
            label: const Text('Export Excel (.xlsx)'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              ExportService.printPdf(rep, bikeName);
            },
            icon: const Icon(Icons.picture_as_pdf_rounded),
            label: const Text('Print / Save PDF (A4)'),
          ),
        ],
      ),
    );
  }

  Future<void> _openAlertsSheet() async {
    final alerts = (_dash?['alerts'] as List?) ?? [];
    await showBikeSheet(
      context,
      'Alerts (${alerts.length})',
      alerts.isEmpty
          ? const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('All clear! No upcoming or overdue alerts.')))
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
  }

  void _openBikePicker() {
    final bikes = (_dash?['bikes'] as List?) ?? [];
    showBikeSheet(
      context,
      'Select bike',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...bikes.map((raw) {
            final b = raw as Map<String, dynamic>;
            final active = b['id'] == _bikeId;
            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: BrandMonogram(letter: '${b['name'] ?? 'R'}'),
              title: Text('${b['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('${b['reg_number'] ?? 'No plate yet'}${b['tank_capacity_ml'] != null ? ' · ${(b['tank_capacity_ml'] as num) / 1000} L tank' : ''}'),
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
            label: const Text('Add new bike'),
          ),
        ],
      ),
    );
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
            TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Title *')),
            const SizedBox(height: 10),
            TextField(controller: numCtrl, decoration: const InputDecoration(labelText: 'Document No. (masked)')),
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
            TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Service Title *')),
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

  @override
  Widget build(BuildContext context) {
    final isSystemDark = Theme.of(context).brightness == Brightness.dark;
    // Automatically use deep midnight navy theme on Screen 2 (Home when a ride is ACTIVE!)
    final activeDark = (_tab == 0 && _openRide != null) || isSystemDark;
    final bg = activeDark ? BikeColors.darkBg : BikeColors.lightBg;
    final fg = activeDark ? BikeColors.darkText : BikeColors.lightText;
    final surface = activeDark ? BikeColors.darkSurface : BikeColors.lightSurface;
    final border = activeDark ? BikeColors.darkBorder : BikeColors.lightBorder;
    final alertCount = (_dash?['alert_count'] as num?)?.toInt() ?? 0;
    final bike = _selectedBike;

    return Theme(
      data: activeDark ? BikeTheme.dark() : BikeTheme.light(),
      child: Scaffold(
        backgroundColor: bg,
        appBar: _tab == 3
            ? AppBar(
                backgroundColor: bg,
                leading: IconButton(
                  icon: Icon(Icons.chevron_left_rounded, size: 30, color: fg),
                  onPressed: () {
                    setState(() => _tab = 0);
                    _refreshAll();
                  },
                ),
                centerTitle: true,
                title: Text('Reports', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: fg)),
                actions: [
                  IconButton(
                    icon: Icon(Icons.download_rounded, color: fg),
                    onPressed: _openExportSheet,
                  ),
                ],
              )
            : AppBar(
                backgroundColor: bg,
                titleSpacing: 16,
                title: GestureDetector(
                  onTap: _openBikePicker,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      BrandMonogram(letter: bike?['name']?.toString() ?? 'R'),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          bike?['name']?.toString() ?? 'My Bike',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 18.5, fontWeight: FontWeight.w800, color: fg),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.keyboard_arrow_down_rounded, color: fg, size: 22),
                    ],
                  ),
                ),
                actions: [
                  Padding(
                    padding: const EdgeInsets.only(right: 14),
                    child: Stack(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: surface,
                            shape: BoxShape.circle,
                            border: Border.all(color: border),
                          ),
                          child: IconButton(
                            padding: EdgeInsets.zero,
                            icon: Icon(Icons.notifications_none_rounded, color: fg, size: 22),
                            onPressed: _openAlertsSheet,
                          ),
                        ),
                        if (alertCount > 0)
                          Positioned(
                            right: 9,
                            top: 8,
                            child: Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(color: BikeColors.danger, shape: BoxShape.circle),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
        body: RefreshIndicator(
          onRefresh: _refreshAll,
          child: _loading && _dash == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 26),
                  children: _buildTabBody(activeDark),
                ),
        ),
        bottomNavigationBar: _CleanBottomNav(
          selectedIndex: _tab,
          isDark: activeDark,
          onTap: (i) {
            HapticFeedback.selectionClick();
            setState(() => _tab = i);
            _refreshAll();
          },
        ),
      ),
    );
  }

  List<Widget> _buildTabBody(bool activeDark) {
    if (_selectedBike == null) {
      return [
        const SizedBox(height: 50),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const BikeHeroArtwork(width: 170, height: 118),
                const SizedBox(height: 16),
                const Text('Add your motorcycle', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                const Text('Set bike name, tank size, and opening odometer to begin.', textAlign: TextAlign.center),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: () => openBikeSheet(context, widget.api, onSaved: _refreshAll),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add bike'),
                ),
              ],
            ),
          ),
        ),
      ];
    }

    switch (_tab) {
      case 0:
        return _openRide != null ? _buildActiveRideHome() : _buildParkedHome();
      case 1:
        return _buildTripsTab();
      case 2:
        return _buildCostsTab();
      case 3:
        return _buildReportsTab();
      default:
        return _buildMoreTab();
    }
  }

  // ---------- SCREEN 1: HOME (PARKED) ----------
  List<Widget> _buildParkedHome() {
    final bike = _selectedBike!;
    final fa = (_dash?['fuel_analytics'] as Map?) ?? {};
    final latestReading = _dash?['latest_reading'] as Map?;
    final pct = (fa['estimated_fuel_percent'] as num?)?.toDouble();
    final capL = bike['tank_capacity_ml'] != null ? Fmt.litresShort(bike['tank_capacity_ml']) : null;
    final leftL = fa['estimated_fuel_ml'] != null ? Fmt.litresShort(fa['estimated_fuel_ml']) : null;
    final rangeKm = fa['estimated_range_km'];
    final mileageVal = fa['active_mileage_kmpl'] != null ? (fa['active_mileage_kmpl'] as num).toStringAsFixed(1) : '—';
    final bikeAlerts = (_dash?['bike_alerts'] as List?) ?? [];
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return [
      // Odometer Hero Card (Soft Blue Gradient + Studio Bike Illustration)
      Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 10, 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? const [Color(0xFF152036), Color(0xFF0F182A)]
                : const [BikeColors.lightHeroStart, BikeColors.lightHeroEnd],
          ),
          border: Border.all(color: isDark ? BikeColors.darkBorder : const Color(0xFFD5E2F7)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Icon(Icons.speed_rounded, size: 17, color: isDark ? BikeColors.darkMuted : BikeColors.lightMuted),
                    const SizedBox(width: 5),
                    Text('Odometer', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: isDark ? BikeColors.darkMuted : BikeColors.lightMuted)),
                  ]),
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Flexible(
                        child: Text(
                          Fmt.km(_latestOdoM),
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 31, fontWeight: FontWeight.w800, letterSpacing: -0.6, fontFeatures: [FontFeature.tabularFigures()]),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text('km', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: isDark ? BikeColors.darkMuted : BikeColors.lightMuted)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(children: [
                    const Icon(Icons.check_circle_outline_rounded, size: 15, color: BikeColors.success),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        Fmt.todayRelativeTime(latestReading?['reading_at']?.toString()),
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: isDark ? BikeColors.darkMuted : BikeColors.lightMuted),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  StatusBadge(
                    label: 'Parked',
                    icon: Icons.circle,
                    color: BikeColors.success,
                    bg: isDark ? BikeColors.success.withValues(alpha: 0.18) : BikeColors.successSoft,
                  ),
                ],
              ),
            ),
            bike['photo_key'] != null
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.network(
                      widget.api.mediaUrl('${bike['photo_key']}'),
                      headers: widget.api.mediaHeaders(),
                      width: 132,
                      height: 98,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const BikeHeroArtwork(width: 136, height: 98),
                    ),
                  )
                : const BikeHeroArtwork(width: 136, height: 98),
          ],
        ),
      ),
      const SizedBox(height: 14),

      // Two Side-by-Side Action Buttons: [Start ride] [Add fuel]
      Row(
        children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: () => openRideSheet(context, widget.api, bike: bike, latestOdoM: _latestOdoM, isClose: false, onSaved: _refreshAll),
              icon: const Icon(Icons.camera_alt_outlined, size: 20),
              label: const Text('Start ride'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => openFuelSheet(context, widget.api, bike: bike, latestOdoM: _latestOdoM, onSaved: _refreshAll),
              icon: const Icon(Icons.local_gas_station_outlined, size: 20),
              label: const Text('Add fuel'),
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),

      // Combined Today + Mileage + Segmented Fuel Gauge Card
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(color: BikeColors.primarySoft, borderRadius: BorderRadius.circular(10)),
                            child: const Icon(Icons.route_rounded, size: 16, color: BikeColors.primary),
                          ),
                          const SizedBox(width: 8),
                          const Text('Today', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                        ]),
                        const SizedBox(height: 10),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(Fmt.km(_dash?['today_completed_m']), style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()])),
                            const SizedBox(width: 4),
                            Text('km', style: TextStyle(fontSize: 13.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Container(width: 1, height: 64, color: Theme.of(context).dividerColor.withValues(alpha: 0.4)),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(color: BikeColors.successSoft, borderRadius: BorderRadius.circular(10)),
                            child: const Icon(Icons.speed_rounded, size: 16, color: BikeColors.success),
                          ),
                          const SizedBox(width: 8),
                          const Text('Mileage', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                        ]),
                        const SizedBox(height: 10),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(mileageVal, style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()])),
                            const SizedBox(width: 4),
                            Text('km/L', style: TextStyle(fontSize: 13.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Divider(height: 1, color: Theme.of(context).dividerColor.withValues(alpha: 0.35)),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(children: [
                    const Icon(Icons.local_gas_station_outlined, size: 18),
                    const SizedBox(width: 6),
                    const Text('Fuel left', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    const SizedBox(width: 6),
                    Text('Est.', style: TextStyle(fontSize: 12.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  ]),
                  Text(
                    leftL != null ? '$leftL${capL != null ? ' / $capL' : ''} L' : 'Not set',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()]),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SegmentedFuelBar(percent: pct, segments: 12),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Estimated range', style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  Text(
                    rangeKm != null ? '$rangeKm km' : 'Fill full tank',
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: BikeColors.primary),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 18),

      // Coming up section header + Next service card
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Text('Coming up', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          TextButton(
            onPressed: () {
              setState(() => _tab = 4);
              _refreshAll();
            },
            child: const Text('View all', style: TextStyle(color: BikeColors.primary, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
      if (bikeAlerts.isEmpty)
        Card(
          child: ListTile(
            leading: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: BikeColors.warningSoft, borderRadius: BorderRadius.circular(14)),
              child: const Icon(Icons.build_outlined, color: BikeColors.warning),
            ),
            title: const Text('Next service', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: const Text('All caught up · tap to add schedule'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () {
              setState(() => _tab = 4);
              _refreshAll();
            },
          ),
        )
      else
        ...bikeAlerts.take(2).map((raw) {
          final a = raw as Map;
          final isDoc = a['kind'] == 'document';
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                leading: Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(color: BikeColors.warningSoft, borderRadius: BorderRadius.circular(14)),
                  child: Icon(isDoc ? Icons.description_outlined : Icons.build_outlined, color: BikeColors.warning),
                ),
                title: Text('${a['title']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${a['subtitle']}'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    StatusBadge(
                      label: a['severity'] == 'error' ? 'Overdue' : 'Due soon',
                      color: a['severity'] == 'error' ? BikeColors.danger : BikeColors.warning,
                      bg: a['severity'] == 'error' ? BikeColors.danger.withValues(alpha: 0.14) : BikeColors.warningSoft,
                    ),
                    const SizedBox(width: 4),
                    const Icon(Icons.chevron_right_rounded, color: BikeColors.lightMuted),
                  ],
                ),
                onTap: () {
                  setState(() => _tab = 4);
                  _refreshAll();
                },
              ),
            ),
          );
        }),
    ];
  }

  // ---------- SCREEN 2: HOME (RIDE ACTIVE — DARK COCKPIT!) ----------
  List<Widget> _buildActiveRideHome() {
    final bike = _selectedBike!;
    final open = _openRide!;
    final stopsRaw = open['stops_json'];
    List stops = [];
    if (stopsRaw is String && stopsRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(stopsRaw);
        if (decoded is List) stops = decoded;
      } catch (_) {}
    }
    final startName = (open['start_place']?.toString().isNotEmpty == true) ? open['start_place'].toString() : 'Home';
    final endLabel = stops.isNotEmpty ? '${(stops.last as Map)['name'] ?? 'Stop'}' : 'In progress';

    return [
      ActiveRouteMapCard(
        startLabel: startName,
        endLabel: endLabel,
        onRecenter: _refreshAll,
      ),
      const SizedBox(height: 14),

      // Dark Elevated Ride Stats + Live Connected Timeline
      Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Ride time', style: TextStyle(color: BikeColors.darkMuted, fontSize: 13)),
                      const SizedBox(height: 2),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(Fmt.elapsedMinutes(open['start_at']?.toString()), style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()])),
                          const SizedBox(width: 5),
                          const Text('min', style: TextStyle(color: BikeColors.darkMuted, fontSize: 15)),
                        ],
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text('Opening', style: TextStyle(color: BikeColors.darkMuted, fontSize: 13)),
                      const SizedBox(height: 6),
                      Text('${Fmt.km(open['start_odo_m'])} km', style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()])),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(height: 1, color: BikeColors.darkBorder),
              const SizedBox(height: 16),

              // Timeline Node 1: Start
              _TimelineRow(
                icon: const Icon(Icons.circle, size: 10, color: Color(0xFF6B93FF)),
                title: startName,
                subtitle: 'Ride started',
                time: Fmt.time(open['start_at']?.toString()),
                showLineBelow: true,
              ),
              ...stops.asMap().entries.map((entry) {
                final st = entry.value as Map;
                final isLast = entry.key == stops.length - 1;
                return _TimelineRow(
                  icon: const Icon(Icons.local_gas_station_rounded, size: 15, color: Color(0xFF34D399)),
                  title: '${st['name'] ?? 'Stop'}',
                  subtitle: (st['note']?.toString().isNotEmpty == true) ? '${st['note']}' : 'Next reading pending',
                  time: Fmt.time(st['time']?.toString()),
                  showLineBelow: !isLast,
                );
              }),
              if (stops.isEmpty)
                const _TimelineRow(
                  icon: Icon(Icons.location_on_outlined, size: 16, color: Color(0xFF34D399)),
                  title: 'Current ride',
                  subtitle: 'Next reading pending',
                  time: 'Now',
                  showLineBelow: false,
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),

      // Add stop | Add fuel
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => openAddStopSheet(context, widget.api, rideId: '${open['id']}', onSaved: _refreshAll),
              icon: const Icon(Icons.add_location_alt_outlined, size: 19),
              label: const Text('Add stop'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => openFuelSheet(context, widget.api, bike: bike, latestOdoM: _latestOdoM, onSaved: _refreshAll),
              icon: const Icon(Icons.local_gas_station_outlined, size: 19),
              label: const Text('Add fuel'),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),

      // Full-width Ice-Blue End ride button (exact match to Screen 2!)
      FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: BikeColors.darkEndRideBg,
          foregroundColor: BikeColors.darkEndRideFg,
          minimumSize: const Size.fromHeight(54),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        onPressed: () => openRideSheet(context, widget.api, bike: bike, latestOdoM: _latestOdoM, openRide: open, isClose: true, onSaved: _refreshAll),
        icon: const Icon(Icons.camera_alt_outlined, size: 20),
        label: const Text('End ride', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
      ),
      const SizedBox(height: 10),
      Center(
        child: TextButton.icon(
          onPressed: () => openVoiceSheet(context, widget.api, onParsed: _handleVoiceParsed),
          icon: const Icon(Icons.mic_rounded, size: 18, color: BikeColors.darkMuted),
          label: const Text('Voice note / quick refuel', style: TextStyle(color: BikeColors.darkMuted)),
        ),
      ),
    ];
  }

  // ---------- SCREEN 3: REPORTS ----------
  List<Widget> _buildReportsTab() {
    final s = (_report?['summary'] as Map?) ?? {};
    final daily = (_report?['daily'] as List?) ?? [];

    // Bucket monthly daily distances into 5 clean weekly bars: 1-7, 8-14, 15-21, 22-28, 29-31
    final buckets = [0.0, 0.0, 0.0, 0.0, 0.0];
    for (final raw in daily) {
      final d = raw as Map;
      final ds = '${d['date'] ?? ''}';
      final km = ((d['distance_m'] as num?) ?? 0) / 1000.0;
      if (ds.length >= 10) {
        final day = int.tryParse(ds.substring(8, 10)) ?? 1;
        final idx = day <= 7 ? 0 : (day <= 14 ? 1 : (day <= 21 ? 2 : (day <= 28 ? 3 : 4)));
        buckets[idx] += km;
      }
    }

    return [
      // 3-Way Segmented Switcher: Daily | Monthly | Custom
      Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: Theme.of(context).brightness == Brightness.dark ? BikeColors.darkSurface : BikeColors.lightSurfaceAlt,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            _SegPill(label: 'Daily', active: _reportPeriod == 'daily', onTap: () { setState(() => _reportPeriod = 'daily'); _refreshAll(); }),
            _SegPill(label: 'Monthly', active: _reportPeriod == 'monthly', onTap: () { setState(() => _reportPeriod = 'monthly'); _refreshAll(); }),
            _SegPill(
              label: 'Custom',
              active: _reportPeriod == 'range',
              onTap: () async {
                final picked = await showDateRangePicker(context: context, firstDate: DateTime(2024), lastDate: DateTime.now().add(const Duration(days: 30)));
                if (picked != null) {
                  setState(() {
                    _reportPeriod = 'range';
                    _customRange = picked;
                  });
                  _refreshAll();
                }
              },
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),

      // Month navigator (< December 2026 >)
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left_rounded),
            onPressed: () {
              setState(() => _reportMonth = Fmt.shiftMonth(_reportMonth, -1));
              _refreshAll();
            },
          ),
          Text(
            _reportPeriod == 'daily'
                ? Fmt.date(_reportDate)
                : (_reportPeriod == 'range' && _customRange != null
                    ? '${Fmt.date(_customRange!.start.toIso8601String().substring(0, 10))} – ${Fmt.date(_customRange!.end.toIso8601String().substring(0, 10))}'
                    : Fmt.monthTitle(_reportMonth)),
            style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right_rounded),
            onPressed: () {
              setState(() => _reportMonth = Fmt.shiftMonth(_reportMonth, 1));
              _refreshAll();
            },
          ),
        ],
      ),
      const SizedBox(height: 6),

      // Distance Travelled + Weekly Bar Chart Card
      Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Icon(Icons.route_rounded, size: 17, color: BikeColors.lightMuted),
                const SizedBox(width: 6),
                Text('Distance travelled', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ]),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(Fmt.km(s['total_distance_m']), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()])),
                      const SizedBox(width: 5),
                      Text('km', style: TextStyle(fontSize: 15, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    ],
                  ),
                  StatusBadge(
                    label: '${s['total_rides'] ?? 0} rides',
                    color: BikeColors.primary,
                    bg: BikeColors.primarySoft,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              WeeklyDistanceChart(
                values: buckets,
                labels: const ['1–7', '8–14', '15–21', '22–28', '29–31'],
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 18),

      // Expenses Breakdown Card
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Text('Expenses', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          TextButton(
            onPressed: () {
              setState(() => _tab = 2);
              _refreshAll();
            },
            child: const Text('Breakdown', style: TextStyle(color: BikeColors.primary, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Petrol · ${Fmt.litres(s['total_fuel_ml'])} L', style: TextStyle(fontSize: 14.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  Text(Fmt.rs(s['total_fuel_paise']), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Maintenance', style: TextStyle(fontSize: 14.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  Text(Fmt.rs(s['total_maint_paise']), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
                ],
              ),
              const SizedBox(height: 14),
              const Divider(height: 1),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Total spent', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
                  Text(Fmt.rs(s['total_spend_paise']), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()])),
                ],
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 16),

      // Export report button (Excel .xlsx / Print PDF)
      FilledButton.icon(
        onPressed: _openExportSheet,
        icon: const Icon(Icons.file_download_outlined, size: 20),
        label: const Text('Export report'),
      ),
    ];
  }

  // ---------- TRIPS TAB ----------
  List<Widget> _buildTripsTab() {
    if (_history.isEmpty) {
      return [const Card(child: Padding(padding: EdgeInsets.all(28), child: Center(child: Text('No trips logged for this month yet.'))))];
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
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: BikeColors.primarySoft, borderRadius: BorderRadius.circular(12)),
                    child: const Icon(Icons.route_rounded, color: BikeColors.primary, size: 20),
                  ),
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
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: BikeColors.warningSoft, borderRadius: BorderRadius.circular(12)),
                    child: const Icon(Icons.local_gas_station_outlined, color: BikeColors.warning, size: 20),
                  ),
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
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: BikeColors.danger.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                  child: const Icon(Icons.build_outlined, color: BikeColors.danger, size: 20),
                ),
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

  // ---------- COSTS TAB ----------
  List<Widget> _buildCostsTab() {
    final bike = _selectedBike!;
    return [
      Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: BikeColors.lightSurfaceAlt, borderRadius: BorderRadius.circular(14)),
        child: Row(
          children: [
            _SegPill(label: 'Petrol', active: _costsSub == 0, onTap: () => setState(() => _costsSub = 0)),
            _SegPill(label: 'Maintenance', active: _costsSub == 1, onTap: () => setState(() => _costsSub = 1)),
          ],
        ),
      ),
      const SizedBox(height: 12),
      if (_costsSub == 0) ...[
        FilledButton.icon(
          onPressed: () => openFuelSheet(context, widget.api, bike: bike, latestOdoM: _latestOdoM, onSaved: _refreshAll),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add fuel'),
        ),
        const SizedBox(height: 12),
        ...((_fuel?['fuel_logs'] as List?) ?? []).map((raw) {
          final f = raw as Map;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: ListTile(
                leading: const Icon(Icons.local_gas_station_outlined, color: BikeColors.warning),
                title: Row(children: [
                  Text(Fmt.date(f['business_date']?.toString()), style: const TextStyle(fontWeight: FontWeight.w700)),
                  if (f['is_full_tank'] == 1) ...[const SizedBox(width: 6), const StatusBadge(label: 'Full', color: BikeColors.primary, bg: BikeColors.primarySoft)],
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
          label: const Text('Add part / maintenance'),
        ),
        const SizedBox(height: 12),
        ..._bills.map((raw) {
          final b = raw as Map;
          final items = (b['items'] as List?) ?? [];
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: ListTile(
                leading: const Icon(Icons.build_outlined, color: BikeColors.danger),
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

  // ---------- MORE TAB (Docs, Service, Auto Lists, Theme & Settings) ----------
  List<Widget> _buildMoreTab() {
    final ai = (_dash?['ai'] as Map?) ?? {};
    final currentDocs = _docs.where((d) => d['is_current'] == 1).toList();

    return [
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
              const Text('Upload documents — expiry dates auto-fetch with AI.', style: TextStyle(fontSize: 12.5, color: BikeColors.lightMuted))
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
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Service schedule', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                TextButton.icon(onPressed: _openAddService, icon: const Icon(Icons.add_rounded, size: 18), label: const Text('Add')),
              ],
            ),
            if (_services.isEmpty)
              const Text('Add your service due date or odometer km.', style: TextStyle(fontSize: 12.5, color: BikeColors.lightMuted))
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
      Card(
        child: ListTile(
          leading: const Icon(Icons.inventory_2_outlined, color: BikeColors.primary),
          title: const Text('Auto-built lists', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('${_items.length} parts · ${_vendors.length} vendors/pumps'),
        ),
      ),
      const SizedBox(height: 12),
      Card(
        child: ListTile(
          leading: const Icon(Icons.mic_rounded, color: BikeColors.primary),
          title: const Text('Voice entry', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: const Text('Speak in English, Marathi or Hindi'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => openVoiceSheet(context, widget.api, onParsed: _handleVoiceParsed),
        ),
      ),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Theme', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                ButtonSegment(value: ThemeMode.system, label: Text('Auto')),
              ],
              selected: {widget.themeMode},
              onSelectionChanged: (s) => widget.onThemeChanged(s.first),
            ),
            const SizedBox(height: 12),
            Text(
              ai['claude_configured'] == true
                  ? 'Claude Vision AI connected (${ai['used'] ?? 0}/${ai['limit'] ?? 50} today)'
                  : 'On-device ML Kit OCR active. Add ANTHROPIC_API_KEY secret on Cloudflare bike-api for cloud AI OCR.',
              style: const TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(onPressed: widget.onLogout, icon: const Icon(Icons.logout_rounded), label: const Text('Log out')),
          ]),
        ),
      ),
    ];
  }
}

class _TimelineRow extends StatelessWidget {
  final Widget icon;
  final String title;
  final String subtitle;
  final String time;
  final bool showLineBelow;

  const _TimelineRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.time,
    required this.showLineBelow,
  });

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 24,
            child: Column(
              children: [
                SizedBox(height: 20, child: Center(child: icon)),
                if (showLineBelow)
                  Expanded(
                    child: Container(width: 1.5, color: BikeColors.darkBorder),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: const TextStyle(color: BikeColors.darkMuted, fontSize: 12.5)),
                ],
              ),
            ),
          ),
          Text(time, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()])),
        ],
      ),
    );
  }
}

class _SegPill extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  const _SegPill({required this.label, required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: active ? (isDark ? BikeColors.darkSurfaceAlt : Colors.white) : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
            boxShadow: active && !isDark
                ? [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 6, offset: const Offset(0, 2))]
                : null,
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              color: active ? (isDark ? Colors.white : BikeColors.lightText) : (isDark ? BikeColors.darkMuted : BikeColors.lightMuted),
            ),
          ),
        ),
      ),
    );
  }
}

/// Clean flat 5-tab bottom navigation bar matched verbatim to the reference image.
class _CleanBottomNav extends StatelessWidget {
  final int selectedIndex;
  final bool isDark;
  final ValueChanged<int> onTap;
  const _CleanBottomNav({required this.selectedIndex, required this.isDark, required this.onTap});

  @override
  Widget build(BuildContext context) {
    const items = [
      (Icons.home_outlined, Icons.home_rounded, 'Home'),
      (Icons.route_outlined, Icons.route_rounded, 'Trips'),
      (Icons.account_balance_wallet_outlined, Icons.account_balance_wallet_rounded, 'Costs'),
      (Icons.bar_chart_outlined, Icons.bar_chart_rounded, 'Reports'),
      (Icons.grid_view_outlined, Icons.grid_view_rounded, 'More'),
    ];
    final bg = isDark ? BikeColors.darkBg : Colors.white;
    final topBorder = isDark ? BikeColors.darkBorder : BikeColors.lightBorder;
    final activeBg = isDark ? const Color(0xFF1A2A4A) : BikeColors.primarySoft;
    final activeFg = isDark ? BikeColors.darkEndRideBg : BikeColors.primary;
    final mutedFg = isDark ? BikeColors.darkMuted : BikeColors.lightMuted;

    return Container(
      decoration: BoxDecoration(
        color: bg,
        border: Border(top: BorderSide(color: topBorder, width: 1)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Row(
            children: List.generate(items.length, (i) {
              final active = i == selectedIndex;
              return Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onTap(i),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 46,
                        height: 30,
                        decoration: BoxDecoration(
                          color: active ? activeBg : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(active ? items[i].$2 : items[i].$1, color: active ? activeFg : mutedFg, size: 22),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        items[i].$3,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                          color: active ? activeFg : mutedFg,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}
