import 'dart:io';
import 'package:logging/logging.dart';
import '../config.dart';

enum LogModule { manage, server, tool }

late ToolLogger logger = ToolLogger(config.log?.level ?? Level.OFF);

class ToolLogger {
  static final ToolLogger _singleton = ToolLogger._internal();
  static Level _level = Level.INFO;

  factory ToolLogger(Level level) {
    _level = level;
    return _singleton;
  }

  Logger? _logger;
  late File _logFile;

  ToolLogger._internal() {
    _logger = Logger('OpenToolCliLogger');
    Logger.root.level = _level;
    _logFile = File(
      '${Directory.current.path}${Platform.pathSeparator}log${Platform.pathSeparator}cli.log',
    );
    _logFile.createSync(recursive: true);

    Logger.root.onRecord.listen((record) {
      final message =
          '${record.level.name}: ${record.time}: PID $pid: ${record.message}';
      stderr.writeln(message);
      _logFile.writeAsStringSync('$message\n', mode: FileMode.append);
    });
  }

  void log(
    LogModule module,
    String message, {
    String detail = "{}",
    Level level = Level.INFO,
  }) {
    _logger?.log(level, "[${module.name.toUpperCase()}] $message - $detail");
  }
}
