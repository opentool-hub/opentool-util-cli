import 'dart:io';

class ShellPrompt {
  final bool colored;
  final Directory? directoryOverride;

  ShellPrompt({
    this.colored = false,
    this.directoryOverride,
  });

  /// Build full prompt, e.g:
  /// [12:30:11] foo@hostname:/home/foo $
  String build() {
    final time = _getTime();
    final user = _getUser();
    final host = _getHost();
    final cwd = _getCwd();
    final symbol = _getSymbol();

    if (!colored) {
      return '[$time] $user@$host:$cwd $symbol ';
    } else {
      return '[${_green(time)}] '
          '${_cyan(user)}@${_cyan(host)}:'
          '${_yellow(cwd)} '
          '$symbol ';
    }
  }

  // -----------------------------
  // Internal Methods
  // -----------------------------

  String _getTime() {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
  }

  String _getUser() {
    return Platform.environment['USER'] ??
        Platform.environment['LOGNAME'] ??
        'user';
  }

  String _getHost() {
    return Platform.localHostname;
  }

  String _getCwd() {
    return directoryOverride?.path ?? Directory.current.path;
  }

  String _getSymbol() {
    try {
      final uid = Process.runSync('id', ['-u']).stdout.toString().trim();
      return uid == '0' ? '#' : r'$';
    } catch (_) {
      // Windows fallback
      return r'$';
    }
  }

  // -----------------------------
  // Color Helpers
  // -----------------------------
  String _green(String s) => '\x1B[32m$s\x1B[0m';
  String _cyan(String s) => '\x1B[36m$s\x1B[0m';
  String _yellow(String s) => '\x1B[33m$s\x1B[0m';
}