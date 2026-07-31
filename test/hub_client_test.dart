import 'dart:convert';
import 'dart:io';

import 'package:opentool_cli/opentool_cli.dart';
import 'package:test/test.dart';

void main() {
  test(
    'decodes login pending and token responses with unknown fields',
    () async {
      var tokenPolls = 0;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      server.listen((request) async {
        if (request.uri.path == '/v1/cli/login') {
          request.response
            ..statusCode = 201
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'deviceCode': 'secret',
                'userCode': 'ABCD1234',
                'verificationUrl': 'http://localhost:3001/cli/login?code=A',
                'expiresAt': DateTime.now()
                    .toUtc()
                    .add(const Duration(minutes: 5))
                    .toIso8601String(),
                'interval': 1,
                'futureField': true,
              }),
            );
        } else if (request.uri.path == '/v1/cli/token') {
          tokenPolls++;
          request.response.headers.contentType = ContentType.json;
          if (tokenPolls == 1) {
            request.response
              ..statusCode = 202
              ..write(jsonEncode({'status': 'authorization_pending'}));
          } else {
            request.response.write(
              jsonEncode({
                'accessToken': 'oth_token',
                'tokenType': 'Bearer',
                'scopes': ['publish'],
                'expiresAt': DateTime.utc(2030).toIso8601String(),
              }),
            );
          }
        }
        await request.response.close();
      });
      final client = HubClient(
        registry: 'http://localhost:${server.port}',
        maxAttempts: 1,
      );

      final start = await client.beginLogin();
      expect(start.deviceCode, 'secret');
      expect(await client.exchangeToken(start.deviceCode), isNull);
      expect(
        (await client.exchangeToken(start.deviceCode))?.accessToken,
        'oth_token',
      );
    },
  );

  test('query parameters are encoded by Uri', () async {
    Uri? received;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((request) async {
      received = request.uri;
      request.response
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'items': <Object?>[],
            'pagination': {'page': 1, 'pageSize': 20, 'total': 0},
          }),
        );
      await request.response.close();
    });
    final client = HubClient(
      registry: 'http://localhost:${server.port}',
      maxAttempts: 1,
    );

    await client.search({'q': 'file & crawler', 'category': 'a/b'});

    expect(received?.queryParameters['q'], 'file & crawler');
    expect(received?.queryParameters['category'], 'a/b');
  });

  test('creates a Tool with publisher metadata', () async {
    String? authorization;
    Object? receivedBody;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((request) async {
      authorization = request.headers.value(HttpHeaders.authorizationHeader);
      receivedBody = jsonDecode(await utf8.decoder.bind(request).join());
      request.response
        ..statusCode = 201
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'id': 'tool_stock'}));
      await request.response.close();
    });
    final client = HubClient(
      registry: 'http://localhost:${server.port}',
      token: 'oth_token',
      maxAttempts: 1,
    );

    await client.createTool(
      namespace: 'litevar',
      name: 'stock',
      displayName: 'Stock',
      summary: 'Stock OpenTool',
      description: 'Stock OpenTool published with OpenTool CLI.',
      categories: const ['developer-tools'],
    );

    expect(authorization, 'Bearer oth_token');
    expect(receivedBody, {
      'namespace': 'litevar',
      'name': 'stock',
      'displayName': 'Stock',
      'summary': 'Stock OpenTool',
      'description': 'Stock OpenTool published with OpenTool CLI.',
      'categories': ['developer-tools'],
    });
  });

  test(
    'returns stable errors for JSON, HTML, and empty error bodies',
    () async {
      var count = 0;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      server.listen((request) async {
        count++;
        request.response
          ..statusCode = count == 1 ? 403 : 502
          ..headers.set('x-request-id', 'req-header');
        if (count == 1) {
          request.response
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'error': {
                  'code': 'PUBLISHER_ACCESS_DENIED',
                  'message': 'denied',
                  'requestId': 'req-json',
                },
              }),
            );
        } else if (count == 2) {
          request.response
            ..headers.contentType = ContentType.html
            ..write('<html>proxy failed</html>');
        }
        await request.response.close();
      });
      final client = HubClient(
        registry: 'http://localhost:${server.port}',
        maxAttempts: 1,
      );

      await expectLater(
        client.publisher(),
        throwsA(
          isA<HubException>()
              .having((error) => error.exitCode, 'exitCode', 4)
              .having((error) => error.requestId, 'requestId', 'req-json'),
        ),
      );
      await expectLater(
        client.publisher(),
        throwsA(
          isA<HubException>()
              .having((error) => error.code, 'code', 'INVALID_RESPONSE')
              .having((error) => error.exitCode, 'exitCode', 7),
        ),
      );
      await expectLater(
        client.publisher(),
        throwsA(
          isA<HubException>().having(
            (error) => error.code,
            'code',
            'INVALID_RESPONSE',
          ),
        ),
      );
    },
  );
}
