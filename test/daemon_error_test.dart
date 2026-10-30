import 'package:dio/dio.dart';
import 'package:opentool_cli/src/daemon_error.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';
import 'package:test/test.dart';

void main() {
  test('prints the preserved tool RPC code and business message', () {
    const error = DaemonApiException(
      code: 'TOOL_CALL_FAILED',
      message: 'REVISION_CONFLICT: stale revision',
      statusCode: 422,
      retryable: false,
      details: {'rpcCode': 40902},
    );
    expect(
      formatDaemonError(error),
      'HTTP 422 [TOOL_CALL_FAILED] REVISION_CONFLICT: stale revision\n'
      'Tool RPC code: 40902',
    );
  });

  test('formats a stable daemon error envelope with its code and message', () {
    final request = RequestOptions(path: '/servers/srv-1');
    final error = DioException(
      requestOptions: request,
      response: Response<dynamic>(
        requestOptions: request,
        statusCode: 409,
        data: const {
          'error': {
            'code': 'SERVER_PROTECTED',
            'message': 'Protected servers can only be changed by their manager',
            'retryable': false,
          },
        },
      ),
    );

    expect(
      formatDaemonError(error),
      'HTTP 409 [SERVER_PROTECTED] Protected servers can only be changed by their manager',
    );
  });

  test('formats the public daemon exception without Dio parsing', () {
    const error = DaemonApiException(
      code: 'SERVER_IN_USE',
      message: 'Server is used by a tool',
      retryable: false,
      statusCode: 409,
    );

    expect(
      formatDaemonError(error),
      'HTTP 409 [SERVER_IN_USE] Server is used by a tool',
    );
  });

  test('formats build command diagnostics for terminal output', () {
    const error = DaemonApiException(
      code: 'BUILD_COMMAND_FAILED',
      message: 'Build command failed',
      retryable: false,
      statusCode: 422,
      details: {
        'command': 'dart compile exe bin/main.dart',
        'exitCode': 254,
        'stderr': 'AOT compilation failed',
        'stdout': 'Resolving dependencies...',
      },
    );

    expect(
      formatDaemonError(error),
      'HTTP 422 [BUILD_COMMAND_FAILED] Build command failed\n'
      'Command: dart compile exe bin/main.dart\n'
      'Exit code: 254\n'
      'stderr:\nAOT compilation failed\n'
      'stdout:\nResolving dependencies...',
    );
  });

  test('formats build diagnostics from a Dio error envelope', () {
    final request = RequestOptions(path: '/servers/build');
    final error = DioException(
      requestOptions: request,
      response: Response<dynamic>(
        requestOptions: request,
        statusCode: 422,
        data: const {
          'error': {
            'code': 'BUILD_COMMAND_FAILED',
            'message': 'Build command failed',
            'retryable': false,
            'details': {
              'command': 'dart compile exe bin/main.dart',
              'exitCode': 1,
              'stderr': 'No named parameter with the name cliTool',
            },
          },
        },
      ),
    );

    expect(
      formatDaemonError(error),
      'HTTP 422 [BUILD_COMMAND_FAILED] Build command failed\n'
      'Command: dart compile exe bin/main.dart\n'
      'Exit code: 1\n'
      'stderr:\nNo named parameter with the name cliTool',
    );
  });

  test('formats request IDs and known non-build diagnostics', () {
    const error = DaemonApiException(
      code: 'TOOL_ENDPOINT_CONFLICT',
      message: 'Tool endpoint is already in use',
      retryable: false,
      statusCode: 409,
      requestId: 'req-123',
      details: {
        'host': '127.0.0.1',
        'port': 9010,
        'pids': [42],
      },
    );

    expect(
      formatDaemonError(error),
      'HTTP 409 [TOOL_ENDPOINT_CONFLICT] Tool endpoint is already in use\n'
      'Request ID: req-123\n'
      'Endpoint: 127.0.0.1:9010\n'
      'Listening PIDs: 42',
    );
  });
}
