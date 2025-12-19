import 'package:opentool_dart/opentool_server.dart';
import 'mock_tool.dart';

Future<void> main(List<String> args) async {
  CliArguments cliArguments = CliArguments(args).addCustomMultiOption(
    'newValues',
    help:
        'Demo to customize args, will add new values. e.g. --newValues Foo --newValues Bar',
  );

  CliTool tool = MockTool();
  Server server = OpenToolServer(cliTool: tool, cliArguments: cliArguments);
  await server.start();
}
