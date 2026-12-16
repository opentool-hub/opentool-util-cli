import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:opentool_cli/opentool_cli.dart';
import 'package:test/test.dart';

void main() {
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('opentool-ots-');
  });

  tearDown(() {
    temp.deleteSync(recursive: true);
  });

  test('validates manifest variables and detects platform metadata', () async {
    final file = _writeOTS(
      temp,
      {
        'name': 'opentool-server-file',
        'tag': '1.2.3',
        'os': 'linux',
        'cpuArch': 'arm64',
        'build': {
          'args': {'BUILD_TOOL_NAME': 'file-bin'},
          'runs': <String>[],
        },
        'run': {
          'envs': {'TOOL_BIN': r'$BUILD_TOOL_NAME'},
          'workdir': 'dist',
          'entrypoint': r'$TOOL_BIN',
          'cmds': <String>[],
        },
      },
      files: {
        'dist/file-bin': [1, 2, 3],
      },
    );

    final result = await OTSInspector().inspect(
      file,
      ToolReference.parse('litevar/file:1.2.3'),
      linuxAbi: 'musl',
    );

    expect(result.os, 'linux');
    expect(result.arch, 'arm64');
    expect(result.abi, 'glibc');
    expect(result.digest, matches(RegExp(r'^sha256:[a-f0-9]{64}$')));
  });

  test(
    'rejects duplicate ZIP entries even if the decoder merges them',
    () async {
      final file = _writeOTS(
        temp,
        _manifest(),
        files: {
          'dist/file': [1],
          r'dist\file': [2],
        },
      );
      await expectLater(
        OTSInspector().inspect(file, ToolReference.parse('litevar/file:1.0.0')),
        throwsA(
          isA<HubException>()
              .having((e) => e.code, 'code', 'INVALID_OTS')
              .having((e) => e.message, 'message', contains('duplicate')),
        ),
      );
    },
  );

  test('accepts Windows executable suffix resolution', () async {
    final file = _writeOTS(
      temp,
      _manifest(os: 'windows', arch: 'x64'),
      files: {
        'dist/file.exe': [1],
      },
    );

    final result = await OTSInspector().inspect(
      file,
      ToolReference.parse('litevar/file:1.0.0'),
    );

    expect(result.abi, 'native');
  });

  test('prefers a declared manifest ABI over the Linux fallback', () async {
    final manifest = _manifest()..['abi'] = 'musl';
    final file = _writeOTS(
      temp,
      manifest,
      files: {
        'dist/file': [1],
      },
    );

    final result = await OTSInspector().inspect(
      file,
      ToolReference.parse('litevar/file:1.0.0'),
      linuxAbi: 'glibc',
    );

    expect(result.abi, 'musl');
  });

  test('defaults a legacy Linux manifest to glibc', () async {
    final file = _writeOTS(
      temp,
      _manifest(os: 'linux', arch: 'arm64'),
      files: {
        'dist/file': [1],
      },
    );

    final result = await OTSInspector().inspect(
      file,
      ToolReference.parse('litevar/file:1.0.0'),
      linuxAbi: 'musl',
    );

    expect(result.abi, 'glibc');
  });

  test('rejects an ABI that is invalid for the manifest OS', () async {
    final manifest = _manifest(os: 'windows', arch: 'x64')..['abi'] = 'glibc';
    final file = _writeOTS(
      temp,
      manifest,
      files: {
        'dist/file.exe': [1],
      },
    );

    await expectLater(
      OTSInspector().inspect(file, ToolReference.parse('litevar/file:1.0.0')),
      throwsA(
        isA<HubException>().having(
          (error) => error.code,
          'code',
          'INVALID_OTS',
        ),
      ),
    );
  });

  test('rejects missing root manifest and unsafe entrypoint', () async {
    final nested = _writeOTS(
      temp,
      _manifest(),
      manifestName: 'nested/Opentoolfile.json',
      name: 'nested.ots',
      files: {
        'dist/file': [1],
      },
    );
    await expectLater(
      OTSInspector().inspect(nested, ToolReference.parse('litevar/file:1.0.0')),
      throwsA(
        isA<HubException>().having(
          (error) => error.code,
          'code',
          'INVALID_OTS',
        ),
      ),
    );

    final manifest = _manifest();
    (manifest['run'] as Map<String, Object?>)['entrypoint'] = '../../file';
    final unsafe = _writeOTS(
      temp,
      manifest,
      name: 'unsafe.ots',
      files: {
        'file': [1],
      },
    );
    await expectLater(
      OTSInspector().inspect(unsafe, ToolReference.parse('litevar/file:1.0.0')),
      throwsA(isA<HubException>()),
    );
  });

  test('rejects manifest version, tool, and platform mismatches', () async {
    final cases = <Map<String, Object?>>[
      _manifest()..['tag'] = '2.0.0',
      _manifest()..['name'] = 'other',
      _manifest()..['os'] = 'android',
      _manifest()..['cpuArch'] = 'amd64',
    ];
    for (var index = 0; index < cases.length; index++) {
      final file = _writeOTS(
        temp,
        cases[index],
        name: 'invalid-$index.ots',
        files: {
          'dist/file': [1],
        },
      );
      await expectLater(
        OTSInspector().inspect(file, ToolReference.parse('litevar/file:1.0.0')),
        throwsA(isA<HubException>()),
      );
    }
  });
}

Map<String, Object?> _manifest({String os = 'linux', String arch = 'arm64'}) =>
    {
      'name': 'file',
      'tag': '1.0.0',
      'os': os,
      'cpuArch': arch,
      'build': {'args': <String, String>{}, 'runs': <String>[]},
      'run': {
        'envs': <String, String>{},
        'workdir': 'dist',
        'entrypoint': 'file',
        'cmds': <String>[],
      },
    };

File _writeOTS(
  Directory directory,
  Map<String, Object?> manifest, {
  String manifestName = 'Opentoolfile.json',
  String name = 'artifact.ots',
  required Map<String, List<int>> files,
}) {
  final archive = Archive()
    ..addFile(ArchiveFile.string(manifestName, jsonEncode(manifest)));
  for (final entry in files.entries) {
    archive.addFile(ArchiveFile.bytes(entry.key, entry.value));
  }
  final encoded = ZipEncoder().encode(archive);
  final file = File('${directory.path}/$name');
  file.writeAsBytesSync(encoded);
  return file;
}
