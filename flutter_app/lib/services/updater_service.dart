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
  });

  factory UpdateManifest.fromJson(Map<String, dynamic> j) {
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
  double downloadProgress = 0;
  int downloadedBytes = 0;
  String? verifiedApkPath;
  String? statusMessage;
  String? whatsNewBanner;

  /// Set when a download was held back because only mobile data is available.
  bool waitingForWifi = false;

  /// The user chose "Later"; asked again when the app is opened next time.
  bool dismissed = false;

  /// The card about a running download was closed; the download goes on.
  bool _hidden = false;

  /// A new version nobody was told about yet.
  bool get canOffer =>
      availableUpdate != null && !dismissed && state == UpdaterState.available;

  /// Whether the card above the tab bar shows how the update is going.
  bool get showBanner =>
      availableUpdate != null &&
      switch (state) {
        UpdaterState.downloading || UpdaterState.verifying => !_hidden,
        UpdaterState.readyToInstall ||
        UpdaterState.needsPermission ||
        UpdaterState.installing =>
          true,
        // Only about an update that was asked for.
        UpdaterState.available ||
        UpdaterState.error =>
          waitingForWifi || _asked,
        _ => false,
      };
  bool _asked = false;

  void hideBanner() {
    _hidden = true;
    if (state == UpdaterState.available || state == UpdaterState.error) {
      _asked = waitingForWifi = false;
    }
    notifyListeners();
  }

  bool get _busy =>
      state == UpdaterState.checking ||
      state == UpdaterState.downloading ||
      state == UpdaterState.verifying ||
      state == UpdaterState.readyToInstall ||
      state == UpdaterState.needsPermission ||
      state == UpdaterState.installing;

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
    if (prevCode > 0 && installedVersionCode > prevCode) {
      whatsNewBanner =
          'Updated to v$installedVersionName (build $installedVersionCode). All rides and settings kept.';
      await _cleanUpdateDir();
    }
    await prefs.setInt(_kLastSeenCode, installedVersionCode);

    _sub ??= _events.receiveBroadcastStream().listen((raw) {
      if (raw is! Map) return;
      final s = raw['status']?.toString();
      if (s == 'pending_user_action') {
        state = UpdaterState.installing;
        statusMessage = 'Confirm installation in Android dialog.';
      } else if (s == 'cancelled') {
        state = UpdaterState.readyToInstall;
        statusMessage = 'Install cancelled — verified APK is still ready.';
      } else if (s == 'storage_error') {
        state = UpdaterState.error;
        statusMessage = 'Not enough storage space to install update.';
      } else if (s == 'failed') {
        state = UpdaterState.error;
        statusMessage = raw['message']?.toString() ?? 'Installation failed.';
      } else if (s == 'success') {
        statusMessage = 'Installed — reopening new version...';
      }
      notifyListeners();
    }, onError: (_) {});

    notifyListeners();
  }

  Future<void> setWifiOnly(bool val) async {
    wifiOnly = val;
    waitingForWifi = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kWifiOnly, val);
    notifyListeners();
  }

  Future<void> dismissWhatsNew() async {
    whatsNewBanner = null;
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

      final manifest = UpdateManifest.fromJson(decoded);
      availableUpdate = manifest;
      _finish(UpdaterState.available, null);
    } catch (_) {
      fail('Could not check for updates right now. Try again later.');
    } finally {
      if (client == null) c.close();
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
      statusMessage = 'You are on mobile data. Connect to Wi-Fi to download.';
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

    _cancelled = _hidden = false;
    _asked = true;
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

      _activeClient = http.Client();
      final req = http.Request('GET', Uri.parse(upd.apkUrl));
      final streamed =
          await _activeClient!.send(req).timeout(const Duration(seconds: 30));
      if (streamed.statusCode != 200) {
        throw Exception('HTTP ${streamed.statusCode}');
      }
      final total = streamed.contentLength ?? upd.sizeBytes;
      final sink = partialFile.openWrite();
      int received = 0;
      await for (final chunk in streamed.stream) {
        if (_cancelled) {
          await sink.close();
          if (await partialFile.exists()) await partialFile.delete();
          state = UpdaterState.available;
          statusMessage = 'Download cancelled.';
          notifyListeners();
          return;
        }
        sink.add(chunk);
        received += chunk.length;
        downloadedBytes = received;
        if (total > 0) downloadProgress = (received / total).clamp(0.0, 1.0);
        notifyListeners();
      }
      await sink.flush();
      await sink.close();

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
    } catch (e) {
      if (await partialFile.exists()) {
        try {
          await partialFile.delete();
        } catch (_) {}
      }
      state = UpdaterState.error;
      statusMessage =
          'Download failed: ${e.toString().replaceAll("Exception: ", "")}';
      notifyListeners();
    } finally {
      _activeClient?.close();
      _activeClient = null;
    }
  }

  bool _triedAway = false;

  /// While nobody is looking a checked update may go in by itself, on phones
  /// that allow it without a question.
  Future<void> installWhileAway({required bool isRideActive}) async {
    if (state != UpdaterState.readyToInstall ||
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
    await installVerifiedUpdate(isRideActive: isRideActive);
  }

  /// Back in the app and still the old version: it can be tried again.
  void backInApp() {
    if (state != UpdaterState.installing) return;
    _finish(UpdaterState.readyToInstall, null);
  }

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
        statusMessage =
            res?['reason']?.toString() ?? 'APK verification failed.';
        notifyListeners();
        return;
      }
      verifiedApkPath = file.path;
      state = UpdaterState.readyToInstall;
      statusMessage =
          'Verified v${upd.versionName} (${upd.versionCode}). Ready to install.';
    } catch (e) {
      state = UpdaterState.error;
      statusMessage = 'Android verification error: $e';
    }
    notifyListeners();
  }

  Future<void> installVerifiedUpdate({bool isRideActive = false}) async {
    if (isRideActive) {
      statusMessage = 'Finish your active ride before installing an update.';
      notifyListeners();
      return;
    }
    final path = verifiedApkPath;
    if (path == null) return;
    try {
      final canInstall =
          await _method.invokeMethod<bool>('canRequestInstalls') ?? false;
      if (!canInstall) {
        state = UpdaterState.needsPermission;
        statusMessage =
            'Allow "Install unknown apps" for My Bike, then tap Install again.';
        notifyListeners();
        await _method.invokeMethod('openUnknownSourcesSettings');
        return;
      }
      final res = await _method
          .invokeMapMethod<String, dynamic>('installApk', {'path': path});
      if (res?['needsPermission'] == true) {
        state = UpdaterState.needsPermission;
        await _method.invokeMethod('openUnknownSourcesSettings');
      } else if (res?['started'] == true) {
        state = UpdaterState.installing;
        statusMessage = 'Confirm update in Android system prompt.';
      } else {
        state = UpdaterState.error;
        statusMessage =
            res?['error']?.toString() ?? 'Could not open Android installer.';
      }
    } catch (e) {
      state = UpdaterState.error;
      statusMessage = 'Installer error: $e';
    }
    notifyListeners();
  }

  static Future<void> openExternalUrl(String url) async {
    try {
      await _method.invokeMethod('openExternalUrl', {'url': url});
    } catch (_) {}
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
    _sub?.cancel();
    super.dispose();
  }
}
