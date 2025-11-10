import 'package:args/args.dart';
import 'package:opentool_dart/opentool_dart.dart';
import 'mock_tool.dart';

Future<void> main(List<String> args) async {
  final parser = ArgParser()
    ..addMultiOption('--newValues', help: 'Demo to customize args, will add new values. e.g. --newValues Foo --newValues Bar')
    ..addOption('--toolVersion', help: 'opentool-server version, same as tag')
    ..addOption('--toolHostType', help: '0.0.0.0 or 127.0.0.1')
    ..addOption('--toolPort', help: 'opentool-server http port')
    ..addMultiOption('--toolApiKeys', help: 'opentool-server http secure api keys');
  ArgResults results = parser.parse(args);

  String toolVersion = results['toolVersion'] as String;
  String toolHostType = results['toolHostType'] as String;
  int toolPort = int.parse(results['toolPort'] as String);
  List<String> toolApiKeys = results['toolApiKeys'] as List<String>;
  LaunchInfo launchInfo = LaunchInfo(toolVersion, toolHostType, toolPort, toolApiKeys);

  Tool tool = MockTool();

  OpenToolServer server = OpenToolServer.fromLaunchInfo(tool: tool, launchInfo: launchInfo);
  await server.start();
}
