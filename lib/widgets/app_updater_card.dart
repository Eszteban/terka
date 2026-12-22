import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:terka/theme/app_texts.dart';
import 'package:terka/theme/app_tokens.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/app_updater_service.dart';

enum _UpdaterUiState {
  idle,
  checking,
  upToDate,
  noReleases,
  available,
  downloading,
  downloaded,
  permissionDenied,
  error,
}

/// Profile screen card that checks GitHub releases for `Eszteban/terka`,
/// downloads the APK with live progress on Android, and launches the system
/// package installer (or opens the release in browser on web/desktop).
class AppUpdaterCard extends StatefulWidget {
  final AppUpdaterService? updaterService;
  final String? initialCurrentVersion;

  const AppUpdaterCard({
    super.key,
    this.updaterService,
    this.initialCurrentVersion,
  });

  @override
  State<AppUpdaterCard> createState() => _AppUpdaterCardState();
}

class _AppUpdaterCardState extends State<AppUpdaterCard> {
  late final AppUpdaterService _service;
  late final bool _ownsService;

  _UpdaterUiState _state = _UpdaterUiState.idle;
  String _currentVersion = '';
  AppReleaseInfo? _latestRelease;
  AppUpdateDownloadProgress? _progress;
  String? _downloadedApkPath;
  String? _errorMessage;
  bool _showReleaseNotes = false;

  @override
  void initState() {
    super.initState();
    _ownsService = widget.updaterService == null;
    _service = widget.updaterService ?? AppUpdaterService();
    if (widget.initialCurrentVersion != null) {
      _currentVersion = widget.initialCurrentVersion!;
    } else {
      unawaited(_loadCurrentVersion());
    }
  }

  @override
  void dispose() {
    if (_ownsService) {
      _service.dispose();
    }
    super.dispose();
  }

  Future<void> _loadCurrentVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() {
        _currentVersion = info.version;
      });
    } catch (_) {}
  }

  Future<void> _checkForUpdates() async {
    if (_state == _UpdaterUiState.checking ||
        _state == _UpdaterUiState.downloading) {
      return;
    }

    setState(() {
      _state = _UpdaterUiState.checking;
      _errorMessage = null;
      _downloadedApkPath = null;
      _progress = null;
    });

    try {
      final result = await _service.checkForUpdate(
        currentVersionOverride:
            _currentVersion.isNotEmpty ? _currentVersion : null,
      );
      if (!mounted) return;
      setState(() {
        _currentVersion = result.currentVersion;
        _latestRelease = result.latestRelease;
        if (result.latestRelease == null) {
          _state = _UpdaterUiState.noReleases;
        } else if (result.hasUpdate) {
          _state = _UpdaterUiState.available;
          _showReleaseNotes = result.latestRelease!.releaseNotes.isNotEmpty;
        } else {
          _state = _UpdaterUiState.upToDate;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _state = _UpdaterUiState.error;
        _errorMessage = AppTexts.updaterCheckError;
      });
    }
  }

  Future<void> _startDownloadAndInstall() async {
    final release = _latestRelease;
    if (release == null) return;

    if (!_service.canInstallApkDirectly || !release.hasApkAsset) {
      await _openUrl(release.apkDownloadUrl ?? release.htmlUrl);
      return;
    }

    setState(() {
      _state = _UpdaterUiState.downloading;
      _errorMessage = null;
      _progress = const AppUpdateDownloadProgress(
        receivedBytes: 0,
        totalBytes: -1,
      );
    });

    try {
      final filePath = await _service.downloadApk(
        url: release.apkDownloadUrl!,
        fileName: release.apkFileName ??
            'terka_${release.normalizedVersion.replaceAll('.', '_')}.apk',
        onProgress: (progress) {
          if (!mounted) return;
          setState(() {
            _progress = progress;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _downloadedApkPath = filePath;
        _state = _UpdaterUiState.downloaded;
      });
      await _installDownloadedApk();
    } on AppUpdaterException catch (e) {
      if (!mounted) return;
      if (e.isCancelled) {
        setState(() {
          _state = _UpdaterUiState.available;
          _progress = null;
        });
        return;
      }
      setState(() {
        _state = _UpdaterUiState.error;
        _errorMessage = AppTexts.updaterDownloadError;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _state = _UpdaterUiState.error;
        _errorMessage = AppTexts.updaterDownloadError;
      });
    }
  }

  Future<void> _installDownloadedApk() async {
    final path = _downloadedApkPath;
    if (path == null) return;

    try {
      final status = await _service.installApk(path);
      if (!mounted) return;
      setState(() {
        _state = status == AppInstallStatus.permissionDenied
            ? _UpdaterUiState.permissionDenied
            : _UpdaterUiState.downloaded;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _state = _UpdaterUiState.error;
        _errorMessage = AppTexts.updaterInstallError;
      });
    }
  }

  Future<void> _cancelDownload() async {
    await _service.cancelDownload();
  }

  Future<void> _openUrl(String urlString) async {
    final uri = Uri.tryParse(urlString);
    if (uri == null) return;
    final launched = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppTexts.newsLinkOpenFailed)),
      );
    }
  }

  String _formatBytes(int bytes) {
    final mb = bytes / (1024 * 1024);
    if (mb >= 1) {
      return '${mb.toStringAsFixed(1)} MB';
    }
    final kb = bytes / 1024;
    return '${kb.toStringAsFixed(0)} KB';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final release = _latestRelease;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.system_update_rounded,
                  color: colorScheme.primary,
                  size: 22,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppTexts.updaterTitle,
                        style: textTheme.titleMedium,
                      ),
                      if (_currentVersion.isNotEmpty)
                        Text(
                          AppTexts.updaterCurrentVersion(_currentVersion),
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                if (_state == _UpdaterUiState.checking)
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            if (_state == _UpdaterUiState.upToDate)
              _StatusBanner(
                icon: Icons.check_circle_outline_rounded,
                color: colorScheme.primary,
                text: AppTexts.updaterUpToDate,
              ),
            if (_state == _UpdaterUiState.noReleases)
              _StatusBanner(
                icon: Icons.info_outline_rounded,
                color: colorScheme.onSurfaceVariant,
                text: AppTexts.updaterNoReleases,
              ),
            if (_state == _UpdaterUiState.error && _errorMessage != null)
              _StatusBanner(
                icon: Icons.error_outline_rounded,
                color: colorScheme.error,
                text: _errorMessage!,
              ),
            if (_state == _UpdaterUiState.permissionDenied)
              _StatusBanner(
                icon: Icons.security_rounded,
                color: colorScheme.tertiary,
                text: AppTexts.updaterPermissionRequired,
              ),
            if (_state == _UpdaterUiState.downloaded)
              _StatusBanner(
                icon: Icons.download_done_rounded,
                color: colorScheme.primary,
                text: AppTexts.updaterDownloadedReady,
              ),
            if (release != null &&
                (_state == _UpdaterUiState.available ||
                    _state == _UpdaterUiState.downloading ||
                    _state == _UpdaterUiState.downloaded ||
                    _state == _UpdaterUiState.permissionDenied)) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                AppTexts.updaterAvailable(
                  release.tagName.isNotEmpty
                      ? release.tagName
                      : release.normalizedVersion,
                ),
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (release.apkSizeBytes != null &&
                  release.apkSizeBytes! > 0) ...[
                const SizedBox(height: 2),
                Text(
                  _formatBytes(release.apkSizeBytes!),
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              if (release.releaseNotes.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xs),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () {
                    setState(() {
                      _showReleaseNotes = !_showReleaseNotes;
                    });
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Text(
                          AppTexts.updaterReleaseNotes,
                          style: textTheme.labelLarge?.copyWith(
                            color: colorScheme.primary,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          _showReleaseNotes
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          size: 18,
                          color: colorScheme.primary,
                        ),
                      ],
                    ),
                  ),
                ),
                if (_showReleaseNotes)
                  Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(maxHeight: 160),
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHighest
                          .withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        release.releaseNotes,
                        style: textTheme.bodySmall,
                      ),
                    ),
                  ),
              ],
            ],
            if (_state == _UpdaterUiState.downloading) ...[
              const SizedBox(height: AppSpacing.md),
              LinearProgressIndicator(
                value: _progress?.fraction,
                borderRadius: BorderRadius.circular(999),
              ),
              const SizedBox(height: AppSpacing.xs),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _progress != null && _progress!.totalBytes > 0
                          ? '${(_progress!.fraction! * 100).round()}% · ${_formatBytes(_progress!.receivedBytes)} / ${_formatBytes(_progress!.totalBytes)}'
                          : AppTexts.updaterDownloading,
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _cancelDownload,
                    child: Text(AppTexts.updaterCancel),
                  ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            if (_state == _UpdaterUiState.available && release != null) ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const Key('updater_download_button'),
                  onPressed: _startDownloadAndInstall,
                  icon: Icon(
                    _service.canInstallApkDirectly && release.hasApkAsset
                        ? Icons.download_rounded
                        : Icons.open_in_new_rounded,
                  ),
                  label: Text(
                    _service.canInstallApkDirectly && release.hasApkAsset
                        ? AppTexts.updaterDownloadAndInstall
                        : AppTexts.updaterOpenOnGithub,
                  ),
                ),
              ),
              if (release.htmlUrl.isNotEmpty &&
                  _service.canInstallApkDirectly &&
                  release.hasApkAsset) ...[
                const SizedBox(height: AppSpacing.xs),
                SizedBox(
                  width: double.infinity,
                  child: TextButton.icon(
                    onPressed: () => _openUrl(release.htmlUrl),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: Text(AppTexts.updaterOpenOnGithub),
                  ),
                ),
              ],
            ] else if (_state == _UpdaterUiState.downloaded ||
                _state == _UpdaterUiState.permissionDenied) ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const Key('updater_install_button'),
                  onPressed: _installDownloadedApk,
                  icon: const Icon(Icons.install_mobile_rounded),
                  label: Text(AppTexts.updaterInstallNow),
                ),
              ),
            ] else if (_state != _UpdaterUiState.downloading) ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  key: const Key('updater_check_button'),
                  onPressed: _state == _UpdaterUiState.checking
                      ? null
                      : _checkForUpdates,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(
                    _state == _UpdaterUiState.checking
                        ? AppTexts.updaterChecking
                        : _state == _UpdaterUiState.error
                            ? AppTexts.updaterRetry
                            : AppTexts.updaterCheckButton,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;

  const _StatusBanner({
    required this.icon,
    required this.color,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w500,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
