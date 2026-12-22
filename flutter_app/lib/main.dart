import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api_client.dart';
import 'core/calc.dart';
import 'l10n/app_localizations.dart';
import 'l10n/strings.dart';
import 'screens/ai_assistant_screen.dart';
import 'screens/api_integrations_screen.dart';
import 'screens/language_picker_screen.dart';
import 'screens/modals.dart';
import 'screens/pin_screen.dart';
import 'screens/route_planner_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/trip_detail_screen.dart';
import 'screens/updates_sheet.dart';
import 'services/export_service.dart';
import 'services/gps_tracker.dart';
import 'services/notification_service.dart';
import 'services/ocr_service.dart';
import 'services/secure_session.dart';
import 'services/sync_engine.dart';
import 'services/updater_service.dart';
import 'theme.dart';
import 'utils.dart';
import 'widgets/bike_visuals.dart';
import 'widgets/live_ride_map.dart';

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
  late final SyncEngine _sync = SyncEngine(_api);
  final GpsTracker _gps = GpsTracker();
  final UpdaterService _updater = UpdaterService();

  ThemeMode _themeMode = ThemeMode.system;
  String _lang = 'mr'; // Marathi is the default language
  bool _langChosen = false;
  bool _booted = false;
  bool _pinSet = false;
  bool _offline = false;
  bool _enrolledLocally = false;
  bool _authed = false;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  @override
  void dispose() {
    _gps.dispose();
    _updater.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    await _api.init();
    await _gps.initAndRecover();
    await _updater.init();
    final prefs = await SharedPreferences.getInstance();
    final t = prefs.getString('mb_theme') ?? 'system';
    _themeMode = t == 'dark'
        ? ThemeMode.dark
        : (t == 'light' ? ThemeMode.light : ThemeMode.system);
    _lang = prefs.getString('mb_lang') ?? 'mr';
    _langChosen = prefs.getBool('mb_lang_chosen') ?? false;
    _enrolledLocally = await SecureSession.isDeviceEnrolled();

    final res = await _api.get('/api/auth/status');
    setState(() {
      _booted = true;
      _offline = res.isOffline;
      _pinSet = res.data['pin_set'] == true;
      _authed = res.ok && res.data['authenticated'] == true;
    });

    if (_authed) {
      unawaited(_sync.flush());
      unawaited(_updater.checkForUpdate(manual: false));
    }
  }

  Future<void> _setTheme(ThemeMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        'mb_theme',
        mode == ThemeMode.dark
            ? 'dark'
            : (mode == ThemeMode.light ? 'light' : 'system'));
    setState(() => _themeMode = mode);
  }

  Future<void> _setLang(String lang) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('mb_lang', lang);
    await prefs.setBool('mb_lang_chosen', true);
    setState(() {
      _lang = lang;
      _langChosen = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: _lang == 'mr' ? 'माझी बाईक' : 'My Bike',
      debugShowCheckedModeBanner: false,
      locale: Locale(_lang),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: BikeTheme.light(),
      darkTheme: BikeTheme.dark(),
      themeMode: _themeMode,
      home: !_booted
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : !_langChosen
              ? LanguagePickerScreen(
                  initialLang: _lang,
                  onSelected: _setLang,
                )
              : !_authed
                  ? PinUnlockScreen(
                      api: _api,
                      pinSet: _pinSet,
                      offlineMode: _offline,
                      enrolledLocally: _enrolledLocally,
                      onRetryOnline: _boot,
                      onUnlocked: () {
                        setState(() {
                          _pinSet = true;
                          _enrolledLocally = true;
                          _authed = true;
                        });
                        unawaited(_sync.flush());
                        unawaited(_updater.checkForUpdate(manual: false));
                      },
                    )
                  : HomeShell(
                      api: _api,
                      sync: _sync,
                      gps: _gps,
                      updater: _updater,
                      strings: AppStrings(_lang),
                      themeMode: _themeMode,
                      onThemeChanged: _setTheme,
                      onLangChanged: _setLang,
                      onLogout: () async {
                        if (_gps.state == RideTrackState.recording) {
                          return;
                        }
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
  final SyncEngine sync;
  final GpsTracker gps;
  final UpdaterService updater;
  final AppStrings strings;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  final ValueChanged<String> onLangChanged;
  final VoidCallback onLogout;

  const HomeShell({
    super.key,
    required this.api,
    required this.sync,
    required this.gps,
    required this.updater,
    required this.strings,
    required this.themeMode,
    required this.onThemeChanged,
    required this.onLangChanged,
    required this.onLogout,
  });

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _tab = 0;
  int _costsSub = 0;
  String? _bikeId;
  String _lastPurpose = 'personal';
  String _lastMode = 'gps_only';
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
  String _reportMonth = Fmt.thisMonth();
  String _reportDate = Fmt.todayYmd();
  DateTimeRange? _customRange;
  bool _loading = true;
  final Set<String> _revealedDocs = {};

  AppStrings get s => widget.strings;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initLoad();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.sync.flush());
      unawaited(widget.updater.checkForUpdate(manual: false));
    }
  }

  Future<void> _initLoad() async {
    final prefs = await SharedPreferences.getInstance();
    _bikeId = prefs.getString('mb_selected_bike');
    _lastPurpose = prefs.getString('mb_last_purpose') ?? 'personal';
    _lastMode = prefs.getString('mb_last_mode') ?? 'gps_only';
    await widget.sync.refreshCounts();
    await _refreshAll();
  }

  Future<void> _refreshAll() async {
    if (mounted) setState(() => _loading = true);
    final bq =
        _bikeId != null ? '?bike_id=${Uri.encodeComponent(_bikeId!)}' : '';
    final dRes = await widget.api.get('/api/dashboard$bq',
        cacheKey: 'dashboard_${_bikeId ?? 'default'}');
    if (dRes.ok) {
      _dash = dRes.data;
      final sel = _dash?['selected_bike'] as Map?;
      if (sel != null) {
        _bikeId = sel['id']?.toString();
        _lastMode = sel['distance_mode']?.toString() ?? _lastMode;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('mb_selected_bike', _bikeId!);
      }
      final alerts = (_dash?['alerts'] as List?) ?? [];
      await NotificationService.syncAlertSummary(alerts, lang: s.lang);
    }

    if (_bikeId != null) {
      final q = '?bike_id=${Uri.encodeComponent(_bikeId!)}';
      if (_tab == 1) {
        final r = await widget.api.get('/api/history$q&month=$_reportMonth',
            cacheKey: 'history_${_bikeId}_$_reportMonth');
        if (r.ok) _history = (r.data['groups'] as List?) ?? [];
      } else if (_tab == 2) {
        final f =
            await widget.api.get('/api/fuel$q', cacheKey: 'fuel_$_bikeId');
        final m = await widget.api
            .get('/api/maintenance$q', cacheKey: 'maint_$_bikeId');
        if (f.ok) _fuel = f.data;
        if (m.ok) _bills = (m.data['bills'] as List?) ?? [];
      } else if (_tab == 3) {
        String rq = '/api/reports$q&period=$_reportPeriod';
        if (_reportPeriod == 'daily' || _reportPeriod == 'weekly') {
          rq += '&date=$_reportDate';
        } else if (_reportPeriod == 'yearly') {
          rq += '&year=${_reportMonth.substring(0, 4)}';
        } else if (_reportPeriod == 'range' && _customRange != null) {
          rq +=
              '&from=${_customRange!.start.toIso8601String().substring(0, 10)}&to=${_customRange!.end.toIso8601String().substring(0, 10)}';
        } else {
          rq += '&month=$_reportMonth';
        }
        final r = await widget.api.get(rq,
            cacheKey: 'report_${_bikeId}_${_reportPeriod}_$_reportMonth');
        if (r.ok) _report = r.data;
      } else if (_tab == 4) {
        final d =
            await widget.api.get('/api/documents$q', cacheKey: 'docs_$_bikeId');
        final sv =
            await widget.api.get('/api/services$q', cacheKey: 'svcs_$_bikeId');
        final i = await widget.api.get('/api/items', cacheKey: 'items');
        final v = await widget.api.get('/api/vendors', cacheKey: 'vendors');
        if (d.ok) _docs = (d.data['documents'] as List?) ?? [];
        if (sv.ok) _services = (sv.data['services'] as List?) ?? [];
        if (i.ok) _items = (i.data['items'] as List?) ?? [];
        if (v.ok) _vendors = (v.data['vendors'] as List?) ?? [];
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  Map<String, dynamic>? get _selectedBike =>
      _dash?['selected_bike'] as Map<String, dynamic>?;
  num? get _latestOdoM => _dash?['latest_odo_m'] as num?;
  Map<String, dynamic>? get _openRide =>
      _dash?['open_ride'] as Map<String, dynamic>?;
  Map<String, dynamic> get _fuelAnalytics =>
      (_dash?['fuel_analytics'] as Map<String, dynamic>?) ?? {};
  double? get _activeMileageKmpl =>
      (_fuelAnalytics['active_mileage_kmpl'] as num?)?.toDouble();
  int? get _activeFuelPricePaise =>
      (_fuelAnalytics['active_fuel_price_paise'] as num?)?.toInt();

  bool get _isRideActiveOnDevice =>
      widget.gps.state == RideTrackState.recording ||
      widget.gps.state == RideTrackState.acquiring ||
      widget.gps.state == RideTrackState.paused ||
      widget.gps.state == RideTrackState.interrupted;

  Future<void> _launchStartRide({RoutePlannerResult? planned}) async {
    final bike = _selectedBike;
    if (bike == null) return;
    final sel = await openStartRideSheet(
      context,
      widget.api,
      sync: widget.sync,
      bike: bike,
      latestOdoM: _latestOdoM,
      defaultMode: bike['distance_mode']?.toString() ?? _lastMode,
      defaultPurpose: _lastPurpose,
      prefilledDestination: planned?.destinationLabel,
    );
    if (sel == null) return;
    final prefs = await SharedPreferences.getInstance();
    _lastPurpose = sel.purpose;
    _lastMode = sel.distanceMode;
    await prefs.setString('mb_last_purpose', _lastPurpose);
    await prefs.setString('mb_last_mode', _lastMode);

    await widget.gps.startRide(
      targetBikeId: bike['id'].toString(),
      purpose: sel.purpose,
      mode: sel.distanceMode,
      startOdoM: sel.startOdoM,
      startPlace: sel.destination,
      note: sel.note,
      destLat: planned?.destLat,
      destLng: planned?.destLng,
      plannedDistanceM: planned?.plannedDistanceM,
      plannedDurationSec: planned?.plannedDurationSec,
      plannedPolyline: planned?.plannedPolyline,
      existingServerId: sel.serverRideId,
    );
    await _refreshAll();
  }

  Future<void> _launchEndRide() async {
    final bike = _selectedBike;
    final open = _openRide ??
        (widget.gps.localRideId != null
            ? {
                'id': widget.gps.serverRideId ?? widget.gps.localRideId,
                'start_odo_m': null,
                'distance_mode': widget.gps.distanceMode,
              }
            : null);
    if (bike == null || open == null) return;

    final closed = await openEndRideReviewSheet(
      context,
      widget.api,
      sync: widget.sync,
      bike: bike,
      openRide: open,
      gpsDistanceM: widget.gps.distanceM,
      elapsedSec: widget.gps.elapsedSec,
      movingSec: widget.gps.movingSec,
      pausedSec: widget.gps.pausedSec,
      gapCount: widget.gps.gapCount,
      distanceMode:
          open['distance_mode']?.toString() ?? widget.gps.distanceMode,
      mileageKmpl: _activeMileageKmpl,
      fuelPricePaise: _activeFuelPricePaise,
    );
    if (closed) {
      await widget.gps.stopAndFinalize();
      widget.gps.clearClosed();
      await _refreshAll();
    }
  }

  void _openRoutePlanner() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RoutePlannerScreen(
          api: widget.api,
          s: s,
          mileageKmpl: _activeMileageKmpl,
          fuelPricePaise: _activeFuelPricePaise,
          onStartWithRoute: (res) => _launchStartRide(planned: res),
        ),
      ),
    );
  }

  void _handleVoiceParsed(Map<String, dynamic> p) {
    final bike = _selectedBike;
    if (bike == null) return;
    final intent = p['intent']?.toString() ?? 'note';
    if (intent == 'refuel') {
      openFuelSheet(context, widget.api,
          bike: bike,
          latestOdoM: _latestOdoM,
          prefill: p,
          onSaved: _refreshAll);
    } else if (intent == 'maintenance') {
      openMaintSheet(context, widget.api,
          bike: bike, latestOdoM: _latestOdoM, onSaved: _refreshAll);
    } else if (intent == 'ride_close' &&
        (_openRide != null || _isRideActiveOnDevice)) {
      _launchEndRide();
    } else {
      _launchStartRide();
    }
  }

  Future<void> _exportBackupJson() async {
    final res = await widget.api.get('/api/backup/export');
    if (!mounted) return;
    if (!res.ok) {
      showSnack(context, res.error, error: true);
      return;
    }
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/my-bike-backup-${Fmt.todayYmd()}.json');
    await f.writeAsString(const JsonEncoder.withIndent('  ').convert(res.data),
        flush: true);
    await Share.shareXFiles([XFile(f.path)],
        text: 'My Bike Backup JSON (metadata only)');
  }

  Future<void> _openExportSheet() async {
    final rep = _report;
    if (rep == null) return;
    final l = AppLocalizations.of(context);
    final bikeName = _selectedBike?['name']?.toString() ?? 'Bike';
    await showBikeSheet(
      context,
      l.exportReport,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(context);
              ExportService.shareExcel(rep, bikeName, lang: s.lang);
            },
            icon: const Icon(Icons.table_chart_rounded),
            label: Text(l.exportExcel),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              ExportService.printPdf(rep, bikeName, lang: s.lang);
            },
            icon: const Icon(Icons.picture_as_pdf_rounded),
            label: Text(l.exportPdf),
          ),
          const SizedBox(height: 8),
          Text(l.privacyOmitNote,
              style:
                  const TextStyle(fontSize: 12, color: BikeColors.lightMuted)),
        ],
      ),
    );
  }

  Future<void> _openAlertsSheet() async {
    final l = AppLocalizations.of(context);
    final alerts = (_dash?['alerts'] as List?) ?? [];
    await showBikeSheet(
      context,
      '${l.secNotifications} (${alerts.length})',
      alerts.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(24),
              child: Center(child: Text(l.allClearAlerts)))
          : Column(
              children: alerts.map((raw) {
                final a = raw as Map;
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.warning_amber_rounded,
                      color: severityColor('${a['severity']}')),
                  title: Text('${a['title']}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${a['bike_name']} · ${a['subtitle']}'),
                );
              }).toList(),
            ),
    );
  }

  void _openBikePicker() {
    final l = AppLocalizations.of(context);
    final bikes = (_dash?['bikes'] as List?) ?? [];
    showBikeSheet(
      context,
      l.secMyVehicles,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...bikes.map((raw) {
            final b = raw as Map<String, dynamic>;
            final active = b['id'] == _bikeId;
            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: BrandMonogram(letter: '${b['name'] ?? 'B'}'),
              title: Text('${b['name']}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(
                  '${b['distance_mode'] == 'gps_only' ? s.meterUnavailable : (b['reg_number'] ?? '—')}${b['tank_capacity_ml'] != null ? ' · ${(b['tank_capacity_ml'] as num) / 1000} L' : ''}'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.edit_outlined, size: 19),
                    onPressed: () {
                      Navigator.pop(context);
                      openBikeSheet(context, widget.api,
                          existing: b, onSaved: _refreshAll);
                    },
                  ),
                  if (active)
                    const Icon(Icons.check_circle_rounded,
                        color: BikeColors.primary),
                ],
              ),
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
            label: Text(l.addBikeBtn),
          ),
        ],
      ),
    );
  }

  Future<void> _openAddDoc({Map<String, dynamic>? renewFrom}) async {
    final bike = _selectedBike;
    if (bike == null) return;
    final l = AppLocalizations.of(context);
    final typeCtrl =
        ValueNotifier<String>(renewFrom?['doc_type']?.toString() ?? 'PUC');
    final titleCtrl =
        TextEditingController(text: renewFrom?['title']?.toString() ?? '');
    final numCtrl =
        TextEditingController(text: renewFrom?['doc_number']?.toString() ?? '');
    final expCtrl = TextEditingController();
    final costCtrl = TextEditingController(text: '0');
    String? fileKey;
    String? scanMsg;
    bool busy = false;
    final picker = ImagePicker();

    await showBikeSheet(
      context,
      renewFrom != null ? l.renewBtn : l.docsSectionTitle,
      StatefulBuilder(builder: (ctx, setS) {
        Future<void> scanDoc() async {
          final x = await picker.pickImage(
              source: ImageSource.camera, maxWidth: 1400, imageQuality: 80);
          if (x == null) return;
          final f = File(x.path);
          setS(() => scanMsg = l.checkingDots);
          try {
            fileKey = await widget.api
                .uploadFile(f, 'doc', bikeId: bike['id']?.toString());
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
            OutlinedButton.icon(
                onPressed: scanDoc,
                icon: const Icon(Icons.document_scanner_rounded),
                label: Text(l.scanDocExpiry)),
            if (scanMsg != null) ...[
              const SizedBox(height: 8),
              Text(scanMsg!,
                  style: const TextStyle(
                      fontSize: 12,
                      color: BikeColors.primary,
                      fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: 10),
            ValueListenableBuilder<String>(
              valueListenable: typeCtrl,
              builder: (_, val, __) => DropdownButtonFormField<String>(
                value: [
                  'RC',
                  'PUC',
                  'INSURANCE',
                  'LICENSE',
                  'INVOICE',
                  'WARRANTY',
                  'OTHER'
                ].contains(val)
                    ? val
                    : 'OTHER',
                decoration: const InputDecoration(labelText: 'Document Type'),
                items: const [
                  'RC',
                  'PUC',
                  'INSURANCE',
                  'LICENSE',
                  'INVOICE',
                  'WARRANTY',
                  'OTHER'
                ]
                    .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                    .toList(),
                onChanged: (v) => typeCtrl.value = v ?? 'OTHER',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(labelText: 'Title *')),
            const SizedBox(height: 10),
            TextField(
                controller: numCtrl,
                decoration:
                    const InputDecoration(labelText: 'Document No. (masked)')),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: expCtrl,
                  readOnly: true,
                  decoration: const InputDecoration(labelText: 'Expiry Date'),
                  onTap: () async {
                    final d = await showDatePicker(
                        context: ctx,
                        initialDate:
                            DateTime.now().add(const Duration(days: 180)),
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2045));
                    if (d != null)
                      expCtrl.text = d.toIso8601String().substring(0, 10);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                  child: TextField(
                      controller: costCtrl,
                      keyboardType: TextInputType.number,
                      decoration:
                          const InputDecoration(labelText: 'Cost (₹)'))),
            ]),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      setS(() => busy = true);
                      final r = await widget.api
                          .send('POST', '/api/documents', body: {
                        'bike_id': bike['id'],
                        'doc_type': typeCtrl.value,
                        'title': titleCtrl.text.trim().isEmpty
                            ? typeCtrl.value
                            : titleCtrl.text.trim(),
                        'doc_number': numCtrl.text.trim(),
                        'expiry_date': expCtrl.text.trim().isEmpty
                            ? null
                            : expCtrl.text.trim(),
                        'cost':
                            AppStrings.normalizeDigits(costCtrl.text.trim()),
                        'file_key': fileKey,
                        'renew_from_id': renewFrom?['id'],
                      });
                      if (!ctx.mounted) return;
                      if (r.ok) {
                        Navigator.pop(ctx);
                        _refreshAll();
                        showSnack(context, l.savedMsg);
                      } else {
                        setS(() => busy = false);
                        showSnack(ctx, r.error, error: true);
                      }
                    },
              child: Text(busy ? l.savingDots : l.saveDocument),
            ),
          ],
        );
      }),
    );
  }

  Future<void> _openAddService() async {
    final bike = _selectedBike;
    if (bike == null) return;
    final l = AppLocalizations.of(context);
    final titleCtrl = TextEditingController();
    final dateCtrl = TextEditingController();
    final kmCtrl = TextEditingController();
    final intDaysCtrl = TextEditingController();
    final intKmCtrl = TextEditingController();
    bool busy = false;

    await showBikeSheet(
      context,
      l.serviceScheduleTitle,
      StatefulBuilder(builder: (ctx, setS) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
                controller: titleCtrl,
                decoration: InputDecoration(
                    labelText:
                        s.isMr ? 'सर्व्हिसचे नाव *' : 'Service Title *')),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: dateCtrl,
                  readOnly: true,
                  decoration: InputDecoration(
                      labelText: s.isMr ? 'अंतिम तारीख' : 'Due Date'),
                  onTap: () async {
                    final d = await showDatePicker(
                        context: ctx,
                        initialDate:
                            DateTime.now().add(const Duration(days: 30)),
                        firstDate: DateTime.now(),
                        lastDate: DateTime(2035));
                    if (d != null) {
                      dateCtrl.text = d.toIso8601String().substring(0, 10);
                    }
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                  child: TextField(
                      controller: kmCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                          labelText:
                              s.isMr ? 'ओडोमीटर (km)' : 'Due Odo (km)'))),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                  child: TextField(
                      controller: intDaysCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                          labelText: s.isMr ? 'दर दिवस' : 'Repeat Days'))),
              const SizedBox(width: 10),
              Expanded(
                  child: TextField(
                      controller: intKmCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                          labelText: s.isMr ? 'दर km' : 'Repeat km'))),
            ]),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (titleCtrl.text.trim().isEmpty) return;
                      setS(() => busy = true);
                      final r =
                          await widget.api.send('POST', '/api/services', body: {
                        'bike_id': bike['id'],
                        'title': titleCtrl.text.trim(),
                        'due_date': dateCtrl.text.trim().isEmpty
                            ? null
                            : dateCtrl.text.trim(),
                        'due_odo_km': kmCtrl.text.trim().isEmpty
                            ? null
                            : AppStrings.normalizeDigits(kmCtrl.text.trim()),
                        'interval_days': intDaysCtrl.text.trim().isEmpty
                            ? null
                            : AppStrings.normalizeDigits(
                                intDaysCtrl.text.trim()),
                        'interval_km': intKmCtrl.text.trim().isEmpty
                            ? null
                            : AppStrings.normalizeDigits(intKmCtrl.text.trim()),
                      });
                      if (!ctx.mounted) return;
                      if (r.ok) {
                        Navigator.pop(ctx);
                        _refreshAll();
                        showSnack(context, l.savedMsg);
                      } else {
                        setS(() => busy = false);
                        showSnack(ctx, r.error, error: true);
                      }
                    },
              child: Text(busy ? l.savingDots : l.saveReminder),
            ),
          ],
        );
      }),
    );
  }

  String _syncBadgeLabel() {
    if (widget.sync.attentionCount > 0)
      return '${s.needsAttention} (${widget.sync.attentionCount})';
    if (widget.sync.pendingCount > 0)
      return '${s.syncPending} (${widget.sync.pendingCount})';
    if (widget.api.isOffline) return s.savedOnPhone;
    return s.synced;
  }

  @override
  Widget build(BuildContext context) {
    final isSystemDark = Theme.of(context).brightness == Brightness.dark;
    final activeRidePresent = _openRide != null || _isRideActiveOnDevice;
    final activeDark = (_tab == 0 && activeRidePresent) || isSystemDark;
    final bg = activeDark ? BikeColors.darkBg : BikeColors.lightBg;
    final fg = activeDark ? BikeColors.darkText : BikeColors.lightText;
    final surface =
        activeDark ? BikeColors.darkSurface : BikeColors.lightSurface;
    final border = activeDark ? BikeColors.darkBorder : BikeColors.lightBorder;
    final alertCount = (_dash?['alert_count'] as num?)?.toInt() ?? 0;
    final bike = _selectedBike;

    return Theme(
      data: activeDark ? BikeTheme.dark() : BikeTheme.light(),
      child: Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          backgroundColor: bg,
          titleSpacing: 16,
          title: GestureDetector(
            onTap: _openBikePicker,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                BrandMonogram(letter: bike?['name']?.toString() ?? 'M'),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    bike?['name']?.toString() ?? 'My Bike',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 18.5, fontWeight: FontWeight.w800, color: fg),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.keyboard_arrow_down_rounded, color: fg, size: 22),
              ],
            ),
          ),
          actions: [
            if (_tab == 3)
              IconButton(
                  icon: Icon(Icons.download_rounded, color: fg),
                  onPressed: _openExportSheet),
            IconButton(
              tooltip: AppLocalizations.of(context).settingsTitle,
              icon: Icon(Icons.settings_outlined, color: fg),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => SettingsScreen(
                    api: widget.api,
                    sync: widget.sync,
                    updater: widget.updater,
                    bikeId: _bikeId,
                    lang: s.lang,
                    themeMode: widget.themeMode,
                    isRideActive: _isRideActiveOnDevice,
                    onLangChanged: widget.onLangChanged,
                    onThemeChanged: widget.onThemeChanged,
                    onManageVehicles: _openBikePicker,
                    onExportBackup: _exportBackupJson,
                    onLogout: widget.onLogout,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: Stack(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                        color: surface,
                        shape: BoxShape.circle,
                        border: Border.all(color: border)),
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      icon: Icon(Icons.notifications_none_rounded,
                          color: fg, size: 22),
                      onPressed: _openAlertsSheet,
                    ),
                  ),
                  if (alertCount > 0)
                    Positioned(
                      right: 10,
                      top: 9,
                      child: Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                              color: BikeColors.danger,
                              shape: BoxShape.circle)),
                    ),
                ],
              ),
            ),
          ],
        ),
        body: ListenableBuilder(
          listenable:
              Listenable.merge([widget.gps, widget.sync, widget.updater]),
          builder: (context, _) {
            return RefreshIndicator(
              onRefresh: _refreshAll,
              child: _loading && _dash == null
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 26),
                      children: [
                        if (widget.updater.whatsNewBanner != null)
                          Card(
                            margin: const EdgeInsets.only(bottom: 12),
                            child: ListTile(
                              leading: const Icon(Icons.check_circle_rounded,
                                  color: BikeColors.success),
                              title: Text(widget.updater.whatsNewBanner!,
                                  style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700)),
                              trailing: IconButton(
                                  icon: const Icon(Icons.close_rounded),
                                  onPressed: widget.updater.dismissWhatsNew),
                            ),
                          ),
                        ..._buildTabBody(activeDark),
                      ],
                    ),
            );
          },
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          backgroundColor: surface,
          indicatorColor: activeDark
              ? BikeColors.darkEndRideBg.withValues(alpha: 0.22)
              : BikeColors.primarySoft,
          onDestinationSelected: (i) {
            HapticFeedback.selectionClick();
            setState(() => _tab = i);
            _refreshAll();
          },
          destinations: [
            NavigationDestination(
                icon: const Icon(Icons.home_outlined),
                selectedIcon: const Icon(Icons.home_rounded),
                label: s.tabHome),
            NavigationDestination(
                icon: const Icon(Icons.route_outlined),
                selectedIcon: const Icon(Icons.route_rounded),
                label: s.tabTrips),
            NavigationDestination(
                icon: const Icon(Icons.local_gas_station_outlined),
                selectedIcon: const Icon(Icons.local_gas_station_rounded),
                label: s.tabCosts),
            NavigationDestination(
                icon: const Icon(Icons.bar_chart_outlined),
                selectedIcon: const Icon(Icons.bar_chart_rounded),
                label: s.tabReports),
            NavigationDestination(
                icon: const Icon(Icons.more_horiz_rounded),
                selectedIcon: const Icon(Icons.more_horiz_rounded),
                label: s.tabMore),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildTabBody(bool activeDark) {
    if (_selectedBike == null) {
      return [
        const SizedBox(height: 44),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const BikeHeroArtwork(width: 170, height: 118),
                const SizedBox(height: 16),
                Text(AppLocalizations.of(context).addBikeTitle,
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(AppLocalizations.of(context).addBikeSub,
                    textAlign: TextAlign.center),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: () =>
                      openBikeSheet(context, widget.api, onSaved: _refreshAll),
                  icon: const Icon(Icons.add_rounded),
                  label: Text(AppLocalizations.of(context).addBikeBtn),
                ),
              ],
            ),
          ),
        ),
      ];
    }
    switch (_tab) {
      case 0:
        return (_openRide != null || _isRideActiveOnDevice)
            ? _buildActiveRideHome()
            : _buildParkedHome();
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

  // ---------- HOME (PARKED) ----------
  List<Widget> _buildParkedHome() {
    final bike = _selectedBike!;
    final fa = _fuelAnalytics;
    final latestReading = _dash?['latest_reading'] as Map?;
    final isMeterOff = bike['distance_mode'] == 'gps_only' ||
        bike['meter_working'] == 0 ||
        _latestOdoM == null;
    final pct = (fa['estimated_fuel_percent'] as num?)?.toDouble();
    final capL = bike['tank_capacity_ml'] != null
        ? Fmt.litresShort(bike['tank_capacity_ml'])
        : null;
    final leftL = fa['estimated_fuel_ml'] != null
        ? Fmt.litresShort(fa['estimated_fuel_ml'])
        : null;
    final mileageVal = fa['active_mileage_kmpl'] != null
        ? (fa['active_mileage_kmpl'] as num).toStringAsFixed(1)
        : null;
    final bikeAlerts = (_dash?['bike_alerts'] as List?) ?? [];
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final syncLabel = _syncBadgeLabel();

    return [
      // Hero Status Card
      Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? const [Color(0xFF152036), Color(0xFF0F182A)]
                : const [BikeColors.lightHeroStart, BikeColors.lightHeroEnd],
          ),
          border: Border.all(
              color: isDark ? BikeColors.darkBorder : const Color(0xFFD5E2F7)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    StatusBadge(
                      label: syncLabel,
                      icon: widget.sync.pendingCount > 0
                          ? Icons.sync_rounded
                          : Icons.cloud_done_outlined,
                      color: widget.sync.attentionCount > 0
                          ? BikeColors.danger
                          : (widget.sync.pendingCount > 0
                              ? BikeColors.warning
                              : BikeColors.success),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  if (isMeterOff) ...[
                    Text(s.meterUnavailable,
                        style: const TextStyle(
                            fontSize: 23, fontWeight: FontWeight.w800)),
                    if (_dash?['virtual_odo_m'] != null)
                      Text(
                          '${s.gpsEstimate}: ${Fmt.km(_dash?['virtual_odo_m'])} km',
                          style: TextStyle(
                              fontSize: 12.5,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant)),
                  ] else ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Flexible(
                          child: Text(Fmt.km(_latestOdoM),
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 36,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.6,
                                  fontFeatures: [
                                    FontFeature.tabularFigures()
                                  ])),
                        ),
                        const SizedBox(width: 4),
                        const Text('km',
                            style: TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w600)),
                      ],
                    ),
                    Text(
                        Fmt.todayRelativeTime(
                            latestReading?['reading_at']?.toString()),
                        style: TextStyle(
                            fontSize: 12.5,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant)),
                  ],
                ],
              ),
            ),
            const BikeHeroArtwork(width: 118, height: 84),
          ],
        ),
      ),
      const SizedBox(height: 16),

      // Dominant Start Ride Primary Action (56 dp)
      SizedBox(
        height: 56,
        child: FilledButton.icon(
          onPressed: () => _launchStartRide(),
          icon: const Icon(Icons.play_arrow_rounded, size: 26),
          label: Text(s.startRide,
              style:
                  const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        ),
      ),
      const SizedBox(height: 10),

      // Secondary quick actions: Plan route | Add fuel
      Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 50,
              child: OutlinedButton.icon(
                onPressed: _openRoutePlanner,
                icon: const Icon(Icons.alt_route_rounded, size: 20),
                label: Text(s.planRoute),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SizedBox(
              height: 50,
              child: OutlinedButton.icon(
                onPressed: () => openFuelSheet(context, widget.api,
                    bike: bike, latestOdoM: _latestOdoM, onSaved: _refreshAll),
                icon: const Icon(Icons.local_gas_station_outlined, size: 20),
                label: Text(s.addFuel),
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),

      // Today KPIs (distance, est fuel cost, net earnings)
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                      child: _kpiTile(
                          s.todayDistance,
                          '${Fmt.km(_dash?['today_completed_m'])} km',
                          BikeColors.primary)),
                  Expanded(
                      child: _kpiTile(
                          s.estFuelCost,
                          Fmt.rsShort(_dash?['today_est_fuel_paise']),
                          BikeColors.warning)),
                  Expanded(
                      child: _kpiTile(
                          s.netEarnings,
                          Fmt.rsShort(_dash?['today_net_earnings_paise']),
                          BikeColors.success)),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(height: 1),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                      '${s.mileage}: ${mileageVal != null ? '$mileageVal km/L' : s.setMileage}',
                      style: const TextStyle(
                          fontSize: 13.5, fontWeight: FontWeight.w700)),
                  Text(
                      leftL != null
                          ? '$leftL${capL != null ? ' / $capL' : ''} L'
                          : s.gpsEstimate,
                      style: const TextStyle(fontSize: 13)),
                ],
              ),
              if (pct != null) ...[
                const SizedBox(height: 8),
                SegmentedFuelBar(percent: pct, segments: 12),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: 10),
      OutlinedButton.icon(
        onPressed: () => openOfferCalculatorSheet(context,
            mileageKmpl: _activeMileageKmpl,
            fuelPricePaise: _activeFuelPricePaise),
        icon: const Icon(Icons.calculate_outlined),
        label: Text(s.offerCalc),
      ),
      const SizedBox(height: 16),

      // Service warnings below ride actions
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(s.comingUp,
              style:
                  const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          TextButton(
              onPressed: () {
                setState(() => _tab = 4);
                _refreshAll();
              },
              child: Text(AppLocalizations.of(context).viewAll)),
        ],
      ),
      if (bikeAlerts.isEmpty)
        Card(
          child: ListTile(
            leading: const Icon(Icons.check_circle_outline_rounded,
                color: BikeColors.success),
            title: Text(AppLocalizations.of(context).allCaughtUp,
                style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(AppLocalizations.of(context).manageServicesDocs),
            onTap: () {
              setState(() => _tab = 4);
              _refreshAll();
            },
          ),
        )
      else
        ...bikeAlerts.take(2).map((raw) {
          final a = raw as Map;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: ListTile(
                leading: Icon(
                    a['kind'] == 'document'
                        ? Icons.description_outlined
                        : Icons.build_outlined,
                    color: severityColor('${a['severity']}')),
                title: Text('${a['title']}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${a['subtitle']}'),
                onTap: () {
                  setState(() => _tab = 4);
                  _refreshAll();
                },
              ),
            ),
          );
        }),
      if (widget.updater.state == UpdaterState.available &&
          widget.updater.availableUpdate != null) ...[
        const SizedBox(height: 10),
        Card(
          child: ListTile(
            leading: const Icon(Icons.system_update_rounded,
                color: BikeColors.primary),
            title: Text(
                '${AppLocalizations.of(context).appUpdates}: v${widget.updater.availableUpdate!.versionName}',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(AppLocalizations.of(context).tapUpdatesHint),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () {
              setState(() => _tab = 4);
              _refreshAll();
            },
          ),
        ),
      ],
    ];
  }

  Widget _kpiTile(String label, String val, Color accent) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 12,
                  color: BikeColors.lightMuted,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(val,
              style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: accent,
                  fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      );

  // ---------- ACTIVE RIDE COCKPIT (Live Google Map + Controls) ----------
  List<Widget> _buildActiveRideHome() {
    final bike = _selectedBike!;
    final open = _openRide;
    final rideId = open?['id']?.toString() ??
        widget.gps.serverRideId ??
        widget.gps.localRideId ??
        '';
    final isPaused = widget.gps.state == RideTrackState.paused;
    final isInterrupted = widget.gps.state == RideTrackState.interrupted;
    final spdKmh = widget.gps.lastSpeedMps != null
        ? (widget.gps.lastSpeedMps! * 3.6).round()
        : 0;
    final plannedPoly = open?['planned_polyline']?.toString() ?? '';
    final plannedPts = plannedPoly.isNotEmpty
        ? BikeCalc.decodePolyline(plannedPoly)
        : const <({double lat, double lng})>[];

    return [
      if (isInterrupted)
        Card(
          margin: const EdgeInsets.only(bottom: 10),
          color: BikeColors.warningSoft,
          child: ListTile(
            leading: const Icon(Icons.warning_amber_rounded,
                color: BikeColors.warning),
            title: const Text('Ride interrupted — resume or finish',
                style: TextStyle(
                    fontWeight: FontWeight.w800, color: BikeColors.lightText)),
            subtitle: Text(
                '${Fmt.km2(widget.gps.distanceM)} km saved locally on phone.',
                style: const TextStyle(color: BikeColors.lightText)),
          ),
        ),
      LiveRideMapCard(
        recordedSegments: widget.gps.segments,
        plannedPath: plannedPts,
        currentLat: widget.gps.lastLat,
        currentLng: widget.gps.lastLng,
        badgeLabel: isPaused
            ? s.ridePaused
            : (widget.gps.gpsQuality == 'denied' ? s.gpsDenied : s.rideActive),
        isPaused: isPaused || isInterrupted,
        height: 245,
      ),
      const SizedBox(height: 12),

      // Glanceable live metrics card
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.liveKm,
                          style: const TextStyle(
                              color: BikeColors.darkMuted, fontSize: 12.5)),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(Fmt.km2(widget.gps.distanceM),
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 38,
                                  fontWeight: FontWeight.w800,
                                  fontFeatures: [
                                    FontFeature.tabularFigures()
                                  ])),
                          const SizedBox(width: 4),
                          const Text('km',
                              style: TextStyle(
                                  color: BikeColors.darkMuted, fontSize: 15)),
                        ],
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(s.elapsedTime,
                          style: const TextStyle(
                              color: BikeColors.darkMuted, fontSize: 12.5)),
                      Text(Fmt.duration(widget.gps.elapsedSec),
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              fontFeatures: [FontFeature.tabularFigures()])),
                      Text(
                          '${s.movingTime}: ${Fmt.duration(widget.gps.movingSec)} · $spdKmh km/h',
                          style: const TextStyle(
                              color: BikeColors.darkMuted, fontSize: 12)),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  StatusBadge(
                    label: widget.gps.gpsQuality == 'good'
                        ? s.gpsGood
                        : (widget.gps.gpsQuality == 'denied'
                            ? s.gpsDenied
                            : s.gpsWeak),
                    color: widget.gps.gpsQuality == 'good'
                        ? BikeColors.activeGreen
                        : Colors.amber,
                  ),
                  if (widget.gps.gapCount > 0)
                    StatusBadge(
                        label: '${s.gapWarning}: ${widget.gps.gapCount}',
                        color: Colors.amber),
                  if (widget.api.isOffline)
                    StatusBadge(
                        label: s.offlineMode, color: Colors.orangeAccent),
                ],
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),

      // Fixed-height Pause/Resume & End ride controls (56 dp touch targets)
      Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 56,
              child: OutlinedButton.icon(
                onPressed: (isPaused || isInterrupted)
                    ? widget.gps.resume
                    : widget.gps.pause,
                icon: Icon((isPaused || isInterrupted)
                    ? Icons.play_arrow_rounded
                    : Icons.pause_rounded),
                label:
                    Text((isPaused || isInterrupted) ? s.resume : s.pauseRide),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SizedBox(
              height: 56,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: BikeColors.darkEndRideBg,
                    foregroundColor: BikeColors.darkEndRideFg),
                onPressed: _launchEndRide,
                icon: const Icon(Icons.stop_rounded),
                label: Text(s.endRide,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w800)),
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),

      // Secondary actions when stopped
      Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.center,
        children: [
          OutlinedButton.icon(
            onPressed: () => openAddStopSheet(context, widget.api,
                rideId: rideId,
                lat: widget.gps.lastLat,
                lng: widget.gps.lastLng,
                onSaved: _refreshAll),
            icon: const Icon(Icons.add_location_alt_outlined, size: 18),
            label: Text(s.addStop),
          ),
          OutlinedButton.icon(
            onPressed: () => openFuelSheet(context, widget.api,
                bike: bike, latestOdoM: _latestOdoM, onSaved: _refreshAll),
            icon: const Icon(Icons.local_gas_station_outlined, size: 18),
            label: Text(s.addFuel),
          ),
          OutlinedButton.icon(
            onPressed: () => openExpenseSheet(context, widget.api,
                rideId: rideId, onSaved: _refreshAll),
            icon: const Icon(Icons.receipt_long_outlined, size: 18),
            label: Text(s.addExpense),
          ),
          OutlinedButton.icon(
            onPressed: () => openJobSheet(context, widget.api,
                rideId: rideId,
                mileageKmpl: _activeMileageKmpl,
                fuelPricePaise: _activeFuelPricePaise,
                onSaved: _refreshAll),
            icon: const Icon(Icons.payments_outlined, size: 18),
            label: Text(s.addJob),
          ),
        ],
      ),
    ];
  }

  // ---------- TRIPS TAB ----------
  List<Widget> _buildTripsTab() {
    final l = AppLocalizations.of(context);
    if (_history.isEmpty) {
      return [
        Card(
            child: Padding(
                padding: const EdgeInsets.all(28),
                child: Center(child: Text(l.noTripsYet))))
      ];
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
              Text(Fmt.date(grp['date']?.toString()),
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              Text('${Fmt.km(grp['total_distance_m'])} km',
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, color: BikeColors.primary)),
            ],
          ),
        ),
        ...items.map((rawIt) {
          final it = rawIt as Map<String, dynamic>;
          if (it['kind'] == 'ride') {
            final src = it['distance_source']?.toString() ?? 'odo';
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  leading: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                        color: BikeColors.primarySoft,
                        borderRadius: BorderRadius.circular(12)),
                    child: const Icon(Icons.route_rounded,
                        color: BikeColors.primary, size: 20),
                  ),
                  title: Text(
                      '${it['ride_purpose'] ?? 'personal'} · ${it['start_place'] ?? (s.isMr ? 'फेरी' : 'Ride')}${it['end_place'] != null ? ' → ${it['end_place']}' : ''}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                      '${it['start_odo_m'] != null ? '${Fmt.km(it['start_odo_m'])} → ${Fmt.km(it['end_odo_m'])} km' : 'GPS'} · $src'),
                  trailing: Text(
                      it['distance_m'] != null
                          ? '${Fmt.km2(it['distance_m'])} km'
                          : s.rideActive,
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => TripDetailScreen(
                          api: widget.api,
                          rideId: '${it['id']}',
                          initialRide: it,
                          onChanged: _refreshAll),
                    ),
                  ),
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
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                          color: BikeColors.warningSoft,
                          borderRadius: BorderRadius.circular(12)),
                      child: const Icon(Icons.local_gas_station_outlined,
                          color: BikeColors.warning, size: 20)),
                  title: Text(
                      '${s.isMr ? 'पेट्रोल' : 'Fuel'} · ${Fmt.litres(it['qty_ml'])} L',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                      '${it['pump_name'] ?? (s.isMr ? 'पंप' : 'Pump')} · ${it['odo_m'] != null ? 'ODO ${Fmt.km(it['odo_m'])} km' : s.meterUnavailable}'),
                  trailing: Text(Fmt.rsShort(it['amount_paise']),
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            );
          }
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: ListTile(
                leading: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                        color: BikeColors.danger.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12)),
                    child: const Icon(Icons.receipt_long_outlined,
                        color: BikeColors.danger, size: 20)),
                title: Text(
                    '${it['vendor_name'] ?? it['category'] ?? l.tabCosts}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${it['note'] ?? it['kind']}'),
                trailing: Text(
                    Fmt.rsShort(it['total_paise'] ?? it['amount_paise']),
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          );
        }),
      ];
    }).toList();
  }

  // ---------- COSTS TAB ----------
  List<Widget> _buildCostsTab() {
    final l = AppLocalizations.of(context);
    final bike = _selectedBike!;
    return [
      Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
            color: Theme.of(context).brightness == Brightness.dark
                ? BikeColors.darkSurface
                : BikeColors.lightSurfaceAlt,
            borderRadius: BorderRadius.circular(14)),
        child: Row(
          children: [
            _SegPill(
                label: s.isMr ? 'पेट्रोल' : 'Petrol',
                active: _costsSub == 0,
                onTap: () => setState(() => _costsSub = 0)),
            _SegPill(
                label: l.maintenanceLabel,
                active: _costsSub == 1,
                onTap: () => setState(() => _costsSub = 1)),
          ],
        ),
      ),
      const SizedBox(height: 10),
      OutlinedButton.icon(
        onPressed: () => openOfferCalculatorSheet(context,
            mileageKmpl: _activeMileageKmpl,
            fuelPricePaise: _activeFuelPricePaise),
        icon: const Icon(Icons.calculate_outlined),
        label: Text(s.offerCalc),
      ),
      const SizedBox(height: 10),
      if (_costsSub == 0) ...[
        FilledButton.icon(
          onPressed: () => openFuelSheet(context, widget.api,
              bike: bike, latestOdoM: _latestOdoM, onSaved: _refreshAll),
          icon: const Icon(Icons.add_rounded),
          label: Text(s.addFuel),
        ),
        const SizedBox(height: 12),
        ...((_fuel?['fuel_logs'] as List?) ?? []).map((raw) {
          final f = raw as Map;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: ListTile(
                leading: const Icon(Icons.local_gas_station_outlined,
                    color: BikeColors.warning),
                title: Row(children: [
                  Text(Fmt.date(f['business_date']?.toString()),
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  if (f['is_full_tank'] == 1) ...[
                    const SizedBox(width: 6),
                    StatusBadge(
                        label: l.fullTankTitle,
                        color: BikeColors.primary,
                        bg: BikeColors.primarySoft)
                  ],
                ]),
                subtitle: Text(
                    '${Fmt.litres(f['qty_ml'])} L × ${Fmt.rs(f['rate_paise'])} · ${f['odo_m'] != null ? '${Fmt.km(f['odo_m'])} km' : s.meterUnavailable}'),
                trailing: Text(Fmt.rsShort(f['amount_paise']),
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          );
        }),
      ] else ...[
        FilledButton.icon(
          onPressed: () => openMaintSheet(context, widget.api,
              bike: bike, latestOdoM: _latestOdoM, onSaved: _refreshAll),
          icon: const Icon(Icons.add_rounded),
          label: Text(l.addPartMaint),
        ),
        const SizedBox(height: 12),
        ..._bills.map((raw) {
          final b = raw as Map;
          final items = (b['items'] as List?) ?? [];
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: ListTile(
                leading:
                    const Icon(Icons.build_outlined, color: BikeColors.danger),
                title: Text('${b['vendor_name'] ?? l.maintenanceLabel}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                    '${Fmt.date(b['business_date']?.toString())} · ${items.map((x) => x['item_name']).join(', ')}'),
                trailing: Text(Fmt.rsShort(b['total_paise']),
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          );
        }),
      ],
    ];
  }

  // ---------- REPORTS TAB ----------
  List<Widget> _buildReportsTab() {
    final st = (_report?['summary'] as Map?) ?? {};
    final daily = (_report?['daily'] as List?) ?? [];
    final buckets = [0.0, 0.0, 0.0, 0.0, 0.0];
    for (final raw in daily) {
      final d = raw as Map;
      final ds = '${d['date'] ?? ''}';
      final km = ((d['distance_m'] as num?) ?? 0) / 1000.0;
      if (ds.length >= 10) {
        final day = int.tryParse(ds.substring(8, 10)) ?? 1;
        final idx = day <= 7
            ? 0
            : (day <= 14 ? 1 : (day <= 21 ? 2 : (day <= 28 ? 3 : 4)));
        buckets[idx] += km;
      }
    }

    return [
      Wrap(
        spacing: 6,
        children: ['daily', 'weekly', 'monthly', 'yearly', 'range'].map((p) {
          return ChoiceChip(
            label: Text(p[0].toUpperCase() + p.substring(1)),
            selected: _reportPeriod == p,
            onSelected: (_) async {
              if (p == 'range') {
                final picked = await showDateRangePicker(
                    context: context,
                    firstDate: DateTime(2024),
                    lastDate: DateTime.now().add(const Duration(days: 30)));
                if (picked != null) {
                  setState(() {
                    _reportPeriod = 'range';
                    _customRange = picked;
                  });
                  _refreshAll();
                }
              } else {
                setState(() => _reportPeriod = p);
                _refreshAll();
              }
            },
          );
        }).toList(),
      ),
      const SizedBox(height: 8),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
              icon: const Icon(Icons.chevron_left_rounded),
              onPressed: () {
                setState(() => _reportMonth = Fmt.shiftMonth(_reportMonth, -1));
                _refreshAll();
              }),
          Text(Fmt.monthTitle(_reportMonth),
              style:
                  const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
          IconButton(
              icon: const Icon(Icons.chevron_right_rounded),
              onPressed: () {
                setState(() => _reportMonth = Fmt.shiftMonth(_reportMonth, 1));
                _refreshAll();
              }),
        ],
      ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${Fmt.km(st['total_distance_m'])} km',
                  style: const TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w800,
                      fontFeatures: [FontFeature.tabularFigures()])),
              Text(
                  'Personal ${Fmt.km(st['personal_distance_m'])} km · Work ${Fmt.km(st['work_distance_m'])} km · ${st['total_rides'] ?? 0} rides'),
              const SizedBox(height: 14),
              WeeklyDistanceChart(
                  values: buckets,
                  labels: const ['1–7', '8–14', '15–21', '22–28', '29–31']),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              _rowKv('Gross work receipts', Fmt.rs(st['gross_receipts_paise'])),
              _rowKv('Platform deductions', Fmt.rs(st['deductions_paise'])),
              _rowKv('Est. fuel used', Fmt.rs(st['est_fuel_used_paise'])),
              _rowKv('Net work earnings', Fmt.rs(st['net_earnings_paise'])),
              _rowKv(
                  '₹ / work km',
                  st['earn_per_work_km_paise'] != null
                      ? Fmt.rs(st['earn_per_work_km_paise'])
                      : '—'),
              _rowKv(
                  '₹ / paid km',
                  st['earn_per_paid_km_paise'] != null
                      ? Fmt.rs(st['earn_per_paid_km_paise'])
                      : '—'),
              _rowKv(
                  '₹ / work hour',
                  st['earn_per_work_hour_paise'] != null
                      ? Fmt.rs(st['earn_per_work_hour_paise'])
                      : '—'),
              const Divider(height: 16),
              _rowKv('Actual petrol purchased',
                  '${Fmt.rs(st['total_fuel_paise'])} (${Fmt.litres(st['total_fuel_ml'])} L)'),
              _rowKv(
                  'Maintenance + ride exp.',
                  Fmt.rs((st['total_maint_paise'] as num? ?? 0) +
                      (st['total_ride_exp_paise'] as num? ?? 0))),
              _rowKv('Total spent', Fmt.rs(st['total_spend_paise']),
                  bold: true),
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),
      FilledButton.icon(
          onPressed: _openExportSheet,
          icon: const Icon(Icons.file_download_outlined),
          label: Text(AppLocalizations.of(context).exportReport)),
    ];
  }

  Widget _rowKv(String k, String v, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(k,
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: bold ? FontWeight.w800 : FontWeight.w500)),
            Text(v,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: bold ? FontWeight.w800 : FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()])),
          ],
        ),
      );

  // ---------- MORE TAB ----------
  List<Widget> _buildMoreTab() {
    final l = AppLocalizations.of(context);
    final ai = (_dash?['ai'] as Map?) ?? {};
    final currentDocs = _docs.where((d) => d['is_current'] == 1).toList();

    return [
      Card(
        child: ListTile(
          leading:
              const Icon(Icons.settings_rounded, color: BikeColors.primary),
          title: Text(l.settingsTitle,
              style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text(
              s.isMr
                  ? 'भाषा, थीम, API, AI, बॅकअप आणि अपडेट्स'
                  : 'Language, Theme, API, AI, Backup & Updates',
              style: const TextStyle(fontSize: 12.5)),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => SettingsScreen(
                api: widget.api,
                sync: widget.sync,
                updater: widget.updater,
                bikeId: _bikeId,
                lang: s.lang,
                themeMode: widget.themeMode,
                isRideActive: _isRideActiveOnDevice,
                onLangChanged: widget.onLangChanged,
                onThemeChanged: widget.onThemeChanged,
                onManageVehicles: _openBikePicker,
                onExportBackup: _exportBackupJson,
                onLogout: widget.onLogout,
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 10),
      Card(
        child: ListTile(
          leading:
              const Icon(Icons.vpn_key_outlined, color: BikeColors.primary),
          title: Text(l.secApiIntegrations,
              style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(
              s.isMr
                  ? 'Claude, Maps, Routes, Places की सुरक्षितपणे जोडा'
                  : 'Manage Claude, Maps, Routes & Places keys securely',
              style: const TextStyle(fontSize: 12)),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => ApiIntegrationsScreen(api: widget.api)),
          ),
        ),
      ),
      const SizedBox(height: 10),
      Card(
        child: ListTile(
          leading: const Icon(Icons.auto_awesome_outlined,
              color: BikeColors.primary),
          title: Text(l.secAiAssistant,
              style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(
              s.isMr
                  ? 'खर्च, मायलेज, नफा आणि सर्व्हिस विश्लेषण'
                  : 'Expense, mileage, profit & maintenance insights',
              style: const TextStyle(fontSize: 12)),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) =>
                    AiAssistantScreen(api: widget.api, bikeId: _bikeId)),
          ),
        ),
      ),
      const SizedBox(height: 12),
      AppUpdatesCard(
          updater: widget.updater, s: s, isRideActive: _isRideActiveOnDevice),
      const SizedBox(height: 12),
      Card(
        child: ListTile(
          leading: const Icon(Icons.sync_rounded, color: BikeColors.primary),
          title: Text('${l.syncStatusLabel}: ${_syncBadgeLabel()}',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(
              '${widget.sync.pendingCount} ${l.pendingCountLabel} · ${widget.sync.attentionCount} ${l.needsAttention}'),
          trailing: TextButton(
              onPressed: () => widget.sync.flush(force: true),
              child: Text(l.syncNow)),
        ),
      ),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(l.languageLabel,
                style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'mr', label: Text('मराठी')),
                ButtonSegment(value: 'en', label: Text('English')),
              ],
              selected: {s.lang},
              onSelectionChanged: (v) => widget.onLangChanged(v.first),
            ),
            const SizedBox(height: 14),
            Text(l.themeLabel,
                style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            SegmentedButton<ThemeMode>(
              segments: [
                ButtonSegment(
                    value: ThemeMode.light, label: Text(l.themeLight)),
                ButtonSegment(value: ThemeMode.dark, label: Text(l.themeDark)),
                ButtonSegment(
                    value: ThemeMode.system, label: Text(l.themeSystem)),
              ],
              selected: {widget.themeMode},
              onSelectionChanged: (v) => widget.onThemeChanged(v.first),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(l.docsSectionTitle,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w800)),
                TextButton.icon(
                    onPressed: () => _openAddDoc(),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(l.add)),
              ],
            ),
            if (currentDocs.isEmpty)
              Text(l.docsMaskedHint,
                  style: const TextStyle(
                      fontSize: 12.5, color: BikeColors.lightMuted))
            else
              ...currentDocs.map((raw) {
                final d = raw as Map<String, dynamic>;
                final id = '${d['id']}';
                final comp = (d['computed'] as Map?) ?? {};
                final rev = _revealedDocs.contains(id);
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${d['title']} (${d['doc_type']})',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      StatusBadge(
                          label: '${comp['label'] ?? ''}',
                          color: severityColor('${comp['status']}')),
                      if (d['doc_number'] != null)
                        GestureDetector(
                          onTap: () => setState(() => rev
                              ? _revealedDocs.remove(id)
                              : _revealedDocs.add(id)),
                          child: Text(
                              'No.: ${rev ? d['doc_number'] : Fmt.maskDoc(d['doc_number']?.toString())}',
                              style: const TextStyle(fontSize: 12)),
                        ),
                    ],
                  ),
                  trailing: TextButton(
                      onPressed: () => _openAddDoc(renewFrom: d),
                      child: Text(l.renewBtn)),
                );
              }),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(l.serviceScheduleTitle,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w800)),
                TextButton.icon(
                    onPressed: _openAddService,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(l.add)),
              ],
            ),
            if (_services.isEmpty)
              Text(l.serviceHint,
                  style: const TextStyle(
                      fontSize: 12.5, color: BikeColors.lightMuted))
            else
              ..._services.map((raw) {
                final sv = raw as Map;
                final comp = (sv['computed'] as Map?) ?? {};
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${sv['title']}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: StatusBadge(
                      label: '${comp['label'] ?? ''}',
                      color: severityColor('${comp['status']}')),
                  trailing: sv['status'] != 'completed'
                      ? IconButton(
                          icon: const Icon(Icons.check_circle_outline_rounded,
                              color: BikeColors.success),
                          onPressed: () async {
                            await widget.api.send(
                                'POST', '/api/services/${sv['id']}/complete',
                                body: {
                                  'completed_date': Fmt.todayYmd(),
                                  if (_latestOdoM != null)
                                    'completed_odo_km': (_latestOdoM! / 1000)
                                        .toStringAsFixed(1),
                                });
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
          leading:
              const Icon(Icons.inventory_2_outlined, color: BikeColors.primary),
          title: Text(l.autoBuiltLists,
              style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('${_items.length} · ${_vendors.length}'),
        ),
      ),
      const SizedBox(height: 10),
      Card(
        child: ListTile(
          leading: const Icon(Icons.mic_rounded, color: BikeColors.primary),
          title: Text(l.voiceEntryTitle,
              style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(l.voiceEntrySub),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () =>
              openVoiceSheet(context, widget.api, onParsed: _handleVoiceParsed),
        ),
      ),
      const SizedBox(height: 10),
      Card(
        child: ListTile(
          leading: const Icon(Icons.backup_outlined, color: BikeColors.primary),
          title: Text(l.exportBackupJson,
              style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(ai['claude_configured'] == true
              ? 'Claude OCR · ${l.apiConnected}'
              : 'ML Kit OCR'),
          onTap: _exportBackupJson,
        ),
      ),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: _isRideActiveOnDevice ? null : widget.onLogout,
        icon: const Icon(Icons.logout_rounded),
        label: Text(
            _isRideActiveOnDevice ? 'End ride before logging out' : 'Log out'),
      ),
    ];
  }
}

class _SegPill extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  const _SegPill(
      {required this.label, required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: active
                ? (isDark ? BikeColors.darkSurfaceAlt : Colors.white)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
          ),
          alignment: Alignment.center,
          child: Text(label,
              style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600)),
        ),
      ),
    );
  }
}
