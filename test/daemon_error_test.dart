import 'package:dio/dio.dart';
import 'package:opentool_cli/src/daemon_error.dart';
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
}
