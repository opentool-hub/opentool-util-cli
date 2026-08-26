import 'package:opentool_cli/src/shortcut_expander.dart';
import 'package:opentool_cli/src/command.dart';
import 'package:opentool_cli/src/server_command.dart';
import 'package:opentool_cli/src/tool_command.dart';
import 'package:test/test.dart';

void main() {
  group('ShortcutExpander.expand', () {
    test('servers alias routes to server ls', () {
      expect(
        ShortcutExpander.expand(['servers', '--help']),
        equals([CommandName.server, ServerCommandName.list, '--help']),
      );
    });

    test('rms alias routes to server rm', () {
      expect(
        ShortcutExpander.expand(['rms', 'server-123']),
        equals([CommandName.server, ServerCommandName.remove, 'server-123']),
      );
    });

    test('run alias forwards host flag to tool run', () {
      expect(
        ShortcutExpander.expand(['run', 'srv-1', '-H', '127.0.0.1']),
        equals([
          CommandName.tool,
          ToolCommandName.run,
          '--host',
          '127.0.0.1',
          'srv-1',
        ]),
      );
    });

    test('run alias keeps -h for help when it has no value', () {
      expect(
        ShortcutExpander.expand(['run', '-h']),
        equals([CommandName.tool, ToolCommandName.run, '-h']),
      );
    });

    test('run alias keeps legacy -h host syntax parseable', () {
      expect(
        ShortcutExpander.expand(['run', 'srv-1', '-h', '127.0.0.1']),
        equals([
          CommandName.tool,
          ToolCommandName.run,
          '--host',
          '127.0.0.1',
          'srv-1',
        ]),
      );
    });

    test('ps alias maps -a to --all', () {
      expect(
        ShortcutExpander.expand(['ps', '-a']),
        equals([CommandName.tool, ToolCommandName.list, '--all']),
      );
    });

    test('stop alias targets tool stop', () {
      expect(
        ShortcutExpander.expand(['stop', 'tool-9']),
        equals([CommandName.tool, ToolCommandName.stop, 'tool-9']),
      );
    });

    test('rm alias targets tool rm', () {
      expect(
        ShortcutExpander.expand(['rm', 'tool-9']),
        equals([CommandName.tool, ToolCommandName.remove, 'tool-9']),
      );
    });

    test('build alias infers name/tag and default file', () {
      expect(
        ShortcutExpander.expand(['build', '-t', 'my-server']),
        equals([
          CommandName.server,
          ServerCommandName.build,
          '--file',
          './Opentoolfile',
          '--name',
          'my-server',
          '--tag',
          'latest',
        ]),
      );
    });

    test('build alias applies -f and tag with version', () {
      expect(
        ShortcutExpander.expand(['build', '-f', './Custom', '-t', 'srv:0.1']),
        equals([
          CommandName.server,
          ServerCommandName.build,
          '--file',
          './Custom',
          '--name',
          'srv',
          '--tag',
          '0.1',
        ]),
      );
    });

    test('pull alias routes to server pull', () {
      expect(
        ShortcutExpander.expand(['pull', 'litevar/demo:1.2.3']),
        equals([
          CommandName.server,
          ServerCommandName.pull,
          'litevar/demo:1.2.3',
        ]),
      );
    });

    test('push remains the top-level Hub publish command', () {
      expect(
        ShortcutExpander.expand(['push', 'srv-1']),
        equals(['push', 'srv-1']),
      );
    });

    test('export alias routes to server export', () {
      expect(
        ShortcutExpander.expand(['export', 'srv-1', '--output', './dist']),
        equals([
          CommandName.server,
          ServerCommandName.export,
          'srv-1',
          '--output',
          './dist',
        ]),
      );
    });

    test('import alias forwards the positional file', () {
      expect(
        ShortcutExpander.expand(['import', './native.ots']),
        equals([CommandName.server, ServerCommandName.import, './native.ots']),
      );
    });
  });
}
