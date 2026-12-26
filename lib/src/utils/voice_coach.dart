import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Native Voice Coach powered by Android TextToSpeech via MethodChannel.
class VoiceCoach {
  VoiceCoach._();

  static const MethodChannel _channel = MethodChannel('mobile.lichess.org/tts');
  static const String _prefEnabled = 'voice_coach_enabled';
  static const String _prefRate = 'voice_coach_rate';

  static Future<bool> isEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefEnabled) ?? true;
  }

  static Future<void> setEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefEnabled, enabled);
    if (!enabled) await stop();
  }

  static Future<double> getRate() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble(_prefRate) ?? 1.0;
  }

  static Future<void> setRate(double rate) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_prefRate, rate.clamp(0.7, 1.5));
  }

  static Future<void> speak(String text, {double? rate}) async {
    if (text.trim().isEmpty) return;
    try {
      final enabled = await isEnabled();
      if (!enabled) return;
      final r = rate ?? await getRate();
      await _channel.invokeMethod<void>('speak', <String, Object>{
        'text': text,
        'rate': r,
      });
    } on PlatformException {
      // Safe no-op if platform TTS engine is unavailable.
    } on MissingPluginException {
      // Safe no-op on non-Android platforms.
    }
  }

  static Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } on PlatformException {
      // Ignore stop failures.
    } on MissingPluginException {
      // Ignore on unsupported platforms.
    }
  }
}
