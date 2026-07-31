import 'dart:convert';
import 'dart:io';

import 'package:opentool_cli/opentool_cli.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory temp;
  late Directory root;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('opentool-resolver-');
    root = Directory(p.join(temp.path, 'opentool-server'))..createSync();
  });

  tearDown(() {
    temp.deleteSync(recursive: true);
  });

  test('resolves every existing platform from server.json', () {
    final toolDirectory = Directory(p.join(root.path, 'stock'))..createSync();
    final macOS = File(p.join(toolDirectory.path, 'darwin-arm64/server.ots'))
      ..createSync(recursive: true)
      ..writeAsBytesSync([1]);
    final linux = File(p.join(toolDirectory.path, 'linux-arm64/server.ots'))
      ..createSync(recursive: true)
      ..writeAsBytesSync([2]);
    File(p.join(toolDirectory.path, 'server.json')).writeAsStringSync(
      jsonEncode({
        'id': 'stock',
        'version': '0.1.0',
        'platforms': {
          'windows-x64': 'windows-x64/server.ots',
          'linux-arm64': 'linux-arm64/server.ots',
          'darwin-arm64': 'darwin-arm64/server.ots',
        },
      }),
    );

    final result = ArtifactResolver(
      currentDirectory: temp,
      resolvedExecutable: p.join(temp.path, 'bin/opentool'),
      environment: {'OPENTOOL_SERVER_DIR': root.path},
    ).resolve(ToolReference.parse('litevar/stock:0.1.0'));

    expect(result.filePaths, [macOS.absolute.path, linux.absolute.path]);
    expect(result.missingArtifacts, [
      'windows-x64: ${p.join(toolDirectory.absolute.path, 'windows-x64/server.ots')}',
    ]);
  });

  test('rejects a server.json version mismatch', () {
    final toolDirectory = Directory(p.join(root.path, 'stock'))..createSync();
    File(p.join(toolDirectory.path, 'server.json')).writeAsStringSync(
      jsonEncode({
        'id': 'stock',
        'version': '0.2.0',
        'platforms': {'darwin-arm64': 'darwin-arm64/server.ots'},
      }),
    );

    expect(
      () => ArtifactResolver(
        currentDirectory: temp,
        environment: {'OPENTOOL_SERVER_DIR': root.path},
      ).resolve(ToolReference.parse('litevar/stock:0.1.0')),
      throwsA(
        isA<HubException>().having(
          (error) => error.message,
          'message',
          contains('does not match "0.1.0"'),
        ),
      ),
    );
  });

  test('rejects artifact paths that escape the Tool directory', () {
    final toolDirectory = Directory(p.join(root.path, 'stock'))..createSync();
    File(p.join(toolDirectory.path, 'server.json')).writeAsStringSync(
      jsonEncode({
        'id': 'stock',
        'version': '0.1.0',
        'platforms': {'darwin-arm64': '../secret.ots'},
      }),
    );

    expect(
      () => ArtifactResolver(
        currentDirectory: temp,
        environment: {'OPENTOOL_SERVER_DIR': root.path},
      ).resolve(ToolReference.parse('litevar/stock:0.1.0')),
      throwsA(isA<HubException>()),
    );
  });
}
