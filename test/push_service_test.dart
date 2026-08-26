import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:opentool_cli/opentool_cli.dart';
import 'package:test/test.dart';

void main() {
  test('creates a missing Tool before uploading its first draft', () async {
    final temp = Directory.systemTemp.createTempSync('opentool-push-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final artifact = _writeOTS(temp);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    var toolCreated = false;
    Map<String, dynamic>? createToolBody;

    server.listen((request) async {
      final path = request.uri.path;
      request.response.headers.contentType = ContentType.json;
      if (request.method == 'GET' && path == '/v1/publisher') {
        request.response.write(
          jsonEncode({
            'user': {
              'subject': 'owner',
              'displayName': 'Owner',
              'email': 'owner@example.com',
            },
            'memberships': <Object?>[],
            'tools': toolCreated
                ? [
                    {
                      'namespace': 'litevar',
                      'name': 'stock',
                      'recommendedVersion': '',
                      'versions': <Object?>[],
                    },
                  ]
                : <Object?>[],
          }),
        );
      } else if (request.method == 'POST' && path == '/v1/publisher/tools') {
        createToolBody =
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>;
        toolCreated = true;
        request.response
          ..statusCode = 201
          ..write(jsonEncode({'id': 'tool_stock'}));
      } else if (request.method == 'POST' &&
          path == '/v1/publisher/tools/litevar/stock/versions') {
        request.response
          ..statusCode = 201
          ..write(
            jsonEncode({
              'id': 'version_stock',
              'version': '1.0.0',
              'status': 'draft',
              'artifacts': <Object?>[],
            }),
          );
      } else if (request.method == 'POST' &&
          path ==
              '/v1/publisher/tools/litevar/stock/versions/1.0.0/artifacts') {
        final input =
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>;
        request.response
          ..statusCode = 201
          ..write(
            jsonEncode({
              'artifact': {
                'id': 'artifact_stock',
                ...input,
                'status': 'uploading',
              },
              'upload': {
                'type': 'presigned-put',
                'url': 'http://localhost:${server.port}/upload',
                'method': 'PUT',
                'headers': <String, String>{},
                'expiresAt': DateTime.now()
                    .toUtc()
                    .add(const Duration(minutes: 5))
                    .toIso8601String(),
              },
            }),
          );
      } else if (request.method == 'PUT' && path == '/upload') {
        await request.drain<void>();
        request.response
          ..statusCode = 200
          ..headers.set(HttpHeaders.etagHeader, '"etag-stock"');
      } else if (request.method == 'POST' &&
          path == '/v1/publisher/artifacts/artifact_stock/complete') {
        request.response.write(
          jsonEncode({
            'id': 'artifact_stock',
            'os': 'macos',
            'arch': 'arm64',
            'abi': 'native',
            'fileName': 'stock.ots',
            'size': artifact.lengthSync(),
            'digest': 'sha256:${'0' * 64}',
            'status': 'available',
          }),
        );
      } else {
        request.response
          ..statusCode = 404
          ..write(
            jsonEncode({
              'error': {'code': 'NOT_FOUND', 'message': path},
            }),
          );
      }
      await request.response.close();
    });

    final progress = <String>[];
    final result =
        await PushService(
          client: HubClient(
            registry: 'http://localhost:${server.port}',
            token: 'oth_token',
            maxAttempts: 1,
          ),
          inspector: OTSInspector(),
          uploader: ArtifactUploader(),
          stateStore: UploadStateStore(File('${temp.path}/upload-state.json')),
          onProgress: progress.add,
        ).push(
          reference: ToolReference.parse('litevar/stock:1.0.0'),
          filePaths: [artifact.path],
          linuxAbi: 'glibc',
          releaseNotes: '',
          draft: true,
          maxConcurrent: 1,
        );

    expect(result.draft, isTrue);
    expect(result.artifactCount, 1);
    expect(createToolBody, {
      'namespace': 'litevar',
      'name': 'stock',
      'displayName': 'Stock',
      'summary': 'Stock OpenTool',
      'description': 'Stock OpenTool published with OpenTool CLI.',
      'categories': ['developer-tools'],
    });
    expect(progress, contains('Creating Tool litevar/stock...'));
  });

  test(
    'appends new platforms and skips a concurrent unchanged platform',
    () async {
      final temp = Directory.systemTemp.createTempSync('opentool-append-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final artifact = _writeOTS(temp);
      final digest = await OTSInspector().inspect(
        artifact,
        ToolReference.parse('litevar/stock:1.0.0'),
        linuxAbi: 'glibc',
      );
      final concurrentArtifact = _writeOTS(
        temp,
        os: 'linux',
        arch: 'arm64',
        abi: 'musl',
        fileName: 'stock-linux.ots',
      );
      final concurrentDigest = await OTSInspector().inspect(
        concurrentArtifact,
        ToolReference.parse('litevar/stock:1.0.0'),
        linuxAbi: 'glibc',
      );
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      var publishCalled = false;
      var commitCalled = false;
      var abortCalled = false;
      Map<String, dynamic>? appendBody;
      String? appendIdempotencyKey;

      Map<String, dynamic> remoteArtifact({
        required String id,
        required String os,
        required String arch,
        required String abi,
        required int size,
        required String digest,
      }) => {
        'id': id,
        'os': os,
        'arch': arch,
        'abi': abi,
        'fileName': '$id.ots',
        'size': size,
        'digest': digest,
        'status': 'available',
      };

      final existing = remoteArtifact(
        id: 'artifact_linux',
        os: 'linux',
        arch: 'x64',
        abi: 'glibc',
        size: 10,
        digest: 'sha256:${'a' * 64}',
      );
      final appended = remoteArtifact(
        id: 'artifact_macos',
        os: 'macos',
        arch: 'arm64',
        abi: 'native',
        size: artifact.lengthSync(),
        digest: digest.digest,
      );
      final concurrent = remoteArtifact(
        id: 'artifact_linux_musl',
        os: 'linux',
        arch: 'arm64',
        abi: 'musl',
        size: concurrentArtifact.lengthSync(),
        digest: concurrentDigest.digest,
      )..['addedRevision'] = 2;

      server.listen((request) async {
        final path = request.uri.path;
        request.response.headers.contentType = ContentType.json;
        if (request.method == 'GET' && path == '/v1/publisher') {
          request.response.write(
            jsonEncode({
              'user': {'subject': 'owner', 'displayName': 'Owner'},
              'memberships': <Object?>[],
              'tools': [
                {
                  'namespace': 'litevar',
                  'name': 'stock',
                  'recommendedVersion': '1.0.0',
                  'versions': [
                    {
                      'id': 'version_stock',
                      'version': '1.0.0',
                      'status': 'published',
                      'revision': commitCalled ? 2 : 1,
                      'digest': commitCalled
                          ? 'sha256:${'c' * 64}'
                          : 'sha256:${'b' * 64}',
                      'artifacts': commitCalled
                          ? [existing, concurrent, appended]
                          : [existing],
                    },
                  ],
                },
              ],
            }),
          );
        } else if (request.method == 'POST' &&
            path ==
                '/v1/publisher/tools/litevar/stock/versions/1.0.0/artifact-additions') {
          appendBody =
              jsonDecode(await utf8.decoder.bind(request).join())
                  as Map<String, dynamic>;
          appendIdempotencyKey = request.headers.value('idempotency-key');
          request.response
            ..statusCode = HttpStatus.created
            ..write(
              jsonEncode({
                'operation': {
                  'id': 'append_stock',
                  'status': 'pending',
                  'baseRevision': 2,
                  'artifacts': [appended..['status'] = 'uploading'],
                  'unchanged': [
                    {'os': 'linux', 'arch': 'arm64', 'abi': 'musl'},
                  ],
                  'createdAt': DateTime.now().toUtc().toIso8601String(),
                },
                'uploads': [
                  {
                    'artifact': appended,
                    'upload': {
                      'type': 'presigned-put',
                      'url': 'http://localhost:${server.port}/append-upload',
                      'method': 'PUT',
                      'headers': <String, String>{},
                      'expiresAt': DateTime.now()
                          .toUtc()
                          .add(const Duration(minutes: 5))
                          .toIso8601String(),
                    },
                  },
                ],
              }),
            );
        } else if (request.method == 'PUT' && path == '/append-upload') {
          await request.drain<void>();
          request.response
            ..statusCode = HttpStatus.ok
            ..headers.set(HttpHeaders.etagHeader, '"etag-append"');
        } else if (request.method == 'POST' &&
            path == '/v1/publisher/artifacts/artifact_macos/complete') {
          request.response.write(
            jsonEncode({...appended, 'status': 'available'}),
          );
        } else if (request.method == 'POST' &&
            path == '/v1/publisher/artifact-additions/append_stock/commit') {
          commitCalled = true;
          request.response.write(
            jsonEncode({
              'id': 'version_stock',
              'version': '1.0.0',
              'status': 'published',
              'revision': 3,
              'digest': 'sha256:${'c' * 64}',
              'artifacts': [
                existing,
                concurrent,
                {...appended, 'status': 'available'},
              ],
            }),
          );
        } else if (request.method == 'DELETE' &&
            path == '/v1/publisher/artifact-additions/append_previous') {
          abortCalled = true;
          request.response.statusCode = HttpStatus.noContent;
        } else if (path.endsWith('/publish')) {
          publishCalled = true;
          request.response.statusCode = HttpStatus.internalServerError;
        } else {
          request.response
            ..statusCode = HttpStatus.notFound
            ..write(
              jsonEncode({
                'error': {'code': 'NOT_FOUND', 'message': path},
              }),
            );
        }
        await request.response.close();
      });

      final progress = <String>[];
      final uploadState = UploadStateStore(
        File('${temp.path}/upload-state.json'),
      );
      uploadState.saveAppendOperation(
        [
          'http://localhost:${server.port}',
          'litevar',
          'stock',
          '1.0.0',
        ].join('|'),
        batchKey: 'previous-batch',
        operationId: 'append_previous',
      );
      final result =
          await PushService(
            client: HubClient(
              registry: 'http://localhost:${server.port}',
              token: 'oth_token',
              maxAttempts: 1,
            ),
            inspector: OTSInspector(),
            uploader: ArtifactUploader(),
            stateStore: uploadState,
            onProgress: progress.add,
          ).push(
            reference: ToolReference.parse('litevar/stock:1.0.0'),
            filePaths: [artifact.path, concurrentArtifact.path],
            linuxAbi: 'glibc',
            releaseNotes: '',
            draft: false,
            maxConcurrent: 2,
          );

      expect(appendBody, {
        'artifacts': [concurrentDigest.uploadInput, digest.uploadInput],
      });
      expect(appendIdempotencyKey, startsWith('ots_'));
      expect(commitCalled, isTrue);
      expect(abortCalled, isTrue);
      expect(publishCalled, isFalse);
      expect(result.versionRevision, 3);
      expect(result.versionDigest, 'sha256:${'c' * 64}');
      expect(result.artifactCount, 3);
      expect(result.appendedPlatforms, 1);
      expect(progress, contains('Using published linux/arm64/musl.'));
      expect(progress, contains('Committing 1 new platform(s)...'));
    },
  );
}

File _writeOTS(
  Directory directory, {
  String os = 'macos',
  String arch = 'arm64',
  String? abi,
  String fileName = 'stock.ots',
}) {
  final archive = Archive()
    ..addFile(
      ArchiveFile.string(
        'Opentoolfile.json',
        jsonEncode({
          'name': 'opentool-server-stock',
          'tag': '1.0.0',
          'os': os,
          'cpuArch': arch,
          if (abi != null) 'abi': abi,
          'build': {
            'args': {'BUILD_TOOL_NAME': 'stock'},
            'runs': <String>[],
          },
          'run': {
            'envs': <String, String>{},
            'workdir': 'dist',
            'entrypoint': r'$BUILD_TOOL_NAME',
            'cmds': <String>[],
          },
        }),
      ),
    )
    ..addFile(ArchiveFile.bytes('dist/stock', [1, 2, 3]));
  final file = File('${directory.path}/$fileName');
  file.writeAsBytesSync(ZipEncoder().encode(archive));
  return file;
}
