// import 'dart:io';
// import 'package:args/args.dart';
// import 'package:opentool_cli/opentool_cli.dart';
// import 'package:opentool_daemon/opentool_daemon_client.dart';
//
// const String CLI_VERSION = "0.1.0";
//
// void main(List<String> arguments) async {
//   final parser = ArgParser();
//
//   parser.addFlag('help', abbr: 'h', negatable: false, help: 'Show help information');
//
//   // --- list ---
//   parser.addCommand('list');
//
//   // --- rename ---
//   parser.addCommand('rename', ArgParser()
//     ..addOption('id', abbr: 'i', help: 'Server ID', mandatory: true)
//     ..addOption('name', abbr: 'n', help: 'New name', mandatory: true));
//
//   // --- call ---
//   parser.addCommand('call', ArgParser()
//     ..addOption('id', abbr: 'i', help: 'OpenToolServer ID', mandatory: true)
//     ..addOption('callId', abbr: 'c', help: 'Call ID', mandatory: true)
//     ..addOption('functionName', abbr: 'f', help: 'Call Function Name', mandatory: true)
//     ..addOption('arguments', abbr: 'a', help: 'Arguments Json String', mandatory: true));
//
//   // --- load ---
//   parser.addCommand('load', ArgParser()
//     ..addOption('id', abbr: 'i', help: 'OpenTool Server ID', mandatory: true));
//
//   // --- stop ---
//   parser.addCommand('stop', ArgParser()
//     ..addOption('id', abbr: 'i', help: 'OpenTool Server ID', mandatory: true));
//
//   // --- remove ---
//   parser.addCommand('rm', ArgParser()
//     ..addOption('id', abbr: 'i', help: 'OpenTool Server ID', mandatory: true));
//
//   // Handle parsing
//   try {
//
//     ArgResults results = parser.parse(arguments);
//
//     if (results['help'] == true) {
//       _printHelp(parser);
//       exit(0);
//     }
//
//     CliService cliService = CliService(daemonClient: DaemonClient());
//
//     final command = results.command;
//     if (command == null) {
//       String result = await cliService.getVersion();
//       print(result);
//       exit(1);
//     }
//
//     final cmdName = command.name;
//
//     switch (cmdName) {
//       case 'list':
//         String result = await cliService.list();
//         print(result);
//         break;
//
//       case 'rename':
//         final id = command['id']!;
//         final name = command['name']!;
//         String result = await cliService.rename(id, name);
//         print(result);
//         break;
//
//       case 'call':
//         final id = command['id']!;
//         final callId = command['callId']!;
//         final functionName = command['functionName']!;
//         final argumentsJson = command['arguments']!;
//         String result = await cliService.call(id, callId, functionName, argumentsJson);
//         print(result);
//         break;
//
//       case 'load':
//         final id = command['id']!;
//         String result = await cliService.load(id);
//         print(result);
//         break;
//
//       case 'stop':
//         final id = command['id']!;
//         String result = await cliService.stop(id);
//         print(result);
//         break;
//
//       case 'rm':
//         final id = command['id']!;
//         String result = await cliService.remove(id);
//         print(result);
//         break;
//
//       default:
//         print('Unknown command: $cmdName\n');
//         _printHelp(parser);
//         exit(1);
//     }
//   } catch (e) {
//     print('❌ Error: $e\n');
//     _printHelp(parser);
//     exit(64); // standard usage error
//   }
// }
//
// void _printHelp(ArgParser parser) {
//   print('OpenTool CLI ($CLI_VERSION) - Manage OpenTool Servers with OpenTool Daemon\n');
//   print('Usage: opentool <command> [options]\n');
//
//   print('Available commands:\n');
//   for (final entry in parser.commands.entries) {
//     final name = entry.key;
//     final usage = entry.value.usage.trimRight();
//     print('Command: $name');
//     print(usage.split('\n').map((line) => '  $line').join('\n'));
//     print('');
//   }
//
//   print('Global options:\n');
//   print(parser.usage);
// }