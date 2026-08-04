import 'dart:convert';

class HubException implements Exception {
  final String code;
  final String message;
  final String? requestId;
  final int? statusCode;
  final Object? details;
  final int? explicitExitCode;

  const HubException(
    this.code,
    this.message, {
    this.requestId,
    this.statusCode,
    this.details,
    this.explicitExitCode,
  });

  int get exitCode {
    if (explicitExitCode != null) return explicitExitCode!;
    const argumentCodes = {
      'INVALID_INPUT',
      'INVALID_CATEGORY',
      'ARTIFACT_INVALID',
      'INVALID_REGISTRY',
      'INVALID_REF',
      'INVALID_OTS',
      'AMBIGUOUS_NAMESPACE',
    };
    const authenticationCodes = {
      'UNAUTHENTICATED',
      'AUTHENTICATION_FAILED',
      'CLI_LOGIN_EXPIRED',
      'LOGIN_CANCELLED',
      'LOGIN_TIMEOUT',
    };
    const conflictCodes = {
      'TOOL_ALREADY_EXISTS',
      'VERSION_ALREADY_EXISTS',
      'VERSION_IMMUTABLE',
      'VERSION_NOT_READY',
      'ARTIFACT_UNAVAILABLE',
      'IDEMPOTENCY_CONFLICT',
    };
    if (argumentCodes.contains(code)) return 2;
    if (authenticationCodes.contains(code)) return 3;
    if (code == 'PUBLISHER_ACCESS_DENIED') return 4;
    if (conflictCodes.contains(code)) return 5;
    if (code == 'ARTIFACT_VERIFICATION_FAILED') return 6;
    if (code == 'IDENTITY_PROVIDER_UNAVAILABLE' ||
        code == 'ARTIFACT_STORAGE_UNAVAILABLE' ||
        code == 'NETWORK_ERROR' ||
        code == 'INVALID_RESPONSE') {
      return 7;
    }
    if (statusCode == 401) return 3;
    if (statusCode == 403) return 4;
    if (statusCode == 409) return 5;
    if (statusCode == 422) return 6;
    if (statusCode != null && statusCode! >= 500) return 7;
    if (statusCode != null && statusCode! >= 400 && statusCode! < 500) {
      return 2;
    }
    return 1;
  }

  Map<String, Object?> toJson() => {
    'code': code,
    'message': message,
    if (requestId != null && requestId!.isNotEmpty) 'requestId': requestId,
    if (details != null) 'details': details,
  };

  String format() {
    final suffix = requestId == null || requestId!.isEmpty
        ? ''
        : ' (requestId: $requestId)';
    return '$code: $message$suffix';
  }

  @override
  String toString() => format();
}

HubException decodeHubError({
  required int statusCode,
  required String body,
  String? headerRequestId,
}) {
  final trimmed = body.trim();
  if (trimmed.isNotEmpty) {
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) {
        final rawError = decoded['error'];
        if (rawError is Map<String, dynamic>) {
          final code = rawError['code'];
          final message = rawError['message'];
          if (code is String && message is String) {
            return HubException(
              code,
              message,
              requestId: rawError['requestId'] is String
                  ? rawError['requestId'] as String
                  : headerRequestId,
              statusCode: statusCode,
              details: rawError['details'],
            );
          }
        }
      }
    } on FormatException {
      // Fall through to a stable response error without echoing HTML.
    }
  }
  return HubException(
    'INVALID_RESPONSE',
    'Hub returned HTTP $statusCode with an invalid response body',
    requestId: headerRequestId,
    statusCode: statusCode,
  );
}
