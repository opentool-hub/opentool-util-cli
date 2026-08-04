import 'package:opentool_cli/opentool_cli.dart';
import 'package:test/test.dart';

void main() {
  const resolver = PushReferenceResolver();

  test('infers the only active publisher namespace', () {
    final resolved = resolver.resolve(
      input: PushToolReference.parse('crawler:0.1.0'),
      workspace: _workspace([
        _membership('agentos'),
        _membership('pending-team', status: 'pending'),
      ]),
    );

    expect(resolved.reference.toString(), 'agentos/crawler:0.1.0');
    expect(resolved.namespaceInferred, isTrue);
  });

  test('uses an explicit namespace from the reference', () {
    final resolved = resolver.resolve(
      input: PushToolReference.parse('agentos/crawler:0.1.0'),
      workspace: _workspace([_membership('agentos'), _membership('litevar')]),
    );

    expect(resolved.reference.toString(), 'agentos/crawler:0.1.0');
    expect(resolved.namespaceInferred, isFalse);
  });

  test('uses --namespace with a short reference', () {
    final resolved = resolver.resolve(
      input: PushToolReference.parse('crawler:0.1.0'),
      workspace: _workspace([_membership('agentos'), _membership('litevar')]),
      namespaceOption: 'litevar',
    );

    expect(resolved.reference.toString(), 'litevar/crawler:0.1.0');
    expect(resolved.namespaceInferred, isFalse);
  });

  test('rejects an omitted namespace when several are active', () {
    expect(
      () => resolver.resolve(
        input: PushToolReference.parse('crawler:0.1.0'),
        workspace: _workspace([_membership('litevar'), _membership('agentos')]),
      ),
      throwsA(
        isA<HubException>()
            .having((error) => error.code, 'code', 'AMBIGUOUS_NAMESPACE')
            .having((error) => error.exitCode, 'exitCode', 2)
            .having(
              (error) => error.message,
              'message',
              contains('agentos, litevar'),
            ),
      ),
    );
  });

  test('rejects a namespace outside active memberships', () {
    expect(
      () => resolver.resolve(
        input: PushToolReference.parse('admin/crawler:0.1.0'),
        workspace: _workspace([_membership('agentos')]),
      ),
      throwsA(
        isA<HubException>()
            .having((error) => error.code, 'code', 'PUBLISHER_ACCESS_DENIED')
            .having((error) => error.exitCode, 'exitCode', 4),
      ),
    );
  });

  test('rejects a short reference when there are no active memberships', () {
    expect(
      () => resolver.resolve(
        input: PushToolReference.parse('crawler:0.1.0'),
        workspace: _workspace([_membership('agentos', status: 'pending')]),
      ),
      throwsA(
        isA<HubException>().having(
          (error) => error.code,
          'code',
          'PUBLISHER_ACCESS_DENIED',
        ),
      ),
    );
  });

  test('rejects --namespace with a fully qualified reference', () {
    expect(
      () => resolver.resolve(
        input: PushToolReference.parse('agentos/crawler:0.1.0'),
        workspace: _workspace([_membership('agentos')]),
        namespaceOption: 'agentos',
      ),
      throwsA(
        isA<HubException>().having(
          (error) => error.code,
          'code',
          'INVALID_INPUT',
        ),
      ),
    );
  });
}

PublisherWorkspace _workspace(List<PublisherMembership> memberships) =>
    PublisherWorkspace(
      const HubUser('user-1', 'User', 'user@example.com'),
      memberships,
      const [],
    );

PublisherMembership _membership(String slug, {String status = 'active'}) =>
    PublisherMembership(
      slug: slug,
      displayName: slug,
      role: 'owner',
      status: status,
    );
