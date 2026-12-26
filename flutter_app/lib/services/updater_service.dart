import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/calc.dart';
import '../l10n/tongue.dart';

/// What turns the My Bike on this phone into the new one: only what changed.
class UpdatePatch {
  /// The file it was made for, by its SHA-256.
  final String base;
  final String url, sha256;
  final int sizeBytes;
  const UpdatePatch(
      {required this.base,
      required this.url,
      required this.sha256,
      required this.sizeBytes});

  static UpdatePatch? of(Object? j) =>
      j is! Map || j['url'] is! String || j['sizeBytes'] is! num
          ? null
          : UpdatePatch(
              base: '${j['baseSha256']}'.toLowerCase(),
              url: '${j['url']}',
              sha256: '${j['sha256']}'.toLowerCase(),
              sizeBytes: (j['sizeBytes'] as num).toInt());
}

class UpdateManifest {
  final int schemaVersion;
  final String channel;
  final String applicationId;
  final String versionName;
  final int versionCode;
  final int minSdk;
  final List<String> supportedAbis;
  final String tag;
  final String publishedAt;
  final String apkFileName;
  final String apkUrl;
  final int sizeBytes;
  final String sha256;
  final String signingCertificateSha256;
  final String notes;
  final List<UpdatePatch> patches;

  /// The notes, one thing per line.
  List<String> get news => [
        for (final l in notes.split('\n'))
          if (l.trim().isNotEmpty) l.trim()
      ];

  UpdateManifest({
    required this.schemaVersion,
    required this.channel,
    required this.applicationId,
    required this.versionName,
    required this.versionCode,
    required this.minSdk,
    required this.supportedAbis,
    required this.tag,
    required this.publishedAt,
    required this.apkFileName,
    required this.apkUrl,
    required this.sizeBytes,
    required this.sha256,
    required this.signingCertificateSha256,
    required this.notes,
    this.patches = const [],
  });

  /// With [abis] it is the smaller file made for this phone's processor, when
  /// there is one; otherwise the file that runs on every phone.
  factory UpdateManifest.fromJson(Map<String, dynamic> all,
      {List<String> abis = const []}) {
    final own = ((all['variants'] as List?) ?? const [])
        .whereType<Map>()
        .where((v) => v['abi'] == abis.firstOrNull)
        .firstOrNull;
    final j = {
      ...all,
      if (own != null)
        for (final k in [
          'apkFileName',
          'apkUrl',
          'sizeBytes',
          'sha256',
          'patches'
        ])
          k: own[k],
      if (own != null) 'supportedAbis': [own['abi']],
    };
    final texts = (j['notes'] as Map?) ?? {};
    return UpdateManifest(
      schemaVersion: (j['schemaVersion'] as num?)?.toInt() ?? 0,
      channel: j['channel']?.toString() ?? '',
      applicationId: j['applicationId']?.toString() ?? '',
      versionName: j['versionName']?.toString() ?? '',
      versionCode: (j['versionCode'] as num?)?.toInt() ?? 0,
      minSdk: (j['minSdk'] as num?)?.toInt() ?? 24,
      supportedAbis: ((j['supportedAbis'] as List?) ?? [])
          .map((e) => e.toString())
          .toList(),
      tag: j['tag']?.toString() ?? '',
      publishedAt: j['publishedAt']?.toString() ?? '',
      apkFileName: j['apkFileName']?.toString() ?? 'MyBike.apk',
      apkUrl: j['apkUrl']?.toString() ?? '',
      sizeBytes: (j['sizeBytes'] as num?)?.toInt() ?? 0,
      sha256: j['sha256']?.toString().toLowerCase() ?? '',
      signingCertificateSha256:
          j['signingCertificateSha256']?.toString().toLowerCase() ?? '',
      notes: (texts[Tongue.code.value] ?? texts['en'])?.toString() ?? '',
      patches: [
        for (final x in (j['patches'] as List?) ?? const [])
          if (UpdatePatch.of(x) case final patch?) patch
      ],
    );
  }
}

enum UpdaterState {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  verifying,
  readyToInstall,
  installing,
  needsPermission,
  error
}

/// In-app self-updater backed by GitHub Releases update.json.
/// Anchors APK trust to the *currently installed* app's signing certificate via AppUpdaterBridge.
class UpdaterService extends ChangeNotifier {
  static const String feedUrl =
      'https://github.com/oneclicksolutiononline-max/bike/releases/latest/download/update.json';
  static const _method = MethodChannel('com.mybike.my_bike/updater');
  static const _events = EventChannel('com.mybike.my_bike/updater_events');

  static const _kLastChecked = 'mb_upd_last_checked';
  static const _kEtag = 'mb_upd_etag';
  static const _kManifest = 'mb_upd_manifest';
  static const _kWifiOnly = 'mb_upd_wifi_only';
  static const _kLastSeenCode = 'mb_upd_last_seen_code';

  /// Background checks are cheap (ETag), so they may run this often.
  static const backgroundInterval = Duration(minutes: 25);

  UpdaterState state = UpdaterState.idle;
  String installedVersionName = '2.0.0';
  int installedVersionCode = 20000;
  String installedAppId = 'com.mybike.my_bike';
  int deviceSdk = 34;
  List<String> deviceAbis = const [];
  bool wifiOnly = true;
  DateTime? lastCheckedAt;
  UpdateManifest? availableUpdate;

  /// For exactly the My Bike on this phone. Null when the whole file is needed.
  UpdatePatch? patch;

  /// What there is to download.
  int get fetchBytes => patch?.sizeBytes ?? availableUpdate?.sizeBytes ?? 0;
  double downloadProgress = 0;
  int downloadedBytes = 0;
  String? verifiedApkPath;
  String? statusMessage;

  /// How far Android is with putting the new version in, from 0 to 1.
  double installProgress = 0;

  /// The version before this one, when My Bike was on this phone already.
  int? previousVersionCode;

  /// Set when a download was held back because only mobile data is available.
  bool waitingForWifi = false;

  /// The user chose "Later"; asked again when the app is opened next time.
  bool dismissed = false;

  /// The person said yes. From then on every step follows by itself, until
  /// the new version is in or something needs an answer.
  bool wanted = false;

  /// The popup is on the screen.
  bool popupOpen = false;

  /// My Bike is behind another app or the phone is locked.
  bool away = false;

  /// Nothing is installed while a trip is being recorded.
  bool Function() isRiding = () => false;

  /// A new version nobody was told about yet.
  bool get canOffer =>
      availableUpdate != null && !dismissed && state == UpdaterState.available;

  /// Downloaded after the popup was closed: said once more before My Bike
  /// closes, so that nobody loses what they are typing.
  bool get wantsToInstall =>
      wanted &&
      !popupOpen &&
      !away &&
      state == UpdaterState.readyToInstall &&
      !isRiding();

  bool get _busy =>
      state == UpdaterState.checking ||
      state == UpdaterState.downloading ||
      state == UpdaterState.verifying ||
      state == UpdaterState.readyToInstall ||
      state == UpdaterState.needsPermission ||
      state == UpdaterState.installing;

  @visibleForTesting
  http.Client Function() newClient = http.Client.new;
  http.Client? _activeClient;
  bool _cancelled = false;
  StreamSubscription? _sub;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    wifiOnly = prefs.getBool(_kWifiOnly) ?? true;
    final lastStr = prefs.getString(_kLastChecked);
    if (lastStr != null) lastCheckedAt = DateTime.tryParse(lastStr);

    try {
      final info =
          await _method.invokeMapMethod<String, dynamic>('installedInfo');
      if (info != null) {
        installedAppId = info['packageName']?.toString() ?? installedAppId;
        installedVersionName =
            info['versionName']?.toString() ?? installedVersionName;
        installedVersionCode =
            (info['versionCode'] as num?)?.toInt() ?? installedVersionCode;
        deviceSdk = (info['sdkInt'] as num?)?.toInt() ?? deviceSdk;
        deviceAbis = ((info['supportedAbis'] as List?) ?? [])
            .map((e) => e.toString())
            .toList();
      }
    } catch (_) {}

    // Detect successful upgrade on reopen -> show "What's new" once & clean stale downloaded APKs
    final prevCode = prefs.getInt(_kLastSeenCode) ?? 0;
    if (prevCode > 0) previousVersionCode = prevCode;
    if (prevCode > 0 && installedVersionCode > prevCode) {
      await _cleanUpdateDir();
    }
    await prefs.setInt(_kLastSeenCode, installedVersionCode);

    _sub ??= _events.receiveBroadcastStream().listen((raw) {
      if (raw is! Map) return;
      if (raw['status'] == 'progress') {
        return _installing((raw['value'] as num?)?.toDouble() ?? 0);
      }
      _heard('${raw['status']}');
    }, onError: (_) {});

    notifyListeners();
  }

  /// What Android said about the installation. The checked file stays good for
  /// another try unless Android found something wrong with the file itself.
  void _heard(String word) {
    final (next, text) = switch (word) {
      'pending_user_action' => (
          UpdaterState.installing,
          'Confirm installation in Android dialog.'
        ),
      'success' => (state, 'Installed — reopening new version...'),
      'ask_later' => (UpdaterState.readyToInstall, null),
      'cancelled' => (
          UpdaterState.readyToInstall,
          'The installation was cancelled. The update is ready whenever you like.'
        ),
      'protect' => (
          UpdaterState.readyToInstall,
          'Google Play Protect or another security app stopped the update. Read its message, then try again.'
        ),
      'timeout' => (
          UpdaterState.readyToInstall,
          'Android took too long to check the update. Try again.'
        ),
      'blocked' => (
          UpdaterState.readyToInstall,
          'This phone does not allow installing the update. Check the phone settings for installing apps.'
        ),
      'storage' => (
          UpdaterState.readyToInstall,
          'Not enough storage space to install update.'
        ),
      'incompatible' => (
          UpdaterState.error,
          'This update does not run on this phone.'
        ),
      'conflict' => (
          UpdaterState.error,
          'This update does not match the My Bike on this phone, so Android refused it.'
        ),
      'invalid' => (
          UpdaterState.error,
          'The downloaded file is damaged. Download it again.'
        ),
      _ => (UpdaterState.error, 'Installation failed.'),
    };
    state = next;
    statusMessage = text;
    // Said no, or something is wrong: nothing starts again by itself.
    if (!const ['pending_user_action', 'success', 'ask_later'].contains(word)) {
      wanted = false;
    }
    if (word == 'invalid') {
      verifiedApkPath = null;
      unawaited(_cleanUpdateDir());
    }
    notifyListeners();
  }

  @visibleForTesting
  void heard(String word) => _heard(word);

  void _installing(double progress) {
    if (progress <= installProgress) return;
    installProgress = progress.clamp(0, 1);
    _patience?.cancel();
    notifyListeners();
  }

  @visibleForTesting
  void installing(double progress) => _installing(progress);

  Future<void> setWifiOnly(bool val) async {
    wifiOnly = val;
    waitingForWifi = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kWifiOnly, val);
    notifyListeners();
  }

  Future<void> dismissUpdate() async {
    dismissed = true;
    notifyListeners();
  }

  /// Asks GitHub for a newer release.
  ///
  /// Background checks are silent, never disturb a running download, and use
  /// the stored ETag. The matching manifest is stored with it, so a
  /// "304 Not Modified" after an app restart still finds a pending update.
  Future<void> checkForUpdate(
      {bool manual = false,
      bool opening = false,
      String overrideFeedUrl = feedUrl,
      http.Client? client}) async {
    if (_busy) return;
    if (!manual &&
        !opening &&
        lastCheckedAt != null &&
        DateTime.now().difference(lastCheckedAt!) < backgroundInterval) {
      return;
    }
    if (!BikeCalc.isAllowedUpdateUrl(overrideFeedUrl)) {
      _finish(UpdaterState.error, 'Rejected untrusted update feed URL.');
      return;
    }

    final previous = state;
    state = UpdaterState.checking;
    if (manual) {
      statusMessage = null;
      notifyListeners();
    }
    // A failed background check leaves whatever was on screen alone.
    void fail(String message) => manual
        ? _finish(UpdaterState.error, message)
        : _finish(previous, statusMessage);

    final c = client ?? http.Client();
    try {
      final prefs = await SharedPreferences.getInstance();
      final storedBody = prefs.getString(_kManifest);
      final storedEtag = prefs.getString(_kEtag);
      final res = await c.get(Uri.parse(overrideFeedUrl), headers: {
        'Accept': 'application/json',
        if (storedBody != null && storedEtag != null)
          'If-None-Match': storedEtag,
      }).timeout(const Duration(seconds: 15));

      if (res.statusCode == 404) {
        await _markChecked(prefs);
        availableUpdate = null;
        _finish(UpdaterState.upToDate,
            manual ? 'No update has been published yet.' : null);
        return;
      }
      final notModified = res.statusCode == 304 && storedBody != null;
      if (res.statusCode != 200 && !notModified) {
        fail('Update check failed (HTTP ${res.statusCode}).');
        return;
      }

      final body = notModified ? storedBody : res.body;
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      await _markChecked(prefs);
      if (!notModified) {
        final etag = res.headers['etag'];
        if (etag != null && etag.isNotEmpty) {
          await prefs.setString(_kManifest, body);
          await prefs.setString(_kEtag, etag);
        } else {
          await prefs.remove(_kManifest);
          await prefs.remove(_kEtag);
        }
      }

      if (!BikeCalc.isNewerCompatibleRelease(
        manifest: decoded,
        installedAppId: installedAppId,
        installedVersionCode: installedVersionCode,
        deviceSdk: deviceSdk,
        deviceAbis: deviceAbis,
        channel: 'stable',
      )) {
        availableUpdate = null;
        _finish(UpdaterState.upToDate, null);
        return;
      }

      final manifest = UpdateManifest.fromJson(decoded, abis: deviceAbis);
      patch = await _patchFor(manifest);
      availableUpdate = manifest;
      _finish(UpdaterState.available, null);
    } catch (_) {
      fail('Could not check for updates right now. Try again later.');
    } finally {
      if (client == null) c.close();
    }
  }

  /// One that did not work is not offered again.
  final Set<String> _bad = {};

  Future<UpdatePatch?> _patchFor(UpdateManifest m) async {
    if (m.patches.isEmpty) return null;
    try {
      final own = await _method.invokeMapMethod<String, dynamic>('ownSha256');
      return m.patches
          .where((x) =>
              x.base == own?['sha256'] &&
              x.sizeBytes < m.sizeBytes &&
              !_bad.contains(x.sha256) &&
              BikeCalc.isAllowedUpdateUrl(x.url))
          .firstOrNull;
    } catch (_) {
      return null;
    }
  }

  Future<void> _markChecked(SharedPreferences prefs) async {
    lastCheckedAt = DateTime.now();
    await prefs.setString(_kLastChecked, lastCheckedAt!.toIso8601String());
  }

  void _finish(UpdaterState next, String? message) {
    state = next;
    statusMessage = message;
    notifyListeners();
  }

  Future<bool> _onMeteredNetwork() async {
    try {
      return await _method.invokeMethod<bool>('isMetered') ?? false;
    } catch (_) {
      return false;
    }
  }

  // ---------- From "Update" to the new version ----------
  /// Everything after one press: whether Android lets My Bike install, the
  /// download, the check, the installation.
  Future<void> start({bool allowMobileData = false}) async {
    if (_starting ||
        availableUpdate == null ||
        state == UpdaterState.installing) {
      return;
    }
    // Coming back, Wi-Fi and a press can all happen at the same moment.
    _starting = true;
    try {
      await _run(allowMobileData);
    } finally {
      _starting = false;
    }
  }

  bool _starting = false;

  Future<void> _run(bool allowMobileData) async {
    wanted = dismissed = true;
    if (isRiding()) {
      _finish(state, 'It goes on when your trip has ended.');
      return;
    }
    // Asked at the beginning, so that nothing has to wait at the end.
    if (!await _mayInstall()) {
      _finish(UpdaterState.needsPermission, null);
      return;
    }
    if (state == UpdaterState.needsPermission) {
      state = UpdaterState.available;
    }
    if (verifiedApkPath == null) {
      await downloadAndVerify(allowMobileData: allowMobileData);
    }
    if (state != UpdaterState.readyToInstall || !wanted) return;
    if (away) return installWhileAway(isRideActive: isRiding());
    // With the popup closed the shell opens it again first; see wantsToInstall.
    popupOpen ? await installVerifiedUpdate() : notifyListeners();
  }

  Future<bool> _mayInstall() async {
    try {
      return await _method.invokeMethod<bool>('canRequestInstalls') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> openInstallPermission() => _method
      .invokeMethod<void>('openUnknownSourcesSettings')
      .catchError((Object _) => null);

  /// "Later": it is asked again when the app is opened the next time.
  void notNow() {
    wanted = false;
    dismissed = true;
    notifyListeners();
  }

  /// Goes on where something was missing before: a permission, or Wi-Fi.
  Future<void> goOn() async {
    if (!wanted || away) return;
    if (state == UpdaterState.readyToInstall && popupOpen && !isRiding()) {
      return installVerifiedUpdate();
    }
    if (state == UpdaterState.needsPermission && await _mayInstall()) {
      return start();
    }
    if (waitingForWifi &&
        state == UpdaterState.available &&
        !await _onMeteredNetwork()) {
      return start();
    }
    if (state == UpdaterState.available && !waitingForWifi && !isRiding()) {
      return start();
    }
    notifyListeners();
  }

  Future<void> downloadAndVerify(
      {bool isRideActive = false, bool allowMobileData = false}) async {
    if (isRideActive) {
      statusMessage = 'Finish your active ride before installing an update.';
      notifyListeners();
      return;
    }
    final upd = availableUpdate;
    if (upd == null || state == UpdaterState.downloading) return;
    if (wifiOnly && !allowMobileData && await _onMeteredNetwork()) {
      waitingForWifi = true;
      statusMessage = null;
      notifyListeners();
      return;
    }
    waitingForWifi = false;
    if (!BikeCalc.isAllowedUpdateUrl(upd.apkUrl)) {
      state = UpdaterState.error;
      statusMessage = 'Blocked untrusted APK download URL.';
      notifyListeners();
      return;
    }

    _cancelled = false;
    installProgress = 0;
    state = UpdaterState.downloading;
    downloadProgress = 0;
    downloadedBytes = 0;
    statusMessage = null;
    notifyListeners();

    final dir = await _updateDir();
    final targetFile = File('${dir.path}/${upd.apkFileName}');
    final partialFile = File('${dir.path}/${upd.apkFileName}.part');

    try {
      // Reuse already-verified file after a cancelled installer
      if (await targetFile.exists() &&
          await _sha256Matches(targetFile, upd.sha256, upd.sizeBytes)) {
        await _verifyWithAndroid(targetFile, upd);
        return;
      }

      // Files of versions that were never installed only take up room.
      await for (final old in dir.list()) {
        if (old.path != targetFile.path) await old.delete();
      }
      final free = await _method
          .invokeMethod<int>('freeBytes')
          .catchError((Object _) => null);
      // The file itself, its copy in the installer, and the unpacked app.
      if (free != null && free < upd.sizeBytes * 3) {
        _finish(
            UpdaterState.error, 'Not enough storage space to install update.');
        return;
      }

      final small = patch;
      if (small != null) {
        final (:made, :stopped) = await _fromPatch(small, upd, dir, targetFile);
        if (stopped) return _stopped();
        if (made) return await _verifyWithAndroid(targetFile, upd);
        // Whatever was wrong with it, the whole file is always right.
        _bad.add(small.sha256);
        patch = null;
        if (wifiOnly && await _onMeteredNetwork()) {
          // Yes was said to a small one; the whole one is asked about again.
          waitingForWifi = true;
          _finish(UpdaterState.available, null);
          return;
        }
        state = UpdaterState.downloading;
        downloadProgress = 0;
        downloadedBytes = 0;
        notifyListeners();
      }

      if (!await _fetch(upd.apkUrl, partialFile, upd.sizeBytes)) {
        return _stopped();
      }

      state = UpdaterState.verifying;
      notifyListeners();

      if (!await _sha256Matches(partialFile, upd.sha256, upd.sizeBytes)) {
        if (await partialFile.exists()) await partialFile.delete();
        state = UpdaterState.error;
        statusMessage =
            'Downloaded APK failed SHA-256 / size check and was deleted.';
        notifyListeners();
        return;
      }

      if (await targetFile.exists()) await targetFile.delete();
      await partialFile.rename(targetFile.path);
      await _verifyWithAndroid(targetFile, upd);
    } catch (_) {
      if (await partialFile.exists()) {
        try {
          await partialFile.delete();
        } catch (_) {}
      }
      if (_cancelled) {
        wanted = false;
        _finish(UpdaterState.available, 'Download cancelled.');
        return;
      }
      state = UpdaterState.error;
      statusMessage = 'The download stopped. Check the internet and try again.';
      notifyListeners();
    } finally {
      _activeClient?.close();
      _activeClient = null;
    }
  }

  void _stopped() {
    state = UpdaterState.available;
    wanted = false;
    statusMessage = 'Download cancelled.';
    notifyListeners();
  }

  /// Downloads into [to]. False when it was cancelled; nothing stays then.
  Future<bool> _fetch(String url, File to, int size) async {
    _activeClient?.close();
    _activeClient = newClient();
    final req = http.Request('GET', Uri.parse(url));
    final streamed =
        await _activeClient!.send(req).timeout(const Duration(seconds: 30));
    if (streamed.statusCode != 200) {
      throw Exception('HTTP ${streamed.statusCode}');
    }
    final total = streamed.contentLength ?? size;
    final sink = to.openWrite();
    int received = 0;
    var drawn = DateTime.now();
    try {
      await for (final chunk in streamed.stream) {
        if (_cancelled) break;
        sink.add(chunk);
        received += chunk.length;
        downloadedBytes = received;
        final before = downloadProgress;
        if (total > 0) downloadProgress = (received / total).clamp(0.0, 1.0);
        // Drawn when there is something to see, not for each of ten thousand parts.
        if (downloadProgress - before > .002 ||
            DateTime.now().difference(drawn).inMilliseconds > 250) {
          drawn = DateTime.now();
          notifyListeners();
        } else {
          downloadProgress = before;
        }
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    if (_cancelled && await to.exists()) await to.delete();
    return !_cancelled;
  }

  /// Makes the new file from the one on this phone. It is the very file of the
  /// release, by its SHA-256, or it is not used.
  Future<({bool made, bool stopped})> _fromPatch(
      UpdatePatch small, UpdateManifest upd, Directory dir, File target) async {
    final file = File('${dir.path}/update.patch');
    try {
      if (!await _fetch(small.url, file, small.sizeBytes)) {
        return (made: false, stopped: true);
      }
      state = UpdaterState.verifying;
      notifyListeners();
      if (!await _sha256Matches(file, small.sha256, small.sizeBytes)) {
        return (made: false, stopped: false);
      }
      final r = await _method.invokeMapMethod<String, dynamic>(
          'applyPatch', {'patch': file.path, 'out': target.path});
      final right = r?['sha256'] == upd.sha256 &&
          await _sha256Matches(target, upd.sha256, upd.sizeBytes);
      if (!right && await target.exists()) await target.delete();
      return (made: right, stopped: false);
    } catch (_) {
      return (made: false, stopped: _cancelled);
    } finally {
      if (await file.exists()) await file.delete();
    }
  }

  bool _triedAway = false;

  /// While nobody is looking a checked update may go in by itself, on phones
  /// that allow it without a question.
  Future<void> installWhileAway({required bool isRideActive}) async {
    if (state != UpdaterState.readyToInstall ||
        !wanted ||
        isRideActive ||
        _triedAway ||
        deviceSdk < 31) {
      return;
    }
    _triedAway = true;
    try {
      if (await _method.invokeMethod<bool>('canRequestInstalls') != true)
        return;
    } catch (_) {
      return;
    }
    await installVerifiedUpdate(isRideActive: isRideActive, quiet: true);
  }

  /// The person left My Bike, or came back.
  void setAway(bool gone) {
    if (away == gone) return;
    away = gone;
    if (gone) {
      _triedAway = false;
      unawaited(installWhileAway(isRideActive: isRiding()));
      return;
    }
    if (state == UpdaterState.installing) {
      // Android tells when it is done or when the person said no. Only when it
      // says nothing at all can it be tried again; until then nothing is asked.
      _patience?.cancel();
      _patience = Timer(const Duration(seconds: 20), () {
        if (state != UpdaterState.installing) return;
        wanted = false;
        _finish(UpdaterState.readyToInstall, null);
      });
      return;
    }
    unawaited(goOn());
  }

  Timer? _patience;

  void cancelDownload() {
    _cancelled = true;
    _activeClient?.close();
  }

  Future<void> _verifyWithAndroid(File file, UpdateManifest upd) async {
    try {
      final res = await _method.invokeMapMethod<String, dynamic>('verifyApk', {
        'path': file.path,
        'expectedAppId': upd.applicationId,
        'expectedVersionCode': upd.versionCode,
        'expectedSignerSha256': upd.signingCertificateSha256,
      });
      if (res?['valid'] != true) {
        if (await file.exists()) await file.delete();
        state = UpdaterState.error;
        statusMessage = 'APK verification failed.';
        notifyListeners();
        return;
      }
      verifiedApkPath = file.path;
      state = UpdaterState.readyToInstall;
      statusMessage = null;
    } catch (_) {
      state = UpdaterState.error;
      statusMessage = 'APK verification failed.';
    }
    notifyListeners();
  }

  Future<void> installVerifiedUpdate(
      {bool isRideActive = false, bool quiet = false}) async {
    if (isRideActive) {
      statusMessage = 'Finish your active ride before installing an update.';
      notifyListeners();
      return;
    }
    final path = verifiedApkPath;
    if (path == null) return;
    try {
      if (!await _mayInstall()) {
        _finish(UpdaterState.needsPermission, null);
        return;
      }
      // Copying the file into the installer is the first part of it.
      installProgress = 0;
      _finish(UpdaterState.installing, null);
      final res = await _method.invokeMapMethod<String, dynamic>('installApk', {
        'path': path,
        'quiet': quiet,
        'doneTitle': tr('My Bike is updated'),
        'doneText': tr('Tap to open it and see what is new.'),
      });
      if (res?['needsPermission'] == true) {
        state = UpdaterState.needsPermission;
      } else if (res?['started'] != true) {
        state = UpdaterState.error;
        statusMessage = 'Could not open Android installer.';
      }
    } catch (_) {
      state = UpdaterState.error;
      statusMessage = 'Could not open Android installer.';
    }
    notifyListeners();
  }

  /// A PDF chosen in the phone's own list of files, copied to where My Bike
  /// can read it. [problem] says why there is none; both null: nothing chosen.
  static Future<({File? file, String? problem})> pickPdf() async {
    try {
      final r = await _method.invokeMapMethod<String, dynamic>('pickPdf');
      final path = r?['path'] as String?;
      return (
        file: path == null ? null : File(path),
        problem: r?['large'] == true
            ? 'File must be smaller than 10 MB.'
            : r?['none'] == true || r?['error'] != null
                ? 'The file could not be opened.'
                : null
      );
    } catch (_) {
      return (file: null, problem: 'The file could not be opened.');
    }
  }

  /// The number of a SIM in this phone, tapped by the person in Google's own
  /// list. [shown] is false when the phone has no such list.
  static Future<({String? number, bool shown})> simNumber() async {
    try {
      final r = await _method.invokeMapMethod<String, dynamic>('simNumber');
      return (number: r?['number'] as String?, shown: r?['shown'] == true);
    } catch (_) {
      return (number: null, shown: false);
    }
  }

  /// False when no app on the phone can open it.
  static Future<bool> openExternalUrl(String url, {String? text}) async {
    try {
      return await _method.invokeMethod('openExternalUrl',
              {'url': url, if (text != null) 'text': text}) !=
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _sha256Matches(
      File f, String expectedHex, int expectedBytes) async {
    final len = await f.length();
    if (expectedBytes > 0 && len != expectedBytes) return false;
    final digest = await sha256.bind(f.openRead()).first;
    return digest.toString().toLowerCase() == expectedHex.toLowerCase();
  }

  Future<Directory> _updateDir() async {
    final docs = await getApplicationSupportDirectory();
    final dir = Directory('${docs.path}/updates');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<void> _cleanUpdateDir() async {
    try {
      final dir = await _updateDir();
      if (await dir.exists()) {
        await for (final entity in dir.list()) {
          await entity.delete();
        }
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _activeClient?.close();
    _patience?.cancel();
    _sub?.cancel();
    super.dispose();
  }
}
