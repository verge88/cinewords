import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/supabase_config.dart';

class ProviderProxyService {
  ProviderProxyService({
    http.Client? client,
    String? endpoint,
    String? anonKey,
    String? Function()? accessToken,
  })  : _client = client ?? http.Client(),
        _ownsClient = client == null,
        _endpoint = endpoint ??
            '${SupabaseConfig.supabaseUrl}/functions/v1/provider-proxy',
        _anonKey = anonKey ?? SupabaseConfig.supabaseAnonKey,
        _accessToken = accessToken ?? _currentAccessToken;

  final http.Client _client;
  final bool _ownsClient;
  final String _endpoint;
  final String _anonKey;
  final String? Function() _accessToken;

  Future<http.Response> request({
    required String provider,
    required String operation,
    Map<String, Object?> parameters = const {},
    String? id,
  }) {
    final token = _accessToken();
    if (token == null || token.isEmpty) {
      throw StateError('Для запросов к каталогу необходимо войти в аккаунт.');
    }

    return _client.post(
      Uri.parse(_endpoint),
      headers: {
        'apikey': _anonKey,
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'provider': provider,
        'operation': operation,
        if (id != null) 'id': id,
        'params': parameters,
      }),
    );
  }

  static String? _currentAccessToken() =>
      SupabaseConfig.supabase.auth.currentSession?.accessToken;

  void dispose() {
    if (_ownsClient) _client.close();
  }
}
