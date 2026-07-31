import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';

void main(List<String> arguments) {
  if (arguments.length < 3 || arguments.length > 6) {
    stderr.writeln(
      'Usage: create_e2e_ots.dart NAME VERSION OUTPUT [OS] [ARCH] [PAYLOAD]',
    );
    exitCode = 2;
    return;
  }
  final name = arguments[0];
  final version = arguments[1];
  final output = File(arguments[2]);
  final os = arguments.length > 3 ? arguments[3] : 'macos';
  final arch = arguments.length > 4 ? arguments[4] : 'arm64';
  final payload = arguments.length > 5 ? arguments[5] : 'default';
  final executable = 'opentool-server-$name';
  final manifest = {
    'name': executable,
    'tag': version,
    'os': os,
    'cpuArch': arch,
    'build': {
      'args': {'BUILD_TOOL_NAME': executable},
      'runs': <String>[],
    },
    'run': {
      'envs': <String, String>{},
      'workdir': 'dist',
      'entrypoint': r'$BUILD_TOOL_NAME',
      'cmds': <String>[],
    },
  };
  final archive = Archive()
    ..addFile(
      ArchiveFile.string(
        'Opentoolfile.json',
        const JsonEncoder.withIndent('  ').convert(manifest),
      ),
    )
    ..addFile(
      ArchiveFile.string('dist/$executable', '#!/bin/sh\n# $payload\nexit 0\n'),
    );
  output.parent.createSync(recursive: true);
  output.writeAsBytesSync(ZipEncoder().encode(archive));
}
