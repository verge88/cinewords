import 'package:cinewords/services/provider_proxy_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('requests require an authenticated Supabase session', () {
    final proxy = ProviderProxyService(
      endpoint: 'https://proxy.example/functions/v1/provider-proxy',
      anonKey: 'public-test-key',
      accessToken: () => null,
    );
    addTearDown(proxy.dispose);

    expect(
      () => proxy.request(provider: 'kinopoisk', operation: 'movie-list'),
      throwsStateError,
    );
  });
}
