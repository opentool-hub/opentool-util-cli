import 'dart:io';

import 'package:opentool_cli/opentool_cli.dart';
import 'package:test/test.dart';

void main() {
  test(
    'file credential store isolates credentials by normalized origin',
    () async {
      final temp = Directory.systemTemp.createTempSync('opentool-credentials-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final file = File('${temp.path}/credentials.json');
      final warnings = <String>[];
      final store = FileCredentialStore(file, onWarning: warnings.add);
      final credential = HubCredential('oth_secret', DateTime.utc(2030, 1, 1));

      await store.write('https://EXAMPLE.com/', credential);

      expect(
        (await store.read('https://example.com'))?.accessToken,
        'oth_secret',
      );
      expect(await store.read('https://other.example'), isNull);
      expect(warnings, hasLength(1));
      if (!Platform.isWindows) {
        expect(file.statSync().mode & 0x1ff, 0x180);
      }
    },
  );

  test('refuses an existing credential file with broad permissions', () async {
    if (Platform.isWindows) return;
    final temp = Directory.systemTemp.createTempSync('opentool-credentials-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final file = File('${temp.path}/credentials.json')..writeAsStringSync('{}');
    Process.runSync('chmod', ['644', file.path]);
    final store = FileCredentialStore(file);

    expect(
      () => store.read('https://example.com'),
      throwsA(
        isA<HubException>().having(
          (error) => error.code,
          'code',
          'CREDENTIAL_PERMISSIONS',
        ),
      ),
    );
  });
}
