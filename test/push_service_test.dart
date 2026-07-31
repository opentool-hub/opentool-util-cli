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
}

File _writeOTS(Directory directory) {
  final archive = Archive()
    ..addFile(
      ArchiveFile.string(
        'Opentoolfile.json',
        jsonEncode({
          'name': 'opentool-server-stock',
          'tag': '1.0.0',
          'os': 'macos',
          'cpuArch': 'arm64',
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
  final file = File('${directory.path}/stock.ots');
  file.writeAsBytesSync(ZipEncoder().encode(archive));
  return file;
}
