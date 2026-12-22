import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

class AppReleaseInfo {
  final String tagName;
  final String normalizedVersion;
  final String name;
  final String releaseNotes;
  final String htmlUrl;
  final String? apkDownloadUrl;
  final String? apkFileName;
  final int? apkSizeBytes;
  final bool isPrerelease;
  final DateTime? publishedAt;

  const AppReleaseInfo({
    required this.tagName,
    required this.normalizedVersion,
    required this.name,
    required this.releaseNotes,
    required this.htmlUrl,
    this.apkDownloadUrl,
    this.apkFileName,
    this.apkSizeBytes,
    this.isPrerelease = false,
    this.publishedAt,
  });

  bool get hasApkAsset => apkDownloadUrl != null && apkDownloadUrl!.isNotEmpty;
}

class AppUpdateCheckResult {
  final String currentVersion;
  final AppReleaseInfo? latestRelease;
  final bool hasUpdate;

  const AppUpdateCheckResult({
    required this.currentVersion,
    required this.latestRelease,
    required this.hasUpdate,
  });
}

class AppUpdateDownloadProgress {
  final int receivedBytes;
  final int totalBytes;

  const AppUpdateDownloadProgress({
    required this.receivedBytes,
    required this.totalBytes,
  });

  double? get fraction =>
      totalBytes > 0 ? (receivedBytes / totalBytes).clamp(0.0, 1.0) : null;
}

enum AppInstallStatus { launched, permissionDenied }

class AppUpdaterException implements Exception {
  final String code;
  final String message;

  const AppUpdaterException(this.code, this.message);

  bool get isCancelled => code == 'DOWNLOAD_CANCELLED';

  @override
  String toString() => 'AppUpdaterException($code): $message';
}

/// Checks GitHub releases for `Eszteban/terka`, downloads the APK on Android
/// via a native [MethodChannel], and launches the Android package installer.
class AppUpdaterService {
  static const String repoOwner = 'Eszteban';
  static const String repoName = 'terka';
  static const String repoUrl = 'https://github.com/$repoOwner/$repoName';
  static const String releasesUrl = '$repoUrl/releases';
  static const String latestReleaseApiUrl =
      'https://api.github.com/repos/$repoOwner/$repoName/releases/latest';
  static const String releasesListApiUrl =
      'https://api.github.com/repos/$repoOwner/$repoName/releases?per_page=10';
  static const String channelName = 'hu.eszteban.terka/app_updater';

  static const MethodChannel _defaultChannel = MethodChannel(channelName);

  final http.Client _httpClient;
  final bool _ownsClient;
  final MethodChannel _channel;
  final bool? _canInstallApkOverride;

  void Function(AppUpdateDownloadProgress progress)? _activeProgressCallback;
  bool _handlerInstalled = false;

  AppUpdaterService({
    http.Client? httpClient,
    MethodChannel? channel,
    bool? canInstallApkDirectly,
  })  : _httpClient = httpClient ?? http.Client(),
        _ownsClient = httpClient == null,
        _channel = channel ?? _defaultChannel,
        _canInstallApkOverride = canInstallApkDirectly;

  bool get canInstallApkDirectly =>
      _canInstallApkOverride ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  void dispose() {
    if (_handlerInstalled) {
      _channel.setMethodCallHandler(null);
      _handlerInstalled = false;
    }
    _activeProgressCallback = null;
    if (_ownsClient) {
      _httpClient.close();
    }
  }

  /// Strips a leading `v`/`V` and any `+build` metadata.
  static String normalizeVersion(String raw) {
    var trimmed = raw.trim();
    if (trimmed.startsWith('v') || trimmed.startsWith('V')) {
      trimmed = trimmed.substring(1).trim();
    }
    final plusIndex = trimmed.indexOf('+');
    if (plusIndex != -1) {
      trimmed = trimmed.substring(0, plusIndex).trim();
    }
    return trimmed;
  }

  /// Compares two version strings (supports `v` prefixes, `+build` metadata,
  /// multi-part numeric cores, and `-prerelease` suffixes like `26.51.0-f`).
  ///
  /// Returns `< 0` if `a < b`, `0` if equal, `> 0` if `a > b`.
  static int compareVersions(String a, String b) {
    final parsedA = _parseVersion(a);
    final parsedB = _parseVersion(b);

    final coreLen = math.max(parsedA.core.length, parsedB.core.length);
    for (var i = 0; i < coreLen; i++) {
      final partA = i < parsedA.core.length ? parsedA.core[i] : 0;
      final partB = i < parsedB.core.length ? parsedB.core[i] : 0;
      if (partA != partB) {
        return partA.compareTo(partB);
      }
    }

    final preA = parsedA.prerelease;
    final preB = parsedB.prerelease;
    if (preA.isEmpty && preB.isEmpty) return 0;
    if (preA.isEmpty) return 1; // Stable > prerelease
    if (preB.isEmpty) return -1;

    final preLen = math.max(preA.length, preB.length);
    for (var i = 0; i < preLen; i++) {
      if (i >= preA.length) return -1;
      if (i >= preB.length) return 1;
      final idA = preA[i];
      final idB = preB[i];
      final numA = int.tryParse(idA);
      final numB = int.tryParse(idB);
      if (numA != null && numB != null) {
        if (numA != numB) return numA.compareTo(numB);
      } else if (numA != null) {
        return -1; // Numeric identifiers have lower precedence than non-numeric
      } else if (numB != null) {
        return 1;
      } else {
        final cmp = idA.compareTo(idB);
        if (cmp != 0) return cmp;
      }
    }
    return 0;
  }

  static bool isVersionNewer({
    required String current,
    required String latest,
  }) {
    return compareVersions(latest, current) > 0;
  }

  static _ParsedVersion _parseVersion(String raw) {
    final normalized = normalizeVersion(raw);
    final dashIndex = normalized.indexOf('-');
    final coreStr =
        dashIndex == -1 ? normalized : normalized.substring(0, dashIndex);
    final preStr = dashIndex == -1 ? '' : normalized.substring(dashIndex + 1);

    final core = coreStr
        .split('.')
        .where((s) => s.isNotEmpty)
        .map((s) => int.tryParse(s) ?? 0)
        .toList();

    final prerelease = preStr.isEmpty
        ? const <String>[]
        : preStr.split('.').where((s) => s.isNotEmpty).toList();

    return _ParsedVersion(core: core, prerelease: prerelease);
  }

  Future<AppUpdateCheckResult> checkForUpdate({
    String? currentVersionOverride,
  }) async {
    final String currentVersion;
    if (currentVersionOverride != null &&
        currentVersionOverride.trim().isNotEmpty) {
      currentVersion = currentVersionOverride.trim();
    } else {
      final info = await PackageInfo.fromPlatform();
      currentVersion = info.version;
    }

    final release = await _fetchLatestRelease();
    if (release == null) {
      return AppUpdateCheckResult(
        currentVersion: currentVersion,
        latestRelease: null,
        hasUpdate: false,
      );
    }

    final hasUpdate = isVersionNewer(
      current: currentVersion,
      latest: release.normalizedVersion,
    );
    return AppUpdateCheckResult(
      currentVersion: currentVersion,
      latestRelease: release,
      hasUpdate: hasUpdate,
    );
  }

  Future<AppReleaseInfo?> _fetchLatestRelease() async {
    final headers = const {
      'Accept': 'application/vnd.github+json',
      'User-Agent': 'terka-app-updater',
    };

    final latestResponse = await _httpClient
        .get(Uri.parse(latestReleaseApiUrl), headers: headers)
        .timeout(const Duration(seconds: 15));

    if (latestResponse.statusCode == 200) {
      final decoded = jsonDecode(utf8.decode(latestResponse.bodyBytes));
      if (decoded is Map) {
        return _parseReleaseJson(decoded.cast<String, dynamic>());
      }
      return null;
    }

    if (latestResponse.statusCode != 404) {
      throw AppUpdaterException(
        'CHECK_HTTP_ERROR',
        'HTTP ${latestResponse.statusCode}',
      );
    }

    // Fallback: GitHub returns 404 for /releases/latest when only pre-releases exist.
    final listResponse = await _httpClient
        .get(Uri.parse(releasesListApiUrl), headers: headers)
        .timeout(const Duration(seconds: 15));

    if (listResponse.statusCode != 200) {
      throw AppUpdaterException(
        'CHECK_HTTP_ERROR',
        'HTTP ${listResponse.statusCode}',
      );
    }

    final decodedList = jsonDecode(utf8.decode(listResponse.bodyBytes));
    if (decodedList is! List) return null;

    for (final entry in decodedList) {
      if (entry is Map && entry['draft'] != true) {
        return _parseReleaseJson(entry.cast<String, dynamic>());
      }
    }
    return null;
  }

  AppReleaseInfo _parseReleaseJson(Map<String, dynamic> json) {
    final tagName = (json['tag_name'] ?? '').toString().trim();
    final name = (json['name'] ?? tagName).toString().trim();
    final body = (json['body'] ?? '').toString().trim();
    final htmlUrl = (json['html_url'] ?? releasesUrl).toString().trim();
    final isPrerelease = json['prerelease'] == true;
    final publishedRaw = json['published_at']?.toString();
    final publishedAt =
        publishedRaw != null ? DateTime.tryParse(publishedRaw) : null;

    String? apkUrl;
    String? apkName;
    int? apkSize;

    final assets = json['assets'];
    if (assets is List) {
      for (final asset in assets) {
        if (asset is! Map) continue;
        final assetName = (asset['name'] ?? '').toString();
        final downloadUrl = (asset['browser_download_url'] ?? '').toString();
        if (assetName.toLowerCase().endsWith('.apk') &&
            downloadUrl.isNotEmpty) {
          apkName = assetName;
          apkUrl = downloadUrl;
          final rawSize = asset['size'];
          apkSize = rawSize is num ? rawSize.toInt() : null;
          break;
        }
      }
    }

    return AppReleaseInfo(
      tagName: tagName,
      normalizedVersion: normalizeVersion(tagName),
      name: name.isEmpty ? tagName : name,
      releaseNotes: body,
      htmlUrl: htmlUrl.isEmpty ? releasesUrl : htmlUrl,
      apkDownloadUrl: apkUrl,
      apkFileName: apkName,
      apkSizeBytes: apkSize,
      isPrerelease: isPrerelease,
      publishedAt: publishedAt,
    );
  }

  void _ensureMethodCallHandler() {
    if (_handlerInstalled) return;
    _handlerInstalled = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onDownloadProgress') {
        final args = call.arguments;
        if (args is Map) {
          final received = (args['receivedBytes'] as num?)?.toInt() ?? 0;
          final total = (args['totalBytes'] as num?)?.toInt() ?? -1;
          _activeProgressCallback?.call(
            AppUpdateDownloadProgress(
              receivedBytes: received,
              totalBytes: total,
            ),
          );
        }
      }
    });
  }

  Future<String> downloadApk({
    required String url,
    required String fileName,
    void Function(AppUpdateDownloadProgress progress)? onProgress,
  }) async {
    if (!canInstallApkDirectly) {
      throw const AppUpdaterException(
        'UNSUPPORTED_PLATFORM',
        'Direct APK download is only supported on Android.',
      );
    }

    _ensureMethodCallHandler();
    _activeProgressCallback = onProgress;
    try {
      final path = await _channel.invokeMethod<String>('downloadApk', {
        'url': url,
        'fileName': fileName,
      });
      if (path == null || path.isEmpty) {
        throw const AppUpdaterException(
          'DOWNLOAD_FAILED',
          'Empty downloaded file path.',
        );
      }
      return path;
    } on PlatformException catch (e) {
      throw AppUpdaterException(e.code, e.message ?? 'Download failed');
    } finally {
      _activeProgressCallback = null;
    }
  }

  Future<void> cancelDownload() async {
    if (!canInstallApkDirectly) return;
    try {
      await _channel.invokeMethod<void>('cancelDownload');
    } catch (_) {}
  }

  Future<AppInstallStatus> installApk(String filePath) async {
    if (!canInstallApkDirectly) {
      throw const AppUpdaterException(
        'UNSUPPORTED_PLATFORM',
        'Direct APK installation is only supported on Android.',
      );
    }

    try {
      final result = await _channel.invokeMethod<String>('installApk', {
        'filePath': filePath,
      });
      if (result == 'permission_denied') {
        return AppInstallStatus.permissionDenied;
      }
      return AppInstallStatus.launched;
    } on PlatformException catch (e) {
      throw AppUpdaterException(e.code, e.message ?? 'Install failed');
    }
  }
}

class _ParsedVersion {
  final List<int> core;
  final List<String> prerelease;

  const _ParsedVersion({required this.core, required this.prerelease});
}
