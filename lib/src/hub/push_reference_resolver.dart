import 'hub_error.dart';
import 'hub_models.dart';
import 'tool_ref.dart';

class ResolvedPushReference {
  final ToolReference reference;
  final bool namespaceInferred;

  const ResolvedPushReference(
    this.reference, {
    required this.namespaceInferred,
  });
}

class PushReferenceResolver {
  const PushReferenceResolver();

  ResolvedPushReference resolve({
    required PushToolReference input,
    required PublisherWorkspace workspace,
    String? namespaceOption,
  }) {
    if (input.namespace != null && namespaceOption != null) {
      throw const HubException(
        'INVALID_INPUT',
        '--namespace cannot be used with NAMESPACE/TOOL:VERSION',
      );
    }

    final available = <String>[];
    for (final membership in workspace.memberships) {
      if (membership.status.toLowerCase() == 'active' &&
          !available.contains(membership.slug)) {
        available.add(membership.slug);
      }
    }
    available.sort();

    final explicitNamespace = input.namespace ?? namespaceOption;
    if (explicitNamespace != null) {
      final reference = input.resolve(explicitNamespace);
      if (!available.contains(reference.namespace)) {
        throw HubException(
          'PUBLISHER_ACCESS_DENIED',
          'The logged-in user does not have an active publisher membership '
              'for namespace "${reference.namespace}". Run "opentool whoami" '
              'to list available namespaces.',
          details: {'availableNamespaces': available},
        );
      }
      return ResolvedPushReference(reference, namespaceInferred: false);
    }

    if (available.isEmpty) {
      throw const HubException(
        'PUBLISHER_ACCESS_DENIED',
        'The logged-in user has no active publisher namespace. Run '
            '"opentool whoami" to inspect memberships.',
      );
    }
    if (available.length > 1) {
      throw HubException(
        'AMBIGUOUS_NAMESPACE',
        'Multiple publisher namespaces are available: '
            '${available.join(', ')}. Use NAMESPACE/TOOL:VERSION or '
            '--namespace NAMESPACE.',
        details: {'availableNamespaces': available},
      );
    }
    return ResolvedPushReference(
      input.resolve(available.single),
      namespaceInferred: true,
    );
  }
}
