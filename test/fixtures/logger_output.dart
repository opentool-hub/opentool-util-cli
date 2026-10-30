import 'dart:convert';
import 'dart:io';
import 'package:logging/logging.dart';
import 'package:opentool_cli/src/util/logger.dart';

void main() {
  ToolLogger(Level.INFO).log(LogModule.tool, 'diagnostic');
  stdout.writeln(jsonEncode({'ok': true}));
}
