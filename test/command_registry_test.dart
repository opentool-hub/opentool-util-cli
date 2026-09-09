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

    test('turns an unhandled command exception into exit code 1', () async {
      final registry = CommandRegistry()..register(_FailingCommand());

      await registry.run(['fail']);

      expect(exitCode, 1);
    });

    test('top-level help includes management entries and shortcuts', () {
      final registry = CommandRegistry(
        additionalHelpSections: [
          ManageCommand.helpSection,
          ShortcutExpander.helpSection,
        ],
        helpFooter: const [
          'Run "opentool server --help" or "opentool tool --help" for subcommands.',
        ],
      )..register(_RecordingCommand());

      final help = registry.buildHelp();

      expect(help, contains('Commands:'));
      expect(help, contains('record'));
      expect(help, contains('Management:'));
      expect(help, contains('-v, --version'));
      expect(
        help,
        contains('version               Show CLI and daemon compatibility'),
      );
      expect(help, contains('api-key <subcommand>'));
      expect(help, contains('Shortcuts:'));
      for (final shortcut in [
        'servers',
        'run',
        'ps',
        'stop',
        'rm',
        'build',
        'pull',
        'export',
        'import',
      ]) {
        expect(
          help,
          contains(
            RegExp('^  ${RegExp.escape(shortcut)}(?:\\s|\$)', multiLine: true),
          ),
        );
      }
      expect(help, contains('opentool server --help'));
      expect(help, contains('opentool tool --help'));
    });
  });
}

class _FailingCommand implements Command {
  @override
  String get description => 'fails for testing';

  @override
  String get name => 'fail';

  @override
  void configure(ArgParser parser) {}

  @override
  Future<void> run(ArgResults results) async {
    throw StateError('daemon request failed');
  }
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
