import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'hub_error.dart';
import 'tool_ref.dart';

class ResolvedArtifactSet {
  final File serverConfig;
  final List<String> filePaths;
  final List<String> missingArtifacts;

  const ResolvedArtifactSet({
    required this.serverConfig,
    required this.filePaths,
    required this.missingArtifacts,
  });
}

class ArtifactResolver {
  final Directory currentDirectory;
  final String resolvedExecutable;
  final Map<String, String> environment;

  ArtifactResolver({
    Directory? currentDirectory,
    String? resolvedExecutable,
    Map<String, String>? environment,
  }) : currentDirectory = currentDirectory ?? Directory.current,
       resolvedExecutable = resolvedExecutable ?? Platform.resolvedExecutable,
       environment = environment ?? Platform.environment;

  ResolvedArtifactSet resolve(ToolReference reference) {
    final serverConfig = _findServerConfig(reference.name);
    if (serverConfig == null) {
      throw HubException(
        'ARTIFACTS_NOT_FOUND',
        'Cannot find server.json for ${reference.name}; run the command from '
            'an OpenTool Server bundle or set OPENTOOL_SERVER_DIR',
        explicitExitCode: 2,
      );
    }

    Object? decoded;
    try {
      decoded = jsonDecode(serverConfig.readAsStringSync());
    } on FormatException {
      throw HubException(
        'INVALID_INPUT',
        'Invalid JSON in ${serverConfig.path}',
      );
    } on FileSystemException catch (error) {
      throw HubException(
        'LOCAL_IO_ERROR',
        'Cannot read ${serverConfig.path}: ${error.message}',
        explicitExitCode: 2,
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw HubException(
        'INVALID_INPUT',
        '${serverConfig.path} must contain a JSON object',
      );
    }
    final id = decoded['id'];
    final version = decoded['version'];
    final platforms = decoded['platforms'];
    if (id != reference.name) {
      throw HubException(
        'INVALID_INPUT',
        'Server id "$id" does not match Tool "${reference.name}"',
      );
    }
    if (version != reference.version) {
      throw HubException(
        'INVALID_INPUT',
        'Server version "$version" does not match "${reference.version}"',
      );
    }
    if (platforms is! Map<String, dynamic> || platforms.isEmpty) {
      throw HubException(
        'INVALID_INPUT',
        '${serverConfig.path} must declare at least one platform artifact',
      );
    }

    final filePaths = <String>[];
    final missingArtifacts = <String>[];
    final entries = platforms.entries.toList()
      ..sort((left, right) => left.key.compareTo(right.key));
    for (final entry in entries) {
      final relativePath = entry.value;
      if (relativePath is! String || relativePath.trim().isEmpty) {
        throw HubException(
          'INVALID_INPUT',
          'Platform ${entry.key} has an invalid artifact path',
        );
      }
      final cleanRelativePath = p.normalize(relativePath.trim());
      if (p.isAbsolute(cleanRelativePath) ||
          cleanRelativePath == '..' ||
          cleanRelativePath.startsWith('..${p.separator}') ||
          p.extension(cleanRelativePath).toLowerCase() != '.ots') {
        throw HubException(
          'INVALID_INPUT',
          'Platform ${entry.key} must reference a safe relative .ots path',
        );
      }
      final artifactPath = p.normalize(
        p.join(serverConfig.parent.path, cleanRelativePath),
      );
      final artifact = File(artifactPath);
      if (artifact.existsSync()) {
        filePaths.add(artifact.absolute.path);
      } else {
        missingArtifacts.add('${entry.key}: ${artifact.absolute.path}');
      }
    }
    if (filePaths.isEmpty) {
      throw HubException(
        'ARTIFACTS_NOT_FOUND',
        'No declared .ots artifacts exist for ${reference.name} in '
            '${serverConfig.parent.path}',
        explicitExitCode: 2,
      );
    }
    return ResolvedArtifactSet(
      serverConfig: serverConfig.absolute,
      filePaths: filePaths,
      missingArtifacts: missingArtifacts,
    );
  }

  File? _findServerConfig(String toolName) {
    final candidates = <String>[];
    final configured = environment['OPENTOOL_SERVER_DIR'];
    if (configured != null && configured.trim().isNotEmpty) {
      _addRootCandidates(candidates, configured.trim(), toolName);
    }

    _addRootCandidates(candidates, currentDirectory.path, toolName);
    for (final directory in _ancestors(currentDirectory)) {
      _addRootCandidates(candidates, directory.path, toolName);
      candidates.add(
        p.join(
          directory.path,
          'agentos_embedded',
          'assets',
          'bin',
          'opentool-server',
          toolName,
          'server.json',
        ),
      );
    }

    final executableDirectory = File(resolvedExecutable).absolute.parent.path;
    _addRootCandidates(candidates, executableDirectory, toolName);
    candidates.addAll([
      p.join(
        executableDirectory,
        'bin',
        'opentool-server',
        toolName,
        'server.json',
      ),
      p.join(
        executableDirectory,
        'data',
        'bin',
        'opentool-server',
        toolName,
        'server.json',
      ),
      p.join(
        executableDirectory,
        '..',
        'Resources',
        'bin',
        'opentool-server',
        toolName,
        'server.json',
      ),
    ]);

    final visited = <String>{};
    for (final candidate in candidates) {
      final normalized = p.normalize(p.absolute(candidate));
      if (visited.add(normalized) && File(normalized).existsSync()) {
        return File(normalized);
      }
    }
    return null;
  }

  void _addRootCandidates(
    List<String> candidates,
    String root,
    String toolName,
  ) {
    candidates.addAll([
      p.join(root, 'server.json'),
      p.join(root, toolName, 'server.json'),
      p.join(root, 'opentool-server', toolName, 'server.json'),
      p.join(root, 'assets', 'bin', 'opentool-server', toolName, 'server.json'),
    ]);
  }

  Iterable<Directory> _ancestors(Directory start) sync* {
    var current = start.absolute;
    for (var depth = 0; depth < 10; depth++) {
      yield current;
      final parent = current.parent;
      if (parent.path == current.path) return;
      current = parent;
    }
  }
}
