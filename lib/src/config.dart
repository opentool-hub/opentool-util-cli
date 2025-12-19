import 'dart:convert';
import 'dart:io';
import 'package:json_annotation/json_annotation.dart';
import 'package:logging/logging.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';
import 'package:opentool_dart/opentool_client.dart';
import 'package:yaml/yaml.dart';

part 'config.g.dart';

final Config config = _initConfig();

Config _initConfig() {
  final file = _locateConfigFile();
  Config parsed;
  if (file != null && file.existsSync()) {
    try {
      final configJson =
          jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      parsed = Config.fromJson(configJson);
    } catch (error) {
      stderr.writeln('Failed to read ${file.path}: $error. Using defaults.');
      parsed = Config();
    }
  } else {
    parsed = Config();
  }

  final versionFromPubspec = _getVersionFromPubspec();
  if (versionFromPubspec != null) parsed.version = versionFromPubspec;
  return parsed;
}

File? _locateConfigFile() {
  final candidates = <File>[];

  try {
    final scriptUri = Platform.script;
    if (scriptUri.scheme == 'file') {
      final scriptDir = File.fromUri(scriptUri).parent.path;
      candidates.add(File('$scriptDir${Platform.pathSeparator}config.json'));
    }
  } catch (_) {}

  try {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    candidates.add(File('$exeDir${Platform.pathSeparator}config.json'));
  } catch (_) {}

  candidates.add(
    File(
      '${Directory.current.path}${Platform.pathSeparator}bin${Platform.pathSeparator}config.json',
    ),
  );

  for (final file in candidates) {
    if (file.existsSync()) {
      return file;
    }
  }
  return null;
}

String? _getVersionFromPubspec() {
  String pubspecFilePath =
      '${Directory.current.path}${Platform.pathSeparator}pubspec.yaml';
  File pubspecFile = File(pubspecFilePath);
  if (!pubspecFile.existsSync()) return null;

  String pubspecYamlString = pubspecFile.readAsStringSync();
  final YamlMap pubspecYaml = loadYaml(pubspecYamlString);
  return pubspecYaml['version'];
}

@JsonSerializable(createToJson: false)
class Config {
  String version;
  Server? server;
  Log? log;

  Config({String? version, this.server, this.log})
    : version = version ?? '0.0.0';

  factory Config.fromJson(Map<String, dynamic> json) => _$ConfigFromJson(json);
}

@JsonSerializable(createToJson: false)
class Server {
  String host;
  String prefix;
  int port;

  Server({
    this.host = HostType.LOCALHOST,
    this.prefix = DAEMON_DEFAULT_PREFIX,
    this.port = DAEMON_DEFAULT_PORT,
  });

  factory Server.fromJson(Map<String, dynamic> json) => _$ServerFromJson(json);
}

class Log {
  late Level level;

  Log({this.level = Level.INFO});

  factory Log.fromJson(Map<String, dynamic> json) {
    String levelString = json['level'] as String;
    return Log(level: _convertToLevel(levelString));
  }

  static Level _convertToLevel(String level) {
    switch (level) {
      case "ALL":
        return Level.ALL;
      case "FINEST":
        return Level.FINEST;
      case "FINER":
        return Level.FINER;
      case "FINE":
        return Level.FINE;
      case "CONFIG":
        return Level.CONFIG;
      case "INFO":
        return Level.INFO;
      case "WARNING":
        return Level.WARNING;
      case "SEVERE":
        return Level.SEVERE;
      case "SHOUT":
        return Level.SHOUT;
      case "OFF":
        return Level.OFF;
      default:
        return Level.INFO;
    }
  }
}
