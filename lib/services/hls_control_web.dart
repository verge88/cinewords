import 'dart:js_interop';

@JS('cineQualityLevels')
external String levels(int id);
@JS('cineQualitySelect')
external bool select(int id, String label);
