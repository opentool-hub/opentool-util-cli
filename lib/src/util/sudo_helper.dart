import 'dart:convert';
import 'dart:io';
import 'package:logging/logging.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';
import 'package:opentool_daemon/opentool_daemon_utils.dart'
    hide logger, LogModule;
import 'logger.dart';

typedef _CommandRunner =
    Future<ProcessResult> Function(String executable, List<String> arguments);

class SudoRequiredException implements Exception {
  final String message;

  const SudoRequiredException([
    this.message = 'sudo privileges are required to run this command',
  ]);

  @override
  String toString() => message;
}

class SudoHelper {
  SudoHelper({Duration? tokenTtl, _CommandRunner? commandRunner})
    : _tokenTtl = tokenTtl ?? const Duration(minutes: 5),
      _commandRunner = commandRunner ?? ((cmd, args) => Process.run(cmd, args));

  final Duration _tokenTtl;
  final _CommandRunner _commandRunner;

  Future<void> ensureSudoPrivileges() async {
    if (!await _hasSudoPrivileges()) {
      throw const SudoRequiredException();
    }
  }

  Future<String> issueToken() async {
    await ensureSudoPrivileges();

    final token = uniqueId(shorter: false);
    final payload = jsonEncode({
      'tempToken': token,
      'timeoutInSecond': _tokenTtl.inSeconds,
    });
    final file = File(_tokenFilePath);
    await file.parent.create(recursive: true);
    await file.writeAsString(payload);
    logger.log(
      LogModule.manage,
      'sudo.token.write',
      detail: 'path: ${file.path} ttl: ${_tokenTtl.inSeconds}',
      level: Level.FINE,
    );
    return token;
  }

  Future<bool> _hasSudoPrivileges() async {
    if (Platform.isWindows) {
      return _isWindowsAdministrator();
    }
    return _isPosixRoot();
  }

  Future<bool> _isPosixRoot() async {
    final env = Platform.environment;
    if (env['USER'] == 'root' || env.containsKey('SUDO_UID')) {
      return true;
    }
    try {
      final result = await _commandRunner('id', ['-u']);
      if (result.exitCode != 0) return false;
      return result.stdout.toString().trim() == '0';
    } catch (_) {
      return false;
    }
  }

  Future<bool> _isWindowsAdministrator() async {
    try {
      final script =
          '[Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)';
      final result = await _commandRunner('powershell', [
        '-NoProfile',
        '-Command',
        script,
      ]);
      if (result.exitCode != 0) return false;
      return result.stdout.toString().trim().toLowerCase() == 'true';
    } catch (_) {
      return false;
    }
  }

  String get _tokenFilePath =>
      '$OPENTOOL_PATH${Platform.pathSeparator}$SUDO_TOKEN_FILE_NAME';
}
