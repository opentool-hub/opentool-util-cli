import 'dart:io';

import 'package:args/args.dart';

import '../command.dart';
import '../hub/artifact_resolver.dart';
import '../hub/artifact_uploader.dart';
import '../hub/hub_error.dart';
import '../hub/ots_inspector.dart';
import '../hub/push_reference_resolver.dart';
import '../hub/push_service.dart';
import '../hub/tool_ref.dart';
import '../hub/upload_state_store.dart';
import 'hub_command_support.dart';

class PushCommand implements Command {
  final HubCommandContext context;
  final ArtifactResolver artifactResolver;
  final PushReferenceResolver referenceResolver;

  PushCommand(
    this.context, {
    ArtifactResolver? artifactResolver,
    PushReferenceResolver? referenceResolver,
  }) : artifactResolver = artifactResolver ?? ArtifactResolver(),
       referenceResolver = referenceResolver ?? const PushReferenceResolver();

  @override
  String get name => 'push';

  @override
  String get description => 'Publish one or more .ots artifacts to Hub';

  @override
  void configure(ArgParser parser) {
    parser
      ..addOption('registry', help: 'Hub registry origin')
      ..addOption(
        'namespace',
        help: 'Publisher namespace for a short TOOL:VERSION reference',
      )
      ..addOption('release-notes')
      ..addOption('release-notes-file')
      ..addOption(
        'linux-abi',
        defaultsTo: 'glibc',
        allowed: const ['glibc', 'musl'],
        help:
            'Deprecated fallback option; legacy Linux manifests always default to glibc',
      )
      ..addFlag(
        'draft',
        negatable: false,
        help: 'Upload and verify without publishing',
      )
      ..addOption('max-concurrent', defaultsTo: '3')
      ..addFlag(
        'quiet',
        negatable: false,
        help: 'Only print immutable identity',
      )
      ..addFlag('json', negatable: false, help: 'Output stable JSON')
      ..addFlag('help', abbr: 'h', negatable: false);
  }

  @override
  Future<void> run(ArgResults results) async {
    final jsonMode = results['json'] as bool;
    if (results['help'] == true) {
      context.out.writeln(
        'Usage: opentool push [NAMESPACE/]TOOL:VERSION [FILE...] '
        '[--namespace NAMESPACE] [--registry URL] '
        '[--release-notes TEXT|--release-notes-file FILE] '
        '[--draft] [--max-concurrent 1..8] '
        '[--quiet] [--json]',
      );
      return;
    }
    await context.guard(jsonMode, () async {
      if (results.rest.isEmpty) {
        throw const HubException(
          'INVALID_INPUT',
          'push requires a tool reference',
        );
      }
      final referenceInput = PushToolReference.parse(results.rest.first);
      var paths = results.rest.skip(1).toList();
      if (paths.any((path) => !path.toLowerCase().endsWith('.ots'))) {
        throw const HubException(
          'INVALID_INPUT',
          'push accepts only .ots files',
        );
      }
      final inlineNotes = results['release-notes'] as String?;
      final notesFile = results['release-notes-file'] as String?;
      if (inlineNotes != null && notesFile != null) {
        throw const HubException(
          'INVALID_INPUT',
          '--release-notes and --release-notes-file are mutually exclusive',
        );
      }
      final releaseNotes = notesFile == null
          ? inlineNotes ?? ''
          : File(notesFile).readAsStringSync();
      if (releaseNotes.length > 10000) {
        throw const HubException(
          'INVALID_INPUT',
          'Release notes must not exceed 10000 characters',
        );
      }
      final maxConcurrent = int.tryParse(results['max-concurrent'] as String);
      if (maxConcurrent == null || maxConcurrent < 1 || maxConcurrent > 8) {
        throw const HubException(
          'INVALID_INPUT',
          '--max-concurrent must be between 1 and 8',
        );
      }
      final registry = context.registries.resolve(
        option: results['registry'] as String?,
      );
      final credential = await context.requireCredential(registry);
      final quiet = results['quiet'] as bool;
      final client = context.createClient(
        registry,
        token: credential.accessToken,
      );
      final workspace = await client.publisher();
      final resolvedReference = referenceResolver.resolve(
        input: referenceInput,
        workspace: workspace,
        namespaceOption: results['namespace'] as String?,
      );
      final reference = resolvedReference.reference;
      if (resolvedReference.namespaceInferred && !quiet) {
        context.err.writeln(
          'Using namespace ${reference.namespace}; resolved '
          '${reference.toString()}.',
        );
      }
      if (paths.isEmpty) {
        final resolved = artifactResolver.resolve(reference);
        paths = resolved.filePaths;
        if (!quiet) {
          context.err.writeln(
            'Resolved ${paths.length} artifact(s) from '
            '${resolved.serverConfig.path}.',
          );
          for (final missing in resolved.missingArtifacts) {
            context.err.writeln('Skipping missing artifact $missing.');
          }
        }
      }
      final service = PushService(
        client: client,
        inspector: OTSInspector(),
        uploader: ArtifactUploader(),
        stateStore: UploadStateStore(context.config.uploadStateFile),
        onProgress: quiet ? null : context.err.writeln,
      );
      final result = await service.push(
        reference: reference,
        filePaths: paths,
        linuxAbi: results['linux-abi'] as String,
        releaseNotes: releaseNotes,
        draft: results['draft'] as bool,
        maxConcurrent: maxConcurrent,
        workspace: workspace,
      );
      if (jsonMode) {
        context.jsonResult(result.toJson());
        return;
      }
      if (quiet) {
        context.out.writeln(
          result.versionDigest == null
              ? result.reference.toString()
              : '${result.reference}@${result.versionDigest}',
        );
        return;
      }
      if (result.draft) {
        context.out.writeln('Draft:           ${result.reference}');
        context.out.writeln('Artifacts:       ${result.artifactCount}');
      } else {
        context.out.writeln(
          result.alreadyPublished
              ? 'Already published:'
              : result.appendedPlatforms > 0
              ? 'Platforms appended:'
              : 'Published:',
        );
        context.out.writeln('  ${result.reference}');
        if (result.versionRevision != null) {
          context.out.writeln('Version revision: ${result.versionRevision}');
        }
        context.out.writeln(
          'Version digest:   ${result.versionDigest ?? '<missing>'}',
        );
        context.out.writeln('Artifacts:        ${result.artifactCount}');
        if (result.appendedPlatforms > 0) {
          context.out.writeln('Platforms added: ${result.appendedPlatforms}');
        }
        context.out.writeln('Recommended:      ${result.reference.version}');
      }
    });
  }
}
