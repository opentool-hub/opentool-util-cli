import 'dart:io';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:opentool_cli/opentool_cli.dart';
import 'package:test/test.dart';

void main() {
  test(
    'streams a presigned PUT and captures unquoted ETag/version ID',
    () async {
      final temp = Directory.systemTemp.createTempSync('opentool-uploader-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final file = File('${temp.path}/artifact.ots');
      final bytes = List<int>.generate(1024 * 128, (index) => index % 251);
      file.writeAsBytesSync(bytes);
      List<int>? uploaded;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      server.listen((request) async {
        expect(request.method, 'PUT');
        expect(request.headers.value('x-upload-test'), 'yes');
        uploaded = await request.fold<List<int>>(
          <int>[],
          (all, chunk) => all..addAll(chunk),
        );
        request.response
          ..headers.set(HttpHeaders.etagHeader, '"etag-value"')
          ..headers.set('x-oss-version-id', 'version-1');
        await request.response.close();
      });
      final authorization = PresignedPutAuthorization(
        const {
          'Content-Type': 'application/vnd.opentool.ots',
          'x-upload-test': 'yes',
        },
        DateTime.now().toUtc().add(const Duration(minutes: 5)),
        'PUT',
        Uri.parse('http://localhost:${server.port}/upload'),
      );

      final result = await ArtifactUploader().upload(file, authorization);

      expect(uploaded, bytes);
      expect(result.etag, 'etag-value');
      expect(result.versionId, 'version-1');
    },
  );

  for (final oss in [false, true]) {
    final method = oss ? 'OSS' : 'Presigned PUT';
    test('$method maps response body timeouts to NETWORK_ERROR', () async {
      final temp = await Directory.systemTemp.createTemp('opentool-timeout-');
      addTearDown(() => temp.delete(recursive: true));
      final file = File('${temp.path}/artifact.ots')..writeAsBytesSync([1]);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var sentHeaders = false;
      server.listen((request) async {
        await request.drain<void>();
        // Send headers but leave the response body unfinished.
        request.response.bufferOutput = false;
        request.response.write('pending');
        await request.response.flush();
        sentHeaders = true;
      });

      final endpoint = Uri.parse('http://localhost:${server.port}');
      final expires = DateTime.now().toUtc().add(const Duration(minutes: 5));
      final authorization = oss
          ? AliyunOSSSTSAuthorization(
              const {},
              expires,
              'cn-test',
              'test-bucket',
              endpoint,
              'artifact.ots',
              'access-id',
              'access-secret',
              'session-token',
            )
          : PresignedPutAuthorization(const {}, expires, 'PUT', endpoint);
      final uploader = ArtifactUploader(timeout: const Duration(seconds: 1));
      addTearDown(() => uploader.httpClient.close(force: true));
      await expectLater(
        uploader.upload(file, authorization),
        throwsA(
          isA<HubException>().having((e) => e.code, 'code', 'NETWORK_ERROR'),
        ),
      );
      expect(sentHeaders, isTrue);
    });
  }

  test('requires object storage to return ETag', () async {
    final temp = Directory.systemTemp.createTempSync('opentool-uploader-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final file = File('${temp.path}/artifact.ots')..writeAsBytesSync([1]);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((request) async {
      await request.drain<void>();
      await request.response.close();
    });
    final authorization = PresignedPutAuthorization(
      const {},
      DateTime.now().toUtc().add(const Duration(minutes: 5)),
      'PUT',
      Uri.parse('http://localhost:${server.port}/upload'),
    );

    await expectLater(
      ArtifactUploader().upload(file, authorization),
      throwsA(
        isA<HubException>().having(
          (error) => error.code,
          'code',
          'INVALID_RESPONSE',
        ),
      ),
    );
  });

  test('signs and streams an Aliyun OSS STS PUT', () async {
    final temp = Directory.systemTemp.createTempSync('opentool-uploader-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final file = File('${temp.path}/artifact.ots')..writeAsBytesSync([4, 5, 6]);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    String? observedAuthorization;
    String? expectedAuthorization;
    String? observedHost;
    String? observedPath;
    String? observedToken;
    String? observedContentType;
    List<List<int>>? observedBody;
    server.listen((request) async {
      observedHost = request.headers.value(HttpHeaders.hostHeader);
      observedPath = request.uri.path;
      observedToken = request.headers.value('x-oss-security-token');
      observedContentType = request.headers.contentType?.mimeType;
      observedAuthorization = request.headers.value('authorization');
      final date = request.headers.value(HttpHeaders.dateHeader)!;
      const contentType = 'application/vnd.opentool.ots';
      const canonicalHeaders = 'x-oss-security-token:session-token\n';
      const canonicalResource = '/test-bucket/uploads/tool artifact.ots';
      final stringToSign =
          'PUT\n\n$contentType\n$date\n'
          '$canonicalHeaders$canonicalResource';
      final signature = base64.encode(
        Hmac(
          sha1,
          utf8.encode('access-secret'),
        ).convert(utf8.encode(stringToSign)).bytes,
      );
      expectedAuthorization = 'OSS access-id:$signature';
      observedBody = await request.toList();
      request.response.headers.set(HttpHeaders.etagHeader, '"sts-etag"');
      await request.response.close();
    });
    final authorization = AliyunOSSSTSAuthorization(
      const {'Content-Type': 'application/vnd.opentool.ots'},
      DateTime.now().toUtc().add(const Duration(minutes: 5)),
      'cn-test',
      'test-bucket',
      Uri.parse('http://localhost:${server.port}'),
      'uploads/tool artifact.ots',
      'access-id',
      'access-secret',
      'session-token',
    );

    final result = await ArtifactUploader().upload(file, authorization);

    expect(observedHost, 'test-bucket.localhost:${server.port}');
    expect(observedPath, '/uploads/tool%20artifact.ots');
    expect(observedToken, 'session-token');
    expect(observedContentType, 'application/vnd.opentool.ots');
    expect(observedBody, isNotEmpty);
    expect(observedAuthorization, expectedAuthorization);
    expect(result.etag, 'sts-etag');
  });
}
