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
  final String notesEn;
  final String notesMr;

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
    required this.notesEn,
    required this.notesMr,
  });

  factory UpdateManifest.fromJson(Map<String, dynamic> j) {
    final notes = (j['notes'] as Map?) ?? {};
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
      notesEn: notes['en']?.toString() ?? '',
      notesMr: notes['mr']?.toString() ?? '',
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
  static const _kWifiOnly = 'mb_upd_wifi_only';
  static const _kDismissedCode = 'mb_upd_dismissed_code';
  static const _kLastSeenCode = 'mb_upd_last_seen_code';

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
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kWifiOnly, val);
    notifyListeners();
  }

  Future<void> dismissWhatsNew() async {
    whatsNewBanner = null;
    notifyListeners();
  }

  Future<void> dismissUpdate() async {
    if (availableUpdate != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_kDismissedCode, availableUpdate!.versionCode);
    }
    state = UpdaterState.idle;
    notifyListeners();
  }

  /// Light background check throttled to once per 24h unless [manual] is true.
  Future<void> checkForUpdate(
      {bool manual = false, String overrideFeedUrl = feedUrl}) async {
    final prefs = await SharedPreferences.getInstance();
    if (!manual && lastCheckedAt != null) {
      if (DateTime.now().difference(lastCheckedAt!) <
          const Duration(hours: 24)) {
        return;
      }
    }
    if (!BikeCalc.isAllowedUpdateUrl(overrideFeedUrl)) {
      state = UpdaterState.error;
      statusMessage = 'Rejected untrusted update feed URL.';
      notifyListeners();
      return;
    }

    state = UpdaterState.checking;
    statusMessage = null;
    notifyListeners();

    try {
      final headers = <String, String>{'Accept': 'application/json'};
      final savedEtag = prefs.getString(_kEtag);
      if (!manual && savedEtag != null && savedEtag.isNotEmpty) {
        headers['If-None-Match'] = savedEtag;
      }
      final res = await http
          .get(Uri.parse(overrideFeedUrl), headers: headers)
          .timeout(const Duration(seconds: 15));
      lastCheckedAt = DateTime.now();
      await prefs.setString(_kLastChecked, lastCheckedAt!.toIso8601String());

      if (res.statusCode == 304) {
        state = availableUpdate != null
            ? UpdaterState.available
            : UpdaterState.upToDate;
        notifyListeners();
        return;
      }
      if (res.statusCode == 404) {
        state = UpdaterState.upToDate;
        statusMessage = 'No stable update feed published yet.';
        notifyListeners();
        return;
      }
      if (res.statusCode != 200) {
        state = UpdaterState.error;
        statusMessage = 'Update check failed (HTTP ${res.statusCode}).';
        notifyListeners();
        return;
      }

      final etag = res.headers['etag'];
      if (etag != null && etag.isNotEmpty) await prefs.setString(_kEtag, etag);

      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final compatible = BikeCalc.isNewerCompatibleRelease(
        manifest: decoded,
        installedAppId: installedAppId,
        installedVersionCode: installedVersionCode,
        deviceSdk: deviceSdk,
        deviceAbis: deviceAbis,
        channel: 'stable',
      );
      if (!compatible) {
        availableUpdate = null;
        state = UpdaterState.upToDate;
        notifyListeners();
        return;
      }

      final manifest = UpdateManifest.fromJson(decoded);
      final dismissed = prefs.getInt(_kDismissedCode) ?? 0;
      availableUpdate = manifest;
      if (!manual && dismissed == manifest.versionCode) {
        state = UpdaterState.idle;
      } else {
        state = UpdaterState.available;
      }
    } catch (_) {
      state = UpdaterState.error;
      statusMessage = 'Could not check updates right now. Try again later.';
    }
    notifyListeners();
  }

  Future<void> downloadAndVerify({bool isRideActive = false}) async {
    if (isRideActive) {
      statusMessage = 'Finish your active ride before installing an update.';
      notifyListeners();
      return;
    }
    final upd = availableUpdate;
    if (upd == null) return;
    if (!BikeCalc.isAllowedUpdateUrl(upd.apkUrl)) {
      state = UpdaterState.error;
      statusMessage = 'Blocked untrusted APK download URL.';
      notifyListeners();
      return;
    }

    _cancelled = false;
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
