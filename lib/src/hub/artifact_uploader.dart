import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'hub_error.dart';
import 'hub_models.dart';

class UploadResult {
  final String etag;
  final String? versionId;

  const UploadResult(this.etag, this.versionId);
}

class ArtifactUploader {
  final HttpClient httpClient;
  final Duration timeout;

  ArtifactUploader({
    HttpClient? httpClient,
    this.timeout = const Duration(minutes: 30),
  }) : httpClient = httpClient ?? HttpClient();

  Future<UploadResult> upload(File file, UploadAuthorization authorization) {
    if (authorization is PresignedPutAuthorization) {
      return _presigned(file, authorization);
    }
    if (authorization is AliyunOSSSTSAuthorization) {
      return _aliyun(file, authorization);
    }
    throw const HubException(
      'INVALID_RESPONSE',
      'Unsupported upload authorization',
    );
  }

  Future<UploadResult> _presigned(
    File file,
    PresignedPutAuthorization authorization,
  ) async {
    try {
      final request = await httpClient
          .openUrl(authorization.method, authorization.url)
          .timeout(timeout);
      request.persistentConnection = false;
      authorization.headers.forEach(request.headers.set);
      request.contentLength = file.lengthSync();
      await request.addStream(file.openRead()).timeout(timeout);
      final response = await request.close().timeout(timeout);
      return await _finish(response);
    } on HubException {
      rethrow;
    } on TimeoutException {
      throw const HubException('NETWORK_ERROR', 'Artifact upload timed out');
    } on SocketException catch (error) {
      throw HubException(
        'NETWORK_ERROR',
        'Artifact upload failed',
        details: error.message,
      );
    }
  }

  Future<UploadResult> _aliyun(
    File file,
    AliyunOSSSTSAuthorization authorization,
  ) async {
    final encodedPath = authorization.objectKey
        .split('/')
        .map(Uri.encodeComponent)
        .join('/');
    final uri = authorization.endpoint.replace(
      host: '${authorization.bucket}.${authorization.endpoint.host}',
      path: '/$encodedPath',
      query: null,
    );
    final date = HttpDate.format(DateTime.now().toUtc());
    final headers = <String, String>{...authorization.headers};
    headers['Date'] = date;
    headers['x-oss-security-token'] = authorization.securityToken;
    final contentType = _headerValue(headers, HttpHeaders.contentTypeHeader);
    final canonicalOSSHeaders =
        (headers.entries
                .where((entry) => entry.key.toLowerCase().startsWith('x-oss-'))
                .map(
                  (entry) => MapEntry(
                    entry.key.toLowerCase(),
                    entry.value.trim().replaceAll(RegExp(r'\s+'), ' '),
                  ),
                )
                .toList()
              ..sort((a, b) => a.key.compareTo(b.key)))
            .map((entry) => '${entry.key}:${entry.value}\n')
            .join();
    final canonicalResource =
        '/${authorization.bucket}/${authorization.objectKey}';
    final stringToSign =
        'PUT\n\n$contentType\n$date\n$canonicalOSSHeaders$canonicalResource';
    final signature = base64.encode(
      Hmac(
        sha1,
        utf8.encode(authorization.accessKeySecret),
      ).convert(utf8.encode(stringToSign)).bytes,
    );
    headers['Authorization'] = 'OSS ${authorization.accessKeyId}:$signature';

    try {
      final request = await httpClient.openUrl('PUT', uri).timeout(timeout);
      request.persistentConnection = false;
      headers.forEach(request.headers.set);
      request.contentLength = file.lengthSync();
      await request.addStream(file.openRead()).timeout(timeout);
      final response = await request.close().timeout(timeout);
      return await _finish(response);
    } on HubException {
      rethrow;
    } on TimeoutException {
      throw const HubException('NETWORK_ERROR', 'OSS upload timed out');
    } on SocketException catch (error) {
      throw HubException(
        'NETWORK_ERROR',
        'OSS upload failed',
        details: error.message,
      );
    }
  }

  String _headerValue(Map<String, String> headers, String name) {
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == name.toLowerCase()) return entry.value;
    }
    return '';
  }

  Future<UploadResult> _finish(HttpClientResponse response) async {
    final body = await utf8.decoder.bind(response).join().timeout(timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HubException(
        'ARTIFACT_STORAGE_UNAVAILABLE',
        'Object storage returned HTTP ${response.statusCode}',
        statusCode: response.statusCode,
        details: body.trim().isEmpty ? null : 'Storage rejected the upload',
      );
    }
    final etag = response.headers.value(HttpHeaders.etagHeader)?.trim();
    if (etag == null || etag.isEmpty) {
      throw const HubException(
        'INVALID_RESPONSE',
        'Object storage did not return an ETag',
      );
    }
    final normalizedETag =
        etag.startsWith('"') && etag.endsWith('"') && etag.length >= 2
        ? etag.substring(1, etag.length - 1)
        : etag;
    return UploadResult(
      normalizedETag,
      response.headers.value('x-oss-version-id'),
    );
  }
}
