import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'hub_error.dart';
import 'tool_ref.dart';

class InspectedArtifact {
  final File file;
  final String os;
  final String arch;
  final String abi;
  final int size;
  final String digest;

  const InspectedArtifact({
    required this.file,
    required this.os,
    required this.arch,
    required this.abi,
    required this.size,
    required this.digest,
  });

  String get fileName => p.basename(file.path);
  String get platformKey => '$os/$arch/$abi';

  Map<String, Object?> get uploadInput => {
    'os': os,
    'arch': arch,
    'abi': abi,
    'fileName': fileName,
    'size': size,
    'digest': digest,
  };
}

class OTSInspector {
  static const maxSize = 1073741824;
  static const maxManifestSize = 1024 * 1024;
  static const maxEntries = 50000;
  static const maxExpandedSize = 2 * 1024 * 1024 * 1024;
  static final _variable = RegExp(r'\$[A-Za-z_][A-Za-z0-9_]*');

  Future<InspectedArtifact> inspect(
    File file,
    ToolReference reference, {
    String linuxAbi = 'glibc',
  }) async {
    if (!file.existsSync()) {
      throw HubException('INVALID_OTS', 'File does not exist: ${file.path}');
    }
    final size = file.lengthSync();
    if (size < 1 || size > maxSize) {
      throw HubException(
        'INVALID_OTS',
        'Artifact size must be between 1 and $maxSize bytes: ${file.path}',
      );
    }
    final digestValue = await sha256.bind(file.openRead()).first;
    final digest = 'sha256:$digestValue';

    final input = InputFileStream(file.path);
    final decoder = ZipDecoder();
    Archive archive;
    try {
      archive = decoder.decodeStream(input);
    } catch (_) {
      input.closeSync();
      throw HubException(
        'INVALID_OTS',
        'Artifact is not a readable ZIP: ${file.path}',
      );
    }
    try {
      // Archive keeps only the last entry for each exact name.
      if (decoder.directory.fileHeaders.length != archive.length) {
        throw const HubException(
          'INVALID_OTS',
          'Artifact contains duplicate ZIP entries',
        );
      }
      if (archive.isEmpty || archive.length > maxEntries) {
        throw const HubException(
          'INVALID_OTS',
          'Artifact contains an invalid number of entries',
        );
      }
      final paths = <String>{};
      final files = <String>{};
      ArchiveFile? manifest;
      var expandedSize = 0;
      for (final entry in archive) {
        final name = entry.name;
        final clean = p.posix.normalize(name);
        if (name.contains(r'\') ||
            name.startsWith('/') ||
            clean == '..' ||
            clean.startsWith('../')) {
          throw HubException(
            'INVALID_OTS',
            'Artifact contains unsafe path "$name"',
          );
        }
        if (!paths.add(clean)) {
          throw HubException(
            'INVALID_OTS',
            'Artifact contains duplicate path "$clean"',
          );
        }
        if (entry.isSymbolicLink) {
          throw HubException(
            'INVALID_OTS',
            'Artifact contains unsupported symbolic link "$name"',
          );
        }
        final fileType = entry.mode & 0xf000;
        if (fileType != 0 && fileType != 0x8000 && fileType != 0x4000) {
          throw HubException(
            'INVALID_OTS',
            'Artifact contains unsupported special file "$name"',
          );
        }
        expandedSize += entry.size;
        if (expandedSize > maxExpandedSize) {
          throw const HubException(
            'INVALID_OTS',
            'Artifact expands beyond the 2 GiB limit',
          );
        }
        if (entry.isFile) files.add(clean);
        if (name == 'Opentoolfile.json') {
          if (manifest != null) {
            throw const HubException(
              'INVALID_OTS',
              'Artifact contains duplicate Opentoolfile.json manifests',
            );
          }
          manifest = entry;
        }
      }
      if (manifest == null || manifest.size > maxManifestSize) {
        throw const HubException(
          'INVALID_OTS',
          'Root Opentoolfile.json is missing or too large',
        );
      }
      final bytes = manifest.readBytes();
      if (bytes == null || bytes.length != manifest.size) {
        throw const HubException(
          'INVALID_OTS',
          'Opentoolfile.json cannot be read',
        );
      }
      Object? decoded;
      try {
        decoded = jsonDecode(utf8.decode(bytes));
      } catch (_) {
        throw const HubException(
          'INVALID_OTS',
          'Opentoolfile.json is not valid UTF-8 JSON',
        );
      }
      if (decoded is! Map<String, dynamic>) {
        throw const HubException(
          'INVALID_OTS',
          'Opentoolfile.json must contain an object',
        );
      }
      final manifestJson = decoded;
      final name = _requiredString(manifestJson, 'name');
      final tag = _requiredString(manifestJson, 'tag');
      final os = _requiredString(manifestJson, 'os').toLowerCase();
      final arch = _requiredString(manifestJson, 'cpuArch').toLowerCase();
      final build = _requiredMap(manifestJson, 'build');
      final run = _requiredMap(manifestJson, 'run');
      if (!_matchingToolName(name, reference.name)) {
        throw HubException(
          'INVALID_OTS',
          'Manifest name "$name" does not match tool "${reference.name}"',
        );
      }
      if (tag.trim() != reference.version) {
        throw HubException(
          'INVALID_OTS',
          'Manifest tag "$tag" does not match version "${reference.version}"',
        );
      }
      if (!const {'macos', 'windows', 'linux'}.contains(os)) {
        throw HubException(
          'INVALID_OTS',
          'Manifest os must be macos, windows, or linux; got "$os"',
        );
      }
      if (!const {'arm64', 'x64'}.contains(arch)) {
        throw HubException(
          'INVALID_OTS',
          'Manifest cpuArch must be arm64 or x64; got "$arch"',
        );
      }
      final buildArgs = _stringMap(build['args'], 'build.args');
      final envs = _stringMap(run['envs'], 'run.envs');
      final expandedEnvs = <String, String>{
        for (final entry in envs.entries)
          entry.key: _expand(entry.value, buildArgs, const {}),
      };
      var workdir = run['workdir'];
      if (workdir is! String) {
        throw const HubException(
          'INVALID_OTS',
          'Manifest run.workdir must be a string',
        );
      }
      if (workdir.trim().isEmpty) workdir = '.';
      final entrypoint = run['entrypoint'];
      if (entrypoint is! String || entrypoint.trim().isEmpty) {
        throw const HubException(
          'INVALID_OTS',
          'Manifest run.entrypoint must be a non-empty string',
        );
      }
      final resolvedWorkdir = _expand(workdir.trim(), buildArgs, expandedEnvs);
      final resolvedEntrypoint = _expand(
        entrypoint.trim(),
        buildArgs,
        expandedEnvs,
      );
      if (resolvedWorkdir.contains(r'\') ||
          resolvedEntrypoint.contains(r'\') ||
          p.posix.isAbsolute(resolvedWorkdir) ||
          p.posix.isAbsolute(resolvedEntrypoint)) {
        throw const HubException(
          'INVALID_OTS',
          'Manifest entrypoint must resolve to a safe relative path',
        );
      }
      final executable = p.posix.normalize(
        p.posix.join(resolvedWorkdir, resolvedEntrypoint),
      );
      if (executable == '.' ||
          executable == '..' ||
          executable.startsWith('../')) {
        throw const HubException(
          'INVALID_OTS',
          'Manifest entrypoint escapes the archive root',
        );
      }
      final normalizedExecutable = executable.startsWith('./')
          ? executable.substring(2)
          : executable;
      final candidates = <String>[normalizedExecutable];
      if (os == 'windows' && p.posix.extension(normalizedExecutable).isEmpty) {
        candidates.addAll([
          '$normalizedExecutable.exe',
          '$normalizedExecutable.cmd',
          '$normalizedExecutable.bat',
        ]);
      }
      if (!candidates.any(files.contains)) {
        throw HubException(
          'INVALID_OTS',
          'Manifest entrypoint "$normalizedExecutable" does not exist in the artifact',
        );
      }
      final declaredAbiValue = manifestJson['abi'];
      if (declaredAbiValue != null &&
          (declaredAbiValue is! String || declaredAbiValue.trim().isEmpty)) {
        throw const HubException(
          'INVALID_OTS',
          'Manifest abi must be a non-empty string when present',
        );
      }
      final declaredAbi = declaredAbiValue is String
          ? declaredAbiValue.trim().toLowerCase()
          : null;
      final abi = declaredAbi ?? (os == 'linux' ? 'glibc' : 'native');
      final validAbi = os == 'linux'
          ? const {'glibc', 'musl'}.contains(abi)
          : abi == 'native';
      if (!validAbi) {
        throw HubException(
          'INVALID_OTS',
          'Manifest abi "$abi" is invalid for os "$os"',
        );
      }
      return InspectedArtifact(
        file: file,
        os: os,
        arch: arch,
        abi: abi,
        size: size,
        digest: digest,
      );
    } finally {
      input.closeSync();
    }
  }

  static String _requiredString(Map<String, dynamic> value, String key) {
    final result = value[key];
    if (result is! String || result.trim().isEmpty) {
      throw HubException(
        'INVALID_OTS',
        'Manifest "$key" must be a non-empty string',
      );
    }
    return result;
  }

  static Map<String, dynamic> _requiredMap(
    Map<String, dynamic> value,
    String key,
  ) {
    final result = value[key];
    if (result is! Map<String, dynamic>) {
      throw HubException('INVALID_OTS', 'Manifest "$key" must be an object');
    }
    return result;
  }

  static Map<String, String> _stringMap(Object? value, String field) {
    if (value == null) return const {};
    if (value is! Map<String, dynamic>) {
      throw HubException('INVALID_OTS', 'Manifest $field must be an object');
    }
    final result = <String, String>{};
    for (final entry in value.entries) {
      if (entry.value is! String) {
        throw HubException(
          'INVALID_OTS',
          'Manifest $field values must be strings',
        );
      }
      result[entry.key] = entry.value as String;
    }
    return result;
  }

  static String _expand(
    String value,
    Map<String, String> buildArgs,
    Map<String, String> environment,
  ) {
    return value.replaceAllMapped(_variable, (match) {
      final variable = match.group(0)!;
      final key = variable.substring(1);
      return environment[key] ?? buildArgs[key] ?? variable;
    });
  }

  static bool _matchingToolName(String actual, String expected) {
    String normalize(String value) {
      final normalized = value.trim().toLowerCase();
      return normalized.startsWith('opentool-server-')
          ? normalized.substring('opentool-server-'.length)
          : normalized;
    }

    return normalize(actual).isNotEmpty &&
        normalize(actual) == normalize(expected);
  }
}
