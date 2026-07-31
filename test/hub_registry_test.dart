import 'dart:io';

import 'package:opentool_cli/opentool_cli.dart';
import 'package:test/test.dart';

void main() {
  group('registry normalization', () {
    test('normalizes scheme, host, and trailing slash', () {
      expect(
        normalizeRegistry('HTTPS://Example.COM:8443/'),
        'https://example.com:8443',
      );
      expect(
        normalizeRegistry('http://LOCALHOST:8080/'),
        'http://localhost:8080',
      );
    });

    test('rejects unsafe or non-origin URLs', () {
      for (final value in [
        'http://example.com',
        'https://user@example.com',
        'https://example.com/api',
        'https://example.com?q=1',
        'https://example.com/#fragment',
        'example.com',
      ]) {
        expect(() => normalizeRegistry(value), throwsA(isA<HubException>()));
      }
    });
  });

  test(
    'registry resolution follows explicit, env, config, default priority',
    () {
      final temp = Directory.systemTemp.createTempSync('opentool-registry-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final config = HubConfigStore(temp);
      config.writeCurrentRegistry('https://configured.example');
      final resolver = RegistryResolver(
        config,
        environment: {'OPENTOOL_REGISTRY': 'https://env.example'},
      );

      expect(
        resolver.resolve(option: 'https://option.example'),
        'https://option.example',
      );
      expect(
        resolver.resolve(positional: 'https://positional.example'),
        'https://positional.example',
      );
      expect(resolver.resolve(), 'https://env.example');

      final configOnly = RegistryResolver(config, environment: const {});
      expect(configOnly.resolve(), 'https://configured.example');

      final empty = HubConfigStore(
        Directory('${temp.path}${Platform.pathSeparator}empty'),
      );
      expect(
        RegistryResolver(empty, environment: const {}).resolve(),
        officialRegistry,
      );
    },
  );
}
