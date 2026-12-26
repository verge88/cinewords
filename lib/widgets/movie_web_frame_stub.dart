import 'package:flutter/widgets.dart';

class MovieWebFrame {
  Widget build(int generation, String html,
          void Function(String, Object?) onEvent) =>
      throw UnsupportedError('Browser frame');
  bool send(String command) => false;
  void dispose() {}
}
