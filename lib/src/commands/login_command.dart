import 'dart:async';
import 'dart:io';

import 'package:args/args.dart';

import '../command.dart';
import '../hub/credential_store.dart';
import '../hub/hub_error.dart';
import 'hub_command_support.dart';

class LoginCommand implements Command {
  final HubCommandContext context;
  final Future<bool> Function(Uri uri) browserOpener;
  final Future<void> Function(Duration duration) delay;

  LoginCommand(
    this.context, {
    Future<bool> Function(Uri uri)? browserOpener,
    Future<void> Function(Duration duration)? delay,
  }) : browserOpener = browserOpener ?? _openSystemBrowser,
       delay = delay ?? Future<void>.delayed;

  @override
  String get name => 'login';

  @override
  String get description => 'Log in to an OpenTool Hub registry';

  @override
  void configure(ArgParser parser) {
    parser
      ..addOption('registry', help: 'Hub registry origin')
      ..addFlag(
        'token-stdin',
        negatable: false,
        help: 'Read an oth_ token from stdin',
      )
      ..addFlag('json', negatable: false, help: 'Output stable JSON')
      ..addFlag('help', abbr: 'h', negatable: false);
  }

  @override
  Future<void> run(ArgResults results) async {
    final jsonMode = results['json'] as bool;
    if (results['help'] == true) {
      context.out.writeln(
        'Usage: opentool login [REGISTRY] [--registry URL] [--token-stdin] [--json]',
      );
      return;
    }
    await context.guard(jsonMode, () async {
      if (results.rest.length > 1) {
        throw const HubException(
          'INVALID_INPUT',
          'login accepts at most one REGISTRY argument',
        );
      }
      final registry = context.registries.resolve(
        positional: results.rest.firstOrNull,
        option: results['registry'] as String?,
      );
      if (results['token-stdin'] == true) {
        final token = context.readLine()?.trimRight() ?? '';
        if (!token.startsWith('oth_')) {
          throw const HubException(
            'INVALID_INPUT',
            'stdin token must start with "oth_"',
          );
        }
        final client = context.createClient(registry, token: token);
        final workspace = await client.publisher();
        final credential = HubCredential(
          token,
          DateTime.now().toUtc().add(const Duration(days: 30)),
        );
        await context.credentials.write(registry, credential);
        context.config.writeCurrentRegistry(registry);
        if (jsonMode) {
          context.jsonResult({
            'registry': registry,
            'user': workspace.user.toJson(),
            'expiresAt': credential.expiresAt.toIso8601String(),
          });
        } else {
          context.out.writeln(
            'Login succeeded for ${workspace.user.displayName} at $registry.',
          );
        }
        return;
      }

      final client = context.createClient(registry);
      final start = await client.beginLogin();
      context.err.writeln('Opening ${start.verificationUrl}');
      context.err.writeln('Verification code: ${start.userCode}');
      final opened = await browserOpener(start.verificationUrl);
      if (!opened) {
        context.err.writeln(
          'Could not open a browser; open the URL above manually.',
        );
      }
      context.err.writeln('Waiting for browser approval...');

      StreamSubscription<ProcessSignal>? signalSubscription;
      final cancelled = Completer<void>();
      try {
        signalSubscription = ProcessSignal.sigint.watch().listen((_) {
          if (!cancelled.isCompleted) cancelled.complete();
        });
      } catch (_) {
        // SIGINT streams are not supported on every platform.
      }
      try {
        while (DateTime.now().toUtc().isBefore(start.expiresAt)) {
          final wait = delay(Duration(seconds: start.interval));
          final winner = await Future.any<Object?>([
            wait.then<Object?>((_) => true),
            cancelled.future.then<Object?>((_) => false),
          ]);
          if (winner == false) {
            throw const HubException('LOGIN_CANCELLED', 'Login was cancelled');
          }
          final token = await client.exchangeToken(start.deviceCode);
          if (token == null) continue;
          final credential = HubCredential(token.accessToken, token.expiresAt);
          await context.credentials.write(registry, credential);
          context.config.writeCurrentRegistry(registry);
          if (jsonMode) {
            context.jsonResult({
              'registry': registry,
              'expiresAt': token.expiresAt.toIso8601String(),
              'scopes': token.scopes,
            });
          } else {
            context.out.writeln(
              'Login succeeded. Token expires at '
              '${token.expiresAt.toIso8601String()}.',
            );
          }
          return;
        }
        throw const HubException(
          'LOGIN_TIMEOUT',
          'Browser login expired; run login again',
        );
      } finally {
        await signalSubscription?.cancel();
      }
    });
  }

  static Future<bool> _openSystemBrowser(Uri uri) async {
    try {
      if (Platform.isMacOS) {
        return (await Process.run('open', [uri.toString()])).exitCode == 0;
      }
      if (Platform.isWindows) {
        return (await Process.run('cmd', [
              '/c',
              'start',
              '',
              uri.toString(),
            ])).exitCode ==
            0;
      }
      return (await Process.run('xdg-open', [uri.toString()])).exitCode == 0;
    } catch (_) {
      return false;
    }
  }
}

extension<T> on List<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
