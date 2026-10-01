import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class PictureInPictureService {
  PictureInPictureService._();

  static const MethodChannel _channel =
      MethodChannel('cinewords/picture_in_picture');

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<void> setAutoEnterEnabled(bool enabled) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('setAutoEnterEnabled', enabled);
    } on PlatformException {
      // PiP can be unavailable on devices below Android 8.
    } on MissingPluginException {
      // The native handler is absent in non-Android test environments.
    }
  }

  static Future<bool> enter() async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('enter') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
