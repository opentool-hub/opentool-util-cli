import 'dart:convert';
import 'dart:io';

import '../hub/credential_store.dart';
import '../hub/hub_client.dart';
import '../hub/hub_error.dart';
import '../hub/registry.dart';

typedef HubClientFactory = HubClient Function(String registry, {String? token});

class HubCommandContext {
  final HubConfigStore config;
  final RegistryResolver registries;
  final CredentialStore credentials;
  final HubClientFactory createClient;
  final IOSink out;
  final IOSink err;
  final String? Function() readLine;

  HubCommandContext({
    required this.config,
    required this.registries,
    required this.credentials,
    HubClientFactory? createClient,
    IOSink? out,
    IOSink? err,
    String? Function()? readLine,
  }) : createClient =
           createClient ??
           ((registry, {token}) => HubClient(registry: registry, token: token)),
       out = out ?? stdout,
       err = err ?? stderr,
       readLine = readLine ?? stdin.readLineSync;

  Future<HubCredential> requireCredential(String registry) async {
    final credential = await credentials.read(registry);
    if (credential == null) {
      throw HubException(
        'UNAUTHENTICATED',
        'Not logged in to $registry; run "opentool login $registry"',
      );
    }
    if (credential.isExpired) {
      throw HubException(
        'UNAUTHENTICATED',
        'Stored token for $registry has expired; log in again',
      );
    }
    return credential;
  }

  Future<void> guard(bool jsonMode, Future<void> Function() action) async {
    try {
      await action();
    } on HubException catch (error) {
      exitCode = error.exitCode;
      if (jsonMode) {
        out.writeln(jsonEncode({'schemaVersion': 1, 'error': error.toJson()}));
      } else {
        err.writeln(error.format());
        if (error.details != null) err.writeln('Details: ${error.details}');
      }
    } on FileSystemException catch (error) {
      exitCode = 2;
      final wrapped = HubException(
        'LOCAL_IO_ERROR',
        error.message,
        explicitExitCode: 2,
      );
      if (jsonMode) {
        out.writeln(
          jsonEncode({'schemaVersion': 1, 'error': wrapped.toJson()}),
        );
      } else {
        err.writeln(wrapped.format());
      }
    } catch (error) {
      exitCode = 1;
      final wrapped = HubException(
        'INTERNAL_ERROR',
        'Unexpected CLI error: $error',
      );
      if (jsonMode) {
        out.writeln(
          jsonEncode({'schemaVersion': 1, 'error': wrapped.toJson()}),
        );
      } else {
        err.writeln(wrapped.format());
      }
    }
  }

  void jsonResult(Object? result) {
    out.writeln(jsonEncode({'schemaVersion': 1, 'result': result}));
  }
}
