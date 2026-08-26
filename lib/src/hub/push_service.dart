import 'dart:async';
import 'dart:io';

import 'artifact_uploader.dart';
import 'hub_client.dart';
import 'hub_error.dart';
import 'hub_models.dart';
import 'ots_inspector.dart';
import 'tool_ref.dart';
import 'upload_state_store.dart';

class PushResult {
  final ToolReference reference;
  final int? versionRevision;
  final String? versionDigest;
  final int artifactCount;
  final int appendedPlatforms;
  final bool draft;
  final bool alreadyPublished;

  const PushResult({
    required this.reference,
    required this.versionRevision,
    required this.versionDigest,
    required this.artifactCount,
    required this.draft,
    this.appendedPlatforms = 0,
    this.alreadyPublished = false,
  });

  Map<String, Object?> toJson() => {
    'reference': reference.toString(),
    if (versionRevision != null) 'versionRevision': versionRevision,
    if (versionDigest != null) 'versionDigest': versionDigest,
    'artifacts': artifactCount,
    if (appendedPlatforms > 0) 'appendedPlatforms': appendedPlatforms,
    'status': draft
        ? 'draft'
        : alreadyPublished
        ? 'already-published'
        : 'published',
    if (!draft) 'recommendedVersion': reference.version,
  };
}

class PushService {
  final HubClient client;
  final OTSInspector inspector;
  final ArtifactUploader uploader;
  final UploadStateStore stateStore;
  final void Function(String message)? onProgress;

  const PushService({
    required this.client,
    required this.inspector,
    required this.uploader,
    required this.stateStore,
    this.onProgress,
  });

  Future<PushResult> push({
    required ToolReference reference,
    required List<String> filePaths,
    required String linuxAbi,
    required String releaseNotes,
    required bool draft,
    required int maxConcurrent,
    PublisherWorkspace? workspace,
  }) async {
    var currentWorkspace = workspace ?? await client.publisher();
    final artifacts = <InspectedArtifact>[];
    for (final path in filePaths) {
      onProgress?.call('Inspecting $path...');
      artifacts.add(
        await inspector.inspect(File(path), reference, linuxAbi: linuxAbi),
      );
    }
    final platforms = <String>{};
    for (final artifact in artifacts) {
      if (!platforms.add(artifact.platformKey)) {
        throw HubException(
          'INVALID_OTS',
          'Duplicate platform ${artifact.platformKey} in this push',
        );
      }
    }

    var tool = _findTool(currentWorkspace, reference);
    if (tool == null) {
      final displayName = _defaultDisplayName(reference.name);
      onProgress?.call(
        'Creating Tool ${reference.namespace}/${reference.name}...',
      );
      try {
        await client.createTool(
          namespace: reference.namespace,
          name: reference.name,
          displayName: displayName,
          summary: '$displayName OpenTool',
          description: '$displayName OpenTool published with OpenTool CLI.',
          categories: const ['developer-tools'],
        );
      } on HubException catch (error) {
        if (error.code != 'TOOL_ALREADY_EXISTS') rethrow;
      }
      currentWorkspace = await client.publisher();
      tool = _findTool(currentWorkspace, reference);
      if (tool == null) {
        throw HubException(
          'INVALID_RESPONSE',
          'Hub did not return newly created Tool '
              '${reference.namespace}/${reference.name}',
        );
      }
    }
    var version = _findVersion(tool, reference.version);
    if (version == null) {
      onProgress?.call('Creating draft ${reference.toString()}...');
      try {
        version = await client.createVersion(
          reference.namespace,
          reference.name,
          reference.version,
          releaseNotes,
        );
      } on HubException catch (error) {
        if (error.code != 'VERSION_ALREADY_EXISTS') rethrow;
        currentWorkspace = await client.publisher();
        tool = _findTool(currentWorkspace, reference);
        version = tool == null ? null : _findVersion(tool, reference.version);
        if (version == null) rethrow;
      }
    }

    if (version.status == 'published') {
      if (version.revision == null) {
        if (!_sameArtifactSet(version.artifacts, artifacts)) {
          throw HubException(
            'VERSION_IMMUTABLE',
            'Published version ${reference.toString()} has different artifacts',
          );
        }
        return PushResult(
          reference: reference,
          versionRevision: null,
          versionDigest: version.digest,
          artifactCount: version.artifacts.length,
          draft: false,
          alreadyPublished: true,
        );
      }
      return _appendPublished(
        reference: reference,
        version: version,
        artifacts: artifacts,
        maxConcurrent: maxConcurrent,
      );
    }
    if (version.status == 'deprecated' || version.status == 'yanked') {
      throw HubException(
        'VERSION_IMMUTABLE',
        'Version ${reference.toString()} is ${version.status}; use a new version',
      );
    }
    if (version.status != 'draft') {
      throw HubException(
        'VERSION_IMMUTABLE',
        'Version ${reference.toString()} cannot be modified in state ${version.status}',
      );
    }

    final pending = <InspectedArtifact>[];
    for (final local in artifacts) {
      final existing = _artifactForPlatform(version.artifacts, local);
      if (existing?.status == 'available') {
        if (existing!.size == local.size && existing.digest == local.digest) {
          onProgress?.call('Using available ${local.platformKey}.');
          continue;
        }
        throw HubException(
          'VERSION_IMMUTABLE',
          'Platform ${local.platformKey} already has different content',
        );
      }
      if (existing?.status == 'verifying') {
        final verified = await _waitForArtifact(reference, local);
        if (verified?.status == 'available' &&
            verified!.size == local.size &&
            verified.digest == local.digest) {
          continue;
        }
        throw HubException(
          'ARTIFACT_UNAVAILABLE',
          'Platform ${local.platformKey} is still verifying; check Hub Web and retry',
        );
      }
      pending.add(local);
    }

    await _runConcurrent(pending, maxConcurrent, (local) async {
      final stateKey = [
        client.registry,
        reference.namespace,
        reference.name,
        reference.version,
        local.os,
        local.arch,
        local.abi,
        local.digest,
      ].join('|');
      final idempotencyKey = stateStore.getOrCreate(stateKey);
      ArtifactUpload? initialized;
      UploadResult? upload;
      for (var attempt = 1; attempt <= 2; attempt++) {
        onProgress?.call('Initializing ${local.platformKey}...');
        initialized = await client.createArtifact(
          namespace: reference.namespace,
          name: reference.name,
          version: reference.version,
          idempotencyKey: idempotencyKey,
          input: local.uploadInput,
        );
        onProgress?.call('Uploading ${local.fileName}...');
        try {
          upload = await uploader.upload(local.file, initialized.upload);
          break;
        } on HubException catch (error) {
          final retryable =
              error.code == 'NETWORK_ERROR' ||
              error.code == 'ARTIFACT_STORAGE_UNAVAILABLE';
          if (!retryable || attempt == 2) rethrow;
          onProgress?.call(
            'Upload authorization failed; refreshing and retrying '
            '${local.platformKey}...',
          );
        }
      }
      if (initialized == null || upload == null) {
        throw const HubException(
          'ARTIFACT_STORAGE_UNAVAILABLE',
          'Artifact upload could not be completed',
        );
      }
      onProgress?.call('Verifying ${local.platformKey}...');
      await client.completeArtifact(
        initialized.artifact.id,
        upload.etag,
        storageVersionId: upload.versionId,
      );
    });

    if (draft) {
      return PushResult(
        reference: reference,
        versionRevision: null,
        versionDigest: null,
        artifactCount: artifacts.length,
        draft: true,
      );
    }
    onProgress?.call('Publishing ${reference.toString()}...');
    final published = await client.publish(
      reference.namespace,
      reference.name,
      reference.version,
    );
    return PushResult(
      reference: reference,
      versionRevision: published.revision,
      versionDigest: published.digest,
      artifactCount: published.artifacts.length,
      draft: false,
    );
  }

  Future<PushResult> _appendPublished({
    required ToolReference reference,
    required HubVersion version,
    required List<InspectedArtifact> artifacts,
    required int maxConcurrent,
  }) async {
    final additions = <InspectedArtifact>[];
    for (final local in artifacts) {
      final existing = _artifactForPlatform(version.artifacts, local);
      if (existing == null || (existing.addedRevision ?? 0) == 0) {
        additions.add(local);
        continue;
      }
      if (existing.status == 'available' &&
          existing.size == local.size &&
          existing.digest == local.digest) {
        onProgress?.call('Using published ${local.platformKey}.');
        continue;
      }
      throw HubException(
        'PLATFORM_IMMUTABLE',
        'Published platform ${local.platformKey} has different content',
      );
    }
    if (additions.isEmpty) {
      return PushResult(
        reference: reference,
        versionRevision: version.revision,
        versionDigest: version.digest,
        artifactCount: version.artifacts
            .where((artifact) => (artifact.addedRevision ?? 0) > 0)
            .length,
        draft: false,
        alreadyPublished: true,
      );
    }

    additions.sort(
      (left, right) => left.platformKey.compareTo(right.platformKey),
    );
    final stateKey = [
      client.registry,
      reference.namespace,
      reference.name,
      reference.version,
      ...additions.map(
        (item) =>
            [item.platformKey, item.fileName, item.size, item.digest].join('|'),
      ),
    ].join('|');
    final appendScopeKey = [
      client.registry,
      reference.namespace,
      reference.name,
      reference.version,
    ].join('|');
    final previousOperation = stateStore.readAppendOperation(appendScopeKey);
    if (previousOperation != null && previousOperation.batchKey != stateKey) {
      onProgress?.call('Aborting the previous incomplete platform addition...');
      try {
        await client.abortArtifactAppend(previousOperation.operationId);
      } on HubException catch (error) {
        if (error.code != 'ARTIFACT_NOT_FOUND' &&
            error.code != 'PLATFORM_ADDITION_ABORTED' &&
            error.code != 'PLATFORM_IMMUTABLE') {
          rethrow;
        }
      }
      stateStore.clearAppendOperation(
        appendScopeKey,
        batchKey: previousOperation.batchKey,
      );
    }
    final idempotencyKey = stateStore.getOrCreate(stateKey);
    Future<ArtifactAppendUpload> begin() => client.beginArtifactAppend(
      namespace: reference.namespace,
      name: reference.name,
      version: reference.version,
      idempotencyKey: idempotencyKey,
      artifacts: additions.map((item) => item.uploadInput).toList(),
    );

    onProgress?.call('Initializing ${additions.length} new platform(s)...');
    var initialized = await begin();
    if (initialized.operation.status == 'committed') {
      stateStore.clearAppendOperation(appendScopeKey, batchKey: stateKey);
      final appendedCount = initialized.operation.artifacts.length;
      final workspace = await client.publisher();
      final refreshedTool = _findTool(workspace, reference);
      final refreshed = refreshedTool == null
          ? null
          : _findVersion(refreshedTool, reference.version);
      if (refreshed == null) {
        throw const HubException(
          'INVALID_RESPONSE',
          'Hub did not return the committed version addition',
        );
      }
      return PushResult(
        reference: reference,
        versionRevision: refreshed.revision,
        versionDigest: refreshed.digest,
        artifactCount: refreshed.artifacts.length,
        appendedPlatforms: appendedCount,
        draft: false,
        alreadyPublished: appendedCount == 0,
      );
    }
    final initializedOperationId = initialized.operation.id;
    if (initializedOperationId == null || initializedOperationId.isEmpty) {
      throw const HubException(
        'INVALID_RESPONSE',
        'Hub returned an invalid platform addition operation',
      );
    }
    stateStore.saveAppendOperation(
      appendScopeKey,
      batchKey: stateKey,
      operationId: initializedOperationId,
    );

    final stagedAdditions = <InspectedArtifact>[];
    for (final local in additions) {
      if (_appendArtifactFor(initialized, local) != null) {
        stagedAdditions.add(local);
        continue;
      }
      if (_appendUnchangedFor(initialized, local)) {
        onProgress?.call('Using published ${local.platformKey}.');
        continue;
      }
      throw HubException(
        'INVALID_RESPONSE',
        'Hub did not classify platform ${local.platformKey}',
      );
    }

    await _runConcurrent(stagedAdditions, maxConcurrent, (local) async {
      ArtifactUpload? upload = _appendUploadFor(initialized, local);
      final staged = _appendArtifactFor(initialized, local);
      if (upload == null && staged?.status == 'available') return;
      for (var attempt = 1; attempt <= 2; attempt++) {
        if (upload == null) {
          throw HubException(
            'INVALID_RESPONSE',
            'Hub did not authorize upload for ${local.platformKey}',
          );
        }
        onProgress?.call('Uploading ${local.fileName}...');
        try {
          final result = await uploader.upload(local.file, upload.upload);
          onProgress?.call('Verifying ${local.platformKey}...');
          await client.completeArtifact(
            upload.artifact.id,
            result.etag,
            storageVersionId: result.versionId,
          );
          return;
        } on HubException catch (error) {
          final retryable =
              error.code == 'NETWORK_ERROR' ||
              error.code == 'ARTIFACT_STORAGE_UNAVAILABLE';
          if (!retryable || attempt == 2) rethrow;
          onProgress?.call(
            'Upload authorization failed; refreshing and retrying '
            '${local.platformKey}...',
          );
          initialized = await begin();
          upload = _appendUploadFor(initialized, local);
          if (upload == null &&
              _appendArtifactFor(initialized, local)?.status == 'available') {
            return;
          }
        }
      }
    });

    final operationId = initialized.operation.id;
    if (operationId == null || operationId.isEmpty) {
      throw const HubException(
        'INVALID_RESPONSE',
        'Hub returned an invalid platform addition operation',
      );
    }
    onProgress?.call('Committing ${stagedAdditions.length} new platform(s)...');
    final committed = await client.commitArtifactAppend(operationId);
    stateStore.clearAppendOperation(appendScopeKey, batchKey: stateKey);
    return PushResult(
      reference: reference,
      versionRevision: committed.revision,
      versionDigest: committed.digest,
      artifactCount: committed.artifacts.length,
      appendedPlatforms: stagedAdditions.length,
      draft: false,
    );
  }

  ArtifactUpload? _appendUploadFor(
    ArtifactAppendUpload addition,
    InspectedArtifact local,
  ) {
    for (final upload in addition.uploads) {
      if (_samePlatform(upload.artifact, local)) return upload;
    }
    return null;
  }

  HubArtifact? _appendArtifactFor(
    ArtifactAppendUpload addition,
    InspectedArtifact local,
  ) {
    for (final artifact in addition.operation.artifacts) {
      if (_samePlatform(artifact, local)) return artifact;
    }
    return null;
  }

  bool _appendUnchangedFor(
    ArtifactAppendUpload addition,
    InspectedArtifact local,
  ) {
    for (final platform in addition.operation.unchanged) {
      if (platform.os == local.os &&
          platform.arch == local.arch &&
          platform.abi == local.abi) {
        return true;
      }
    }
    return false;
  }

  bool _samePlatform(HubArtifact remote, InspectedArtifact local) =>
      remote.os == local.os &&
      remote.arch == local.arch &&
      remote.abi == local.abi;

  Future<HubArtifact?> _waitForArtifact(
    ToolReference reference,
    InspectedArtifact local,
  ) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      await Future<void>.delayed(const Duration(seconds: 1));
      final workspace = await client.publisher();
      final tool = _findTool(workspace, reference);
      if (tool == null) return null;
      final version = _findVersion(tool, reference.version);
      if (version == null) return null;
      final artifact = _artifactForPlatform(version.artifacts, local);
      if (artifact?.status != 'verifying') return artifact;
    }
    return null;
  }

  ManagedTool? _findTool(
    PublisherWorkspace workspace,
    ToolReference reference,
  ) {
    for (final tool in workspace.tools) {
      if (tool.namespace == reference.namespace &&
          tool.name == reference.name) {
        return tool;
      }
    }
    return null;
  }

  HubVersion? _findVersion(ManagedTool tool, String version) {
    for (final item in tool.versions) {
      if (item.version == version) return item;
    }
    return null;
  }

  String _defaultDisplayName(String name) {
    return name
        .split(RegExp(r'[._-]+'))
        .where((part) => part.isNotEmpty)
        .map(
          (part) => part.length == 1
              ? part.toUpperCase()
              : '${part[0].toUpperCase()}${part.substring(1)}',
        )
        .join(' ');
  }

  HubArtifact? _artifactForPlatform(
    List<HubArtifact> remote,
    InspectedArtifact local,
  ) {
    for (final item in remote) {
      if (item.os == local.os &&
          item.arch == local.arch &&
          item.abi == local.abi) {
        return item;
      }
    }
    return null;
  }

  bool _sameArtifactSet(
    List<HubArtifact> remote,
    List<InspectedArtifact> local,
  ) {
    if (remote.length != local.length) return false;
    for (final item in local) {
      final match = _artifactForPlatform(remote, item);
      if (match == null ||
          match.status != 'available' ||
          match.size != item.size ||
          match.digest != item.digest) {
        return false;
      }
    }
    return true;
  }

  Future<void> _runConcurrent<T>(
    List<T> items,
    int concurrency,
    Future<void> Function(T item) action,
  ) async {
    var index = 0;
    Object? firstError;
    StackTrace? firstStack;
    Future<void> worker() async {
      while (firstError == null) {
        final current = index++;
        if (current >= items.length) return;
        try {
          await action(items[current]);
        } catch (error, stack) {
          firstError ??= error;
          firstStack ??= stack;
          return;
        }
      }
    }

    await Future.wait(
      List.generate(
        concurrency < items.length ? concurrency : items.length,
        (_) => worker(),
      ),
    );
    if (firstError != null) {
      Error.throwWithStackTrace(firstError!, firstStack!);
    }
  }
}
