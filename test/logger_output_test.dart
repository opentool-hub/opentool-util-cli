import 'dart:convert';
import 'dart:io';
import 'package:test/test.dart';

void main() {
  test('enabled diagnostics leave stdout as one JSON document', () async {
    final result = await Process.run(Platform.resolvedExecutable, [
      'run',
      'test/fixtures/logger_output.dart',
    ]);
    expect(result.exitCode, 0);
    expect(jsonDecode(result.stdout as String), {'ok': true});
    expect(result.stderr, contains('diagnostic'));
  });
}
