import 'package:opentool_cli/opentool_cli.dart';
import 'package:test/test.dart';

void main() {
  test('parses a strict Hub tool reference', () {
    final value = ToolReference.parse('litevar/file-tool:1.2.3-rc.1+build.5');
    expect(value.namespace, 'litevar');
    expect(value.name, 'file-tool');
    expect(value.version, '1.2.3-rc.1+build.5');
  });

  test('parses a push reference with an optional namespace', () {
    final short = PushToolReference.parse('file-tool:1.2.3');
    expect(short.namespace, isNull);
    expect(short.name, 'file-tool');
    expect(short.version, '1.2.3');
    expect(short.resolve('litevar').toString(), 'litevar/file-tool:1.2.3');

    final full = PushToolReference.parse('agentos/file-tool:1.2.3');
    expect(full.namespace, 'agentos');
    expect(full.name, 'file-tool');
    expect(full.version, '1.2.3');
  });

  test('rejects invalid names and versions', () {
    for (final value in [
      'file:1.0.0',
      'LiteVar/file:1.0.0',
      'litevar/File:1.0.0',
      'litevar/file:v1.0.0',
      'litevar/file:01.0.0',
      'litevar/file:latest',
      'https://hub/litevar/file:1.0.0',
    ]) {
      expect(
        () => ToolReference.parse(value),
        throwsA(
          isA<HubException>().having((error) => error.exitCode, 'exitCode', 2),
        ),
      );
    }
  });

  test('strict references still require a namespace', () {
    expect(
      () => ToolReference.parse('file:1.0.0'),
      throwsA(
        isA<HubException>().having(
          (error) => error.message,
          'message',
          'Tool reference must be NAMESPACE/TOOL:VERSION',
        ),
      ),
    );
  });
}
