import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'hub_error.dart';
import 'hub_models.dart';

class HubResponse {
  final int statusCode;
  final Object? json;
  final String body;
  final HttpHeaders headers;

  const HubResponse(this.statusCode, this.json, this.body, this.headers);
}

class HubClient {
  final String registry;
  final String? token;
  final HttpClient httpClient;
  final Duration requestTimeout;
  final int maxAttempts;
  final Random _random;

  HubClient({
    required this.registry,
    this.token,
    HttpClient? httpClient,
    this.requestTimeout = const Duration(seconds: 20),
    this.maxAttempts = 3,
    Random? random,
  }) : httpClient = httpClient ?? HttpClient(),
       _random = random ?? Random.secure();

  Future<HubResponse> request(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    Map<String, String>? headers,
    Set<int> expected = const {200},
  }) async {
    final base = Uri.parse(registry);
    final uri = base.replace(
      path: path,
      queryParameters: query?.isEmpty == true ? null : query,
    );
    HubException? lastError;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        final rawRequest = await httpClient
            .openUrl(method, uri)
            .timeout(requestTimeout);
        rawRequest.persistentConnection = false;
        rawRequest.headers.set(HttpHeaders.acceptHeader, 'application/json');
        if (token != null) {
          rawRequest.headers.set(
            HttpHeaders.authorizationHeader,
            'Bearer $token',
          );
        }
        headers?.forEach(rawRequest.headers.set);
        if (body != null) {
          rawRequest.headers.contentType = ContentType.json;
          rawRequest.write(jsonEncode(body));
        }
        final response = await rawRequest.close().timeout(requestTimeout);
        final responseBody = await utf8.decoder
            .bind(response)
            .join()
            .timeout(requestTimeout);
        final parsed = _decodeSuccessJson(responseBody);
        if (expected.contains(response.statusCode)) {
          return HubResponse(
            response.statusCode,
            parsed,
            responseBody,
            response.headers,
          );
        }
        final error = decodeHubError(
          statusCode: response.statusCode,
          body: responseBody,
          headerRequestId: response.headers.value('x-request-id'),
        );
        if (!_retryableStatus(response.statusCode) || attempt == maxAttempts) {
          throw error;
        }
        lastError = error;
        await Future<void>.delayed(_retryDelay(response.headers, attempt));
      } on HubException {
        rethrow;
      } on TimeoutException catch (error) {
        lastError = HubException(
          'NETWORK_ERROR',
          'Request to Hub timed out',
          details: error.toString(),
        );
        if (attempt == maxAttempts) throw lastError;
        await Future<void>.delayed(_retryDelay(null, attempt));
      } on SocketException catch (error) {
        lastError = HubException(
          'NETWORK_ERROR',
          'Cannot connect to Hub',
          details: error.message,
        );
        if (attempt == maxAttempts) throw lastError;
        await Future<void>.delayed(_retryDelay(null, attempt));
      } on HttpException catch (error) {
        lastError = HubException(
          'NETWORK_ERROR',
          'Hub request failed',
          details: error.message,
        );
        if (attempt == maxAttempts) throw lastError;
        await Future<void>.delayed(_retryDelay(null, attempt));
      }
    }
    throw lastError ??
        const HubException('NETWORK_ERROR', 'Hub request failed');
  }

  Object? _decodeSuccessJson(String body) {
    if (body.trim().isEmpty) return null;
    try {
      return jsonDecode(body);
    } on FormatException {
      throw const HubException('INVALID_RESPONSE', 'Hub returned invalid JSON');
    }
  }

  bool _retryableStatus(int status) =>
      status == 429 || status == 502 || status == 503 || status == 504;

  Duration _retryDelay(HttpHeaders? headers, int attempt) {
    final retryAfter = headers?.value(HttpHeaders.retryAfterHeader);
    final seconds = retryAfter == null ? null : int.tryParse(retryAfter);
    if (seconds != null && seconds >= 0) return Duration(seconds: seconds);
    if (retryAfter != null) {
      try {
        final target = HttpDate.parse(retryAfter).toUtc();
        final remaining = target.difference(DateTime.now().toUtc());
        if (!remaining.isNegative) return remaining;
      } on HttpException {
        // Ignore an invalid Retry-After value and use exponential backoff.
      }
    }
    final millis = (250 * (1 << (attempt - 1))) + _random.nextInt(200);
    return Duration(milliseconds: millis);
  }

  Future<CLILoginStart> beginLogin() async {
    final response = await request(
      'POST',
      '/v1/cli/login',
      expected: const {201},
    );
    return CLILoginStart.fromJson(response.json);
  }

  Future<CLIToken?> exchangeToken(String deviceCode) async {
    final response = await request(
      'POST',
      '/v1/cli/token',
      body: {'deviceCode': deviceCode},
      expected: const {200, 202},
    );
    if (response.statusCode == 202) {
      if (response.json is Map<String, dynamic> &&
          (response.json as Map<String, dynamic>)['status'] ==
              'authorization_pending') {
        return null;
      }
      throw const HubException(
        'INVALID_RESPONSE',
        'Hub returned an invalid pending login response',
      );
    }
    return CLIToken.fromJson(response.json);
  }

  Future<PublisherWorkspace> publisher() async {
    final response = await request('GET', '/v1/publisher');
    return PublisherWorkspace.fromJson(response.json);
  }

  Future<void> logout() async {
    await request('POST', '/v1/cli/logout', expected: const {204, 401});
  }

  Future<CatalogResult> search(Map<String, String> query) async {
    final response = await request('GET', '/v1/tools', query: query);
    return CatalogResult.fromJson(response.json);
  }

  Future<void> createTool({
    required String namespace,
    required String name,
    required String displayName,
    required String summary,
    required String description,
    required List<String> categories,
  }) async {
    await request(
      'POST',
      '/v1/publisher/tools',
      body: {
        'namespace': namespace,
        'name': name,
        'displayName': displayName,
        'summary': summary,
        'description': description,
        'categories': categories,
      },
      expected: const {201},
    );
  }

  Future<HubVersion> createVersion(
    String namespace,
    String name,
    String version,
    String releaseNotes,
  ) async {
    final response = await request(
      'POST',
      '/v1/publisher/tools/${Uri.encodeComponent(namespace)}/'
          '${Uri.encodeComponent(name)}/versions',
      body: {'version': version, 'releaseNotes': releaseNotes},
      expected: const {201},
    );
    return HubVersion.fromJson(response.json);
  }

  Future<ArtifactUpload> createArtifact({
    required String namespace,
    required String name,
    required String version,
    required String idempotencyKey,
    required Map<String, Object?> input,
  }) async {
    final response = await request(
      'POST',
      '/v1/publisher/tools/${Uri.encodeComponent(namespace)}/'
          '${Uri.encodeComponent(name)}/versions/'
          '${Uri.encodeComponent(version)}/artifacts',
      body: input,
      headers: {'Idempotency-Key': idempotencyKey},
      expected: const {201},
    );
    return ArtifactUpload.fromJson(response.json);
  }

  Future<HubArtifact> completeArtifact(
    String artifactId,
    String storageETag, {
    String? storageVersionId,
  }) async {
    final response = await request(
      'POST',
      '/v1/publisher/artifacts/${Uri.encodeComponent(artifactId)}/complete',
      body: {
        'storageETag': storageETag,
        if (storageVersionId != null && storageVersionId.isNotEmpty)
          'storageVersionId': storageVersionId,
      },
    );
    return HubArtifact.fromJson(response.json);
  }

  Future<ArtifactAppendUpload> beginArtifactAppend({
    required String namespace,
    required String name,
    required String version,
    required String idempotencyKey,
    required List<Map<String, Object?>> artifacts,
  }) async {
    final response = await request(
      'POST',
      '/v1/publisher/tools/${Uri.encodeComponent(namespace)}/'
          '${Uri.encodeComponent(name)}/versions/'
          '${Uri.encodeComponent(version)}/artifact-additions',
      body: {'artifacts': artifacts},
      headers: {'Idempotency-Key': idempotencyKey},
      expected: const {201},
    );
    return ArtifactAppendUpload.fromJson(response.json);
  }

  Future<HubVersion> commitArtifactAppend(String operationId) async {
    final response = await request(
      'POST',
      '/v1/publisher/artifact-additions/'
          '${Uri.encodeComponent(operationId)}/commit',
    );
    return HubVersion.fromJson(response.json);
  }

  Future<void> abortArtifactAppend(String operationId) async {
    await request(
      'DELETE',
      '/v1/publisher/artifact-additions/${Uri.encodeComponent(operationId)}',
      expected: const {204},
    );
  }

  Future<HubVersion> publish(
    String namespace,
    String name,
    String version,
  ) async {
    final response = await request(
      'POST',
      '/v1/publisher/tools/${Uri.encodeComponent(namespace)}/'
          '${Uri.encodeComponent(name)}/versions/'
          '${Uri.encodeComponent(version)}/publish',
    );
    return HubVersion.fromJson(response.json);
  }
}
