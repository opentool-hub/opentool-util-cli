import 'dart:io';

import 'package:args/args.dart';
import 'package:opentool_cli/opentool_cli.dart';
import 'package:test/test.dart';

void main() {
  late Directory temp;
  late IOSink output;
  late IOSink errors;
  late File outputFile;
  late File errorFile;

  setUp(() {
    exitCode = 0;
    temp = Directory.systemTemp.createTempSync('opentool-login-command-');
    outputFile = File('${temp.path}/stdout');
    errorFile = File('${temp.path}/stderr');
    output = outputFile.openWrite();
    errors = errorFile.openWrite();
  });

  tearDown(() async {
    await output.close();
    await errors.close();
    temp.deleteSync(recursive: true);
    exitCode = 0;
  });

  test('browser login handles pending then success and stores token', () async {
    final config = HubConfigStore(temp);
    final credentials = MemoryCredentialStore();
    final fakeClient = _LoginClient();
    final context = HubCommandContext(
      config: config,
      registries: RegistryResolver(config, environment: const {}),
      credentials: credentials,
      createClient: (registry, {token}) => fakeClient,
      out: output,
      err: errors,
    );
    var browserOpened = false;
    final command = LoginCommand(
      context,
      browserOpener: (uri) async {
        browserOpened = true;
        return true;
      },
      delay: (_) async {},
    );
    final parser = ArgParser();
    command.configure(parser);

    await command.run(parser.parse(['http://localhost:8080', '--json']));
    await output.flush();

    expect(browserOpened, isTrue);
    expect(fakeClient.polls, 2);
    expect(
      (await credentials.read('http://localhost:8080'))?.accessToken,
      'oth_login_token',
    );
    expect(config.readCurrentRegistry(), 'http://localhost:8080');
    expect(outputFile.readAsLinesSync(), hasLength(1));
    expect(outputFile.readAsStringSync(), contains('"schemaVersion":1'));
  });

  test(
    'invalid token stdin does not overwrite an existing credential',
    () async {
      final config = HubConfigStore(temp);
      final credentials = MemoryCredentialStore();
      final original = HubCredential('oth_existing', DateTime.utc(2030));
      await credentials.write('http://localhost:8080', original);
      final context = HubCommandContext(
        config: config,
        registries: RegistryResolver(config, environment: const {}),
        credentials: credentials,
        createClient: (registry, {token}) => _LoginClient(),
        out: output,
        err: errors,
        readLine: () => 'not-a-token',
      );
      final command = LoginCommand(context);
      final parser = ArgParser();
      command.configure(parser);

      await command.run(
        parser.parse(['http://localhost:8080', '--token-stdin', '--json']),
      );
      await output.flush();

      expect(
        (await credentials.read('http://localhost:8080'))?.accessToken,
        original.accessToken,
      );
      expect(outputFile.readAsLinesSync(), hasLength(1));
      expect(outputFile.readAsStringSync(), contains('"code":"INVALID_INPUT"'));
    },
  );
}

class _LoginClient extends HubClient {
  int polls = 0;

  _LoginClient() : super(registry: 'http://localhost:8080');

  @override
  Future<CLILoginStart> beginLogin() async => CLILoginStart(
    deviceCode: 'process-secret',
    userCode: 'ABCD1234',
    verificationUrl: Uri.parse('http://localhost:3001/cli/login?code=A'),
    expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 5)),
    interval: 1,
  );

  @override
  Future<CLIToken?> exchangeToken(String deviceCode) async {
    polls++;
    if (polls == 1) return null;
    return CLIToken(
      accessToken: 'oth_login_token',
      tokenType: 'Bearer',
      scopes: const ['publish'],
      expiresAt: DateTime.utc(2030),
    );
  }
}
