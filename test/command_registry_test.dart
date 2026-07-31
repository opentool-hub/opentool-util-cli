import 'package:args/args.dart';
import 'package:test/test.dart';
import 'dart:io';

import 'package:opentool_cli/opentool_cli.dart';

void main() {
  group('CommandRegistry', () {
    setUp(() => exitCode = 0);
    tearDown(() => exitCode = 0);

    test('does not dispatch when top-level help requested', () async {
      final registry = CommandRegistry();
      final command = _RecordingCommand();
      registry.register(command);

      await registry.run(['--help']);

      expect(command.invocationCount, 0);
    });

    test('dispatches to registered command with parsed arguments', () async {
      final registry = CommandRegistry();
      final command = _RecordingCommand();
      registry.register(command);

      await registry.run(['record', '--value', '42']);

      expect(command.configureCalled, isTrue);
      expect(command.invocationCount, 1);
      expect(command.lastResults?['value'], equals('42'));
    });

    test('handles positional arguments when running command', () async {
      final registry = CommandRegistry();
      final command = _RecordingCommand();
      registry.register(command);

      await registry.run(['record', 'positional']);

      expect(command.lastResults?.rest, contains('positional'));
    });

    test('sets exit code 2 for argument parse errors', () async {
      final registry = CommandRegistry()..register(_RecordingCommand());

      await registry.run(['record', '--unknown']);

      expect(exitCode, 2);
    });
  });
}

class _RecordingCommand implements Command {
  int invocationCount = 0;
  bool configureCalled = false;
  ArgResults? lastResults;

  @override
  String get description => 'records invocations for testing';

  @override
  String get name => 'record';

  @override
  void configure(ArgParser parser) {
    configureCalled = true;
    parser.addOption('value');
  }

  @override
  Future<void> run(ArgResults results) async {
    invocationCount += 1;
    lastResults = results;
  }
}
