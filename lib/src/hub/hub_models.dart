import 'hub_error.dart';

Map<String, dynamic> _map(Object? value, String context) {
  if (value is Map<String, dynamic>) return value;
  throw HubException('INVALID_RESPONSE', '$context must be a JSON object');
}

List<dynamic> _list(Object? value, String context) {
  if (value is List<dynamic>) return value;
  throw HubException('INVALID_RESPONSE', '$context must be a JSON array');
}

String _string(Map<String, dynamic> value, String key, String context) {
  final result = value[key];
  if (result is String) return result;
  throw HubException(
    'INVALID_RESPONSE',
    '$context is missing required string "$key"',
  );
}

int _integer(Map<String, dynamic> value, String key, String context) {
  final result = value[key];
  if (result is int) return result;
  throw HubException(
    'INVALID_RESPONSE',
    '$context is missing required integer "$key"',
  );
}

DateTime _date(Map<String, dynamic> value, String key, String context) {
  final raw = _string(value, key, context);
  final result = DateTime.tryParse(raw);
  if (result == null) {
    throw HubException(
      'INVALID_RESPONSE',
      '$context has invalid date-time "$key"',
    );
  }
  return result.toUtc();
}

class CLILoginStart {
  final String deviceCode;
  final String userCode;
  final Uri verificationUrl;
  final DateTime expiresAt;
  final int interval;

  const CLILoginStart({
    required this.deviceCode,
    required this.userCode,
    required this.verificationUrl,
    required this.expiresAt,
    required this.interval,
  });

  factory CLILoginStart.fromJson(Object? value) {
    final json = _map(value, 'CLI login response');
    final verificationUrl = Uri.tryParse(
      _string(json, 'verificationUrl', 'CLI login response'),
    );
    final interval = _integer(json, 'interval', 'CLI login response');
    if (verificationUrl == null || !verificationUrl.hasScheme || interval < 1) {
      throw const HubException(
        'INVALID_RESPONSE',
        'CLI login response contains an invalid URL or interval',
      );
    }
    return CLILoginStart(
      deviceCode: _string(json, 'deviceCode', 'CLI login response'),
      userCode: _string(json, 'userCode', 'CLI login response'),
      verificationUrl: verificationUrl,
      expiresAt: _date(json, 'expiresAt', 'CLI login response'),
      interval: interval,
    );
  }
}

class CLIToken {
  final String accessToken;
  final String tokenType;
  final List<String> scopes;
  final DateTime expiresAt;

  const CLIToken({
    required this.accessToken,
    required this.tokenType,
    required this.scopes,
    required this.expiresAt,
  });

  factory CLIToken.fromJson(Object? value) {
    final json = _map(value, 'CLI token response');
    final accessToken = _string(json, 'accessToken', 'CLI token response');
    final tokenType = _string(json, 'tokenType', 'CLI token response');
    final scopes = _list(json['scopes'], 'CLI token scopes');
    if (!accessToken.startsWith('oth_') ||
        tokenType != 'Bearer' ||
        scopes.any((item) => item is! String)) {
      throw const HubException(
        'INVALID_RESPONSE',
        'CLI token response contains invalid token fields',
      );
    }
    return CLIToken(
      accessToken: accessToken,
      tokenType: tokenType,
      scopes: scopes.cast<String>(),
      expiresAt: _date(json, 'expiresAt', 'CLI token response'),
    );
  }
}

class HubUser {
  final String subject;
  final String displayName;
  final String? email;

  const HubUser(this.subject, this.displayName, this.email);

  factory HubUser.fromJson(Object? value) {
    final json = _map(value, 'publisher user');
    return HubUser(
      _string(json, 'subject', 'publisher user'),
      _string(json, 'displayName', 'publisher user'),
      json['email'] is String ? json['email'] as String : null,
    );
  }

  Map<String, Object?> toJson() => {
    'subject': subject,
    'displayName': displayName,
    if (email != null) 'email': email,
  };
}

class PublisherMembership {
  final String slug;
  final String displayName;
  final String role;
  final String status;

  const PublisherMembership({
    required this.slug,
    required this.displayName,
    required this.role,
    required this.status,
  });

  factory PublisherMembership.fromJson(Object? value) {
    final json = _map(value, 'publisher membership');
    final publisher = _map(json['publisher'], 'publisher');
    return PublisherMembership(
      slug: _string(publisher, 'slug', 'publisher'),
      displayName: _string(publisher, 'displayName', 'publisher'),
      role: _string(json, 'role', 'publisher membership'),
      status: _string(json, 'status', 'publisher membership'),
    );
  }

  Map<String, Object?> toJson() => {
    'publisher': {'slug': slug, 'displayName': displayName},
    'role': role,
    'status': status,
  };
}

class HubArtifact {
  final String id;
  final String os;
  final String arch;
  final String abi;
  final String fileName;
  final int size;
  final String digest;
  final String status;
  final int? addedRevision;

  const HubArtifact({
    required this.id,
    required this.os,
    required this.arch,
    required this.abi,
    required this.fileName,
    required this.size,
    required this.digest,
    required this.status,
    this.addedRevision,
  });

  factory HubArtifact.fromJson(Object? value) {
    final json = _map(value, 'artifact');
    return HubArtifact(
      id: _string(json, 'id', 'artifact'),
      os: _string(json, 'os', 'artifact'),
      arch: _string(json, 'arch', 'artifact'),
      abi: _string(json, 'abi', 'artifact'),
      fileName: _string(json, 'fileName', 'artifact'),
      size: _integer(json, 'size', 'artifact'),
      digest: _string(json, 'digest', 'artifact'),
      status: json['status'] is String ? json['status'] as String : 'uploading',
      addedRevision: json['addedRevision'] is int
          ? json['addedRevision'] as int
          : null,
    );
  }

  String get platformKey => '$os/$arch/$abi';

  Map<String, Object?> toJson() => {
    'id': id,
    'os': os,
    'arch': arch,
    'abi': abi,
    'fileName': fileName,
    'size': size,
    'digest': digest,
    'status': status,
    if (addedRevision != null) 'addedRevision': addedRevision,
  };
}

class HubVersion {
  final String id;
  final String version;
  final String status;
  final String? digest;
  final int? revision;
  final List<HubArtifact> artifacts;

  const HubVersion({
    required this.id,
    required this.version,
    required this.status,
    required this.digest,
    required this.revision,
    required this.artifacts,
  });

  factory HubVersion.fromJson(Object? value) {
    final json = _map(value, 'tool version');
    return HubVersion(
      id: _string(json, 'id', 'tool version'),
      version: _string(json, 'version', 'tool version'),
      status: _string(json, 'status', 'tool version'),
      digest: json['digest'] is String ? json['digest'] as String : null,
      revision: json['revision'] is int ? json['revision'] as int : null,
      artifacts: _list(
        json['artifacts'],
        'tool version artifacts',
      ).map(HubArtifact.fromJson).toList(),
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'version': version,
    'status': status,
    if (digest != null) 'digest': digest,
    if (revision != null) 'revision': revision,
    'artifacts': artifacts.map((item) => item.toJson()).toList(),
  };
}

class ManagedTool {
  final String namespace;
  final String name;
  final String recommendedVersion;
  final List<HubVersion> versions;

  const ManagedTool({
    required this.namespace,
    required this.name,
    required this.recommendedVersion,
    required this.versions,
  });

  factory ManagedTool.fromJson(Object? value) {
    final json = _map(value, 'managed tool');
    return ManagedTool(
      namespace: _string(json, 'namespace', 'managed tool'),
      name: _string(json, 'name', 'managed tool'),
      recommendedVersion: _string(json, 'recommendedVersion', 'managed tool'),
      versions: _list(
        json['versions'],
        'managed tool versions',
      ).map(HubVersion.fromJson).toList(),
    );
  }
}

class PublisherWorkspace {
  final HubUser user;
  final List<PublisherMembership> memberships;
  final List<ManagedTool> tools;

  const PublisherWorkspace(this.user, this.memberships, this.tools);

  factory PublisherWorkspace.fromJson(Object? value) {
    final json = _map(value, 'publisher workspace');
    return PublisherWorkspace(
      HubUser.fromJson(json['user']),
      _list(
        json['memberships'],
        'publisher memberships',
      ).map(PublisherMembership.fromJson).toList(),
      _list(json['tools'], 'managed tools').map(ManagedTool.fromJson).toList(),
    );
  }
}

class CatalogTool {
  final String namespace;
  final String name;
  final String summary;
  final String recommendedVersion;
  final List<Object?> platforms;
  final Map<String, dynamic> raw;

  const CatalogTool({
    required this.namespace,
    required this.name,
    required this.summary,
    required this.recommendedVersion,
    required this.platforms,
    required this.raw,
  });

  factory CatalogTool.fromJson(Object? value) {
    final json = _map(value, 'catalog tool');
    return CatalogTool(
      namespace: _string(json, 'namespace', 'catalog tool'),
      name: _string(json, 'name', 'catalog tool'),
      summary: _string(json, 'summary', 'catalog tool'),
      recommendedVersion: _string(json, 'recommendedVersion', 'catalog tool'),
      platforms: json['platforms'] is List
          ? List<Object?>.from(json['platforms'] as List)
          : const [],
      raw: json,
    );
  }
}

class CatalogResult {
  final List<CatalogTool> items;
  final Map<String, dynamic> raw;

  const CatalogResult(this.items, this.raw);

  factory CatalogResult.fromJson(Object? value) {
    final json = _map(value, 'tool list');
    return CatalogResult(
      _list(
        json['items'],
        'tool list items',
      ).map(CatalogTool.fromJson).toList(),
      json,
    );
  }
}

sealed class UploadAuthorization {
  final Map<String, String> headers;
  final DateTime expiresAt;

  const UploadAuthorization(this.headers, this.expiresAt);

  static UploadAuthorization fromJson(Object? value) {
    final json = _map(value, 'upload authorization');
    final type = _string(json, 'type', 'upload authorization');
    final rawHeaders = _map(json['headers'], 'upload headers');
    final headers = <String, String>{};
    for (final entry in rawHeaders.entries) {
      if (entry.value is! String) {
        throw const HubException(
          'INVALID_RESPONSE',
          'Upload authorization contains a non-string header',
        );
      }
      headers[entry.key] = entry.value as String;
    }
    final expiry = _date(json, 'expiresAt', 'upload authorization');
    if (type == 'presigned-put') {
      final url = Uri.tryParse(_string(json, 'url', 'upload authorization'));
      final method = _string(json, 'method', 'upload authorization');
      if (url == null || !url.hasScheme || method != 'PUT') {
        throw const HubException(
          'INVALID_RESPONSE',
          'Presigned upload authorization is invalid',
        );
      }
      return PresignedPutAuthorization(headers, expiry, method, url);
    }
    if (type == 'aliyun-oss-sts') {
      final endpoint = Uri.tryParse(
        _string(json, 'endpoint', 'upload authorization'),
      );
      if (endpoint == null || !endpoint.hasScheme) {
        throw const HubException(
          'INVALID_RESPONSE',
          'OSS upload endpoint is invalid',
        );
      }
      return AliyunOSSSTSAuthorization(
        headers,
        expiry,
        _string(json, 'region', 'upload authorization'),
        _string(json, 'bucket', 'upload authorization'),
        endpoint,
        _string(json, 'objectKey', 'upload authorization'),
        _string(json, 'accessKeyId', 'upload authorization'),
        _string(json, 'accessKeySecret', 'upload authorization'),
        _string(json, 'securityToken', 'upload authorization'),
      );
    }
    throw HubException(
      'INVALID_RESPONSE',
      'Unsupported upload authorization type "$type"',
    );
  }
}

class PresignedPutAuthorization extends UploadAuthorization {
  final String method;
  final Uri url;

  const PresignedPutAuthorization(
    super.headers,
    super.expiresAt,
    this.method,
    this.url,
  );
}

class AliyunOSSSTSAuthorization extends UploadAuthorization {
  final String region;
  final String bucket;
  final Uri endpoint;
  final String objectKey;
  final String accessKeyId;
  final String accessKeySecret;
  final String securityToken;

  const AliyunOSSSTSAuthorization(
    super.headers,
    super.expiresAt,
    this.region,
    this.bucket,
    this.endpoint,
    this.objectKey,
    this.accessKeyId,
    this.accessKeySecret,
    this.securityToken,
  );
}

class ArtifactUpload {
  final HubArtifact artifact;
  final UploadAuthorization upload;

  const ArtifactUpload(this.artifact, this.upload);

  factory ArtifactUpload.fromJson(Object? value) {
    final json = _map(value, 'artifact upload');
    return ArtifactUpload(
      HubArtifact.fromJson(json['artifact']),
      UploadAuthorization.fromJson(json['upload']),
    );
  }
}

class HubPlatform {
  final String os;
  final String arch;
  final String abi;

  const HubPlatform({required this.os, required this.arch, required this.abi});

  factory HubPlatform.fromJson(Object? value) {
    final json = _map(value, 'platform');
    return HubPlatform(
      os: _string(json, 'os', 'platform'),
      arch: _string(json, 'arch', 'platform'),
      abi: _string(json, 'abi', 'platform'),
    );
  }
}

class ArtifactAppendOperation {
  final String? id;
  final String status;
  final int baseRevision;
  final int? committedRevision;
  final String? versionDigest;
  final List<HubArtifact> artifacts;
  final List<HubPlatform> unchanged;

  const ArtifactAppendOperation({
    required this.id,
    required this.status,
    required this.baseRevision,
    required this.committedRevision,
    required this.versionDigest,
    required this.artifacts,
    required this.unchanged,
  });

  factory ArtifactAppendOperation.fromJson(Object? value) {
    final json = _map(value, 'artifact addition operation');
    return ArtifactAppendOperation(
      id: json['id'] is String ? json['id'] as String : null,
      status: _string(json, 'status', 'artifact addition operation'),
      baseRevision: _integer(
        json,
        'baseRevision',
        'artifact addition operation',
      ),
      committedRevision: json['committedRevision'] is int
          ? json['committedRevision'] as int
          : null,
      versionDigest: json['versionDigest'] is String
          ? json['versionDigest'] as String
          : null,
      artifacts: _list(
        json['artifacts'],
        'artifact addition operation artifacts',
      ).map(HubArtifact.fromJson).toList(),
      unchanged: json['unchanged'] == null
          ? const []
          : _list(
              json['unchanged'],
              'artifact addition operation unchanged platforms',
            ).map(HubPlatform.fromJson).toList(),
    );
  }
}

class ArtifactAppendUpload {
  final ArtifactAppendOperation operation;
  final List<ArtifactUpload> uploads;

  const ArtifactAppendUpload({required this.operation, required this.uploads});

  factory ArtifactAppendUpload.fromJson(Object? value) {
    final json = _map(value, 'artifact addition');
    return ArtifactAppendUpload(
      operation: ArtifactAppendOperation.fromJson(json['operation']),
      uploads: _list(
        json['uploads'],
        'artifact addition uploads',
      ).map(ArtifactUpload.fromJson).toList(),
    );
  }
}
