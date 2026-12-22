import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Checks on Android whether the app is exempt from battery optimizations and
/// persists a one-time flag in [SharedPreferences] so the UI shows a
/// non-intrusive hint at most once.
class BatteryOptimizationChecker {
  static const String channelName = 'hu.eszteban.terka/battery_optimization';
  static const String prefKeyHintShown =
      'live_tracking_battery_opt_hint_shown';

  final MethodChannel _channel;
  final Future<SharedPreferences> Function() _prefsProvider;
  final bool Function() _isAndroid;

  BatteryOptimizationChecker({
    MethodChannel? channel,
    Future<SharedPreferences> Function()? prefsProvider,
    bool Function()? isAndroidOverride,
  })  : _channel = channel ?? const MethodChannel(channelName),
        _prefsProvider = prefsProvider ?? SharedPreferences.getInstance,
        _isAndroid = isAndroidOverride ??
            (() => !kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  /// Returns `true` when the app is exempt from Android battery optimizations
  /// (or when running on non-Android platforms / if the native check fails).
  Future<bool> isIgnoringBatteryOptimizations() async {
    if (!_isAndroid()) return true;

    try {
      final result = await _channel.invokeMethod<bool>(
        'isIgnoringBatteryOptimizations',
      );
      return result ?? true;
    } on PlatformException {
      return true;
    } on MissingPluginException {
      return true;
    }
  }

  /// Returns `true` at most once when running on Android and battery
  /// optimization is still active for the app. Marks the hint as shown in
  /// [SharedPreferences] when returning `true`.
  Future<bool> checkShouldShowHintOnce() async {
    if (!_isAndroid()) return false;

    final prefs = await _prefsProvider();
    if (prefs.getBool(prefKeyHintShown) == true) {
      return false;
    }

    final isIgnoring = await isIgnoringBatteryOptimizations();
    if (isIgnoring) {
      return false;
    }

    await prefs.setBool(prefKeyHintShown, true);
    return true;
  }
}
