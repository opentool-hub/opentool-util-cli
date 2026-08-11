import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('executable top-level help exposes every supported entry', () async {
    final result = await Process.run(Platform.resolvedExecutable, [
      'run',
      'bin/opentool.dart',
      '--help',
    ]);

    expect(result.exitCode, 0, reason: result.stderr.toString());

    final help = result.stdout.toString();
    for (final expectedLine in [
      'Commands:',
      '  login        Log in to an OpenTool Hub registry',
      '  logout       Revoke the current Hub CLI token',
      '  whoami       Show the current Hub user and memberships',
      '  search       Search public tools in OpenTool Hub',
      '  push         Publish one or more .ots artifacts to Hub',
      '  server       opentool server <command>',
      '  tool         opentool tool <command>',
      'Management:',
      '  -v, --version        Show CLI version',
      '  version              Show CLI and daemon compatibility',
      '  apikey <subcommand>  Manage daemon API keys (sudo)',
      'Shortcuts:',
      '  servers                                List Servers (server ls)',
      '  rms <serverId>                         Remove a Server (server rm)',
      '  run <serverRef> [-h <host>]            Run a Server as a Tool (tool run)',
      '  ps [-a]                                List Tool instances (tool ls)',
      '  stop <toolId>                          Stop a Tool (tool stop)',
      '  rm <toolId>                            Remove a Tool (tool rm)',
      '  build [-f <file>] -t <name[:version]>  Build a Server (server build)',
      '  pull <namespace/name:version>          Pull a Server (server pull)',
      '  export <serverRef> [--output <path>]   Export a Server (server export)',
      '  import <file>                          Import a Server (server import)',
      'Usage: opentool <command> [options]',
      'Run "opentool server --help" or "opentool tool --help" for subcommands.',
    ]) {
      expect(help, contains(expectedLine));
    }
  });
}
