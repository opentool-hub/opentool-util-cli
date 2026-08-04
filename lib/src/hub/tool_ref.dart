import 'hub_error.dart';

final _toolReferenceNamePattern = RegExp(r'^[a-z0-9]+(?:[._-][a-z0-9]+)*$');
final _toolReferenceSemverPattern = RegExp(
  r'^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)'
  r'(?:-((?:0|[1-9]\d*|\d*[A-Za-z-][0-9A-Za-z-]*)'
  r'(?:\.(?:0|[1-9]\d*|\d*[A-Za-z-][0-9A-Za-z-]*))*))?'
  r'(?:\+([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?$',
);

class ToolReference {
  final String namespace;
  final String name;
  final String version;

  const ToolReference(this.namespace, this.name, this.version);

  factory ToolReference.parse(String input) {
    final parsed = PushToolReference.parse(input);
    final namespace = parsed.namespace;
    if (namespace == null) {
      throw const HubException(
        'INVALID_REF',
        'Tool reference must be NAMESPACE/TOOL:VERSION',
      );
    }
    return ToolReference(namespace, parsed.name, parsed.version);
  }

  @override
  String toString() => '$namespace/$name:$version';
}

/// A push reference before its optional namespace has been resolved.
class PushToolReference {
  final String? namespace;
  final String name;
  final String version;

  const PushToolReference(this.namespace, this.name, this.version);

  factory PushToolReference.parse(String input) {
    final colon = input.lastIndexOf(':');
    if (colon <= 0 || colon == input.length - 1) {
      throw const HubException(
        'INVALID_REF',
        'Tool reference must be [NAMESPACE/]TOOL:VERSION',
      );
    }
    final path = input.substring(0, colon);
    final version = input.substring(colon + 1);
    final slash = path.indexOf('/');
    if (slash != path.lastIndexOf('/') ||
        slash == 0 ||
        slash == path.length - 1) {
      throw const HubException(
        'INVALID_REF',
        'Tool reference must contain a tool name and at most one namespace',
      );
    }
    final namespace = slash < 0 ? null : path.substring(0, slash);
    final name = slash < 0 ? path : path.substring(slash + 1);
    if ((namespace != null && !_toolReferenceNamePattern.hasMatch(namespace)) ||
        !_toolReferenceNamePattern.hasMatch(name)) {
      throw const HubException(
        'INVALID_REF',
        'Namespace and tool name must use lowercase letters, digits, ".", "_", or "-"',
      );
    }
    if (version.startsWith('v') ||
        !_toolReferenceSemverPattern.hasMatch(version)) {
      throw const HubException(
        'INVALID_REF',
        'Version must be a SemVer without a leading "v"',
      );
    }
    return PushToolReference(namespace, name, version);
  }

  ToolReference resolve(String defaultNamespace) =>
      ToolReference.parse('$defaultNamespace/$name:$version');
}
