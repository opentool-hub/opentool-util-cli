import 'package:dio/dio.dart';
import 'package:opentool_cli/src/daemon_error.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';
import 'package:test/test.dart';

void main() {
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
}
