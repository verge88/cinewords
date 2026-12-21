import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MoviePlayerPreference extends ChangeNotifier {
  static const _key = 'movie_player.use_source';
  bool _useSource = false;
  bool get useSource => _useSource;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _useSource = prefs.getBool(_key) ?? false;
    } catch (_) {
      // Playback remains available without local storage.
    }
  }

  Future<bool> setUseSource(bool value) async {
    if (value == _useSource) return true;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setBool(_key, value)) return false;
    } catch (_) {
      return false;
    }
    _useSource = value;
    notifyListeners();
    return true;
  }
}
