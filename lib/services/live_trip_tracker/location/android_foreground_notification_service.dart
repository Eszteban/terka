import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Dart wrapper around TERKA's native Android `LiveTrackingForegroundService`.
///
/// Manages an independent, visible `IMPORTANCE_LOW` foreground notification so
/// live tracking notifications work reliably even when map views already hold
/// Geolocator's position stream open.
class AndroidForegroundNotificationService {
  static const String channelName = 'hu.eszteban.terka/live_tracking_service';

  final MethodChannel _channel;
  final bool Function() _isAndroid;

  AndroidForegroundNotificationService({
    MethodChannel? channel,
    bool Function()? isAndroidOverride,
  })  : _channel = channel ?? const MethodChannel(channelName),
        _isAndroid = isAndroidOverride ??
            (() => !kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  /// Requests `POST_NOTIFICATIONS` permission on Android 13+ (no-op elsewhere).
  Future<bool> requestNotificationPermission() async {
    if (!_isAndroid()) return true;
    try {
      final granted = await _channel.invokeMethod<bool>(
        'requestNotificationPermission',
      );
      return granted ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Starts or updates the ongoing Android foreground service notification.
  Future<void> showOrUpdate({
    required String title,
    required String text,
  }) async {
    if (!_isAndroid()) return;
    try {
      await _channel.invokeMethod<bool>(
        'startOrUpdateForegroundNotification',
        {'title': title, 'text': text},
      );
    } on PlatformException {
      // Best-effort: keep tracking even if notification service fails.
    } on MissingPluginException {
      // Ignore in headless tests / non-Android runtimes.
    }
  }

  /// Stops the Android foreground service and removes the ongoing notification.
  Future<void> stop() async {
    if (!_isAndroid()) return;
    try {
      await _channel.invokeMethod<bool>('stopForegroundNotification');
    } on PlatformException {
      // Ignore teardown errors.
    } on MissingPluginException {
      // Ignore in headless tests / non-Android runtimes.
    }
  }
}
