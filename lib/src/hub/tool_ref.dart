import 'hub_error.dart';

class ToolReference {
  static final _namePattern = RegExp(r'^[a-z0-9]+(?:[._-][a-z0-9]+)*$');
  static final _semverPattern = RegExp(
    r'^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)'
    r'(?:-((?:0|[1-9]\d*|\d*[A-Za-z-][0-9A-Za-z-]*)'
    r'(?:\.(?:0|[1-9]\d*|\d*[A-Za-z-][0-9A-Za-z-]*))*))?'
    r'(?:\+([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?$',
  );

  final String namespace;
  final String name;
  final String version;

  const ToolReference(this.namespace, this.name, this.version);

  factory ToolReference.parse(String input) {
    final colon = input.lastIndexOf(':');
    if (colon <= 0 || colon == input.length - 1) {
      throw const HubException(
        'INVALID_REF',
        'Tool reference must be NAMESPACE/TOOL:VERSION',
      );
    }
    final path = input.substring(0, colon);
    final version = input.substring(colon + 1);
    final slash = path.indexOf('/');
    if (slash <= 0 ||
        slash != path.lastIndexOf('/') ||
        slash == path.length - 1) {
      throw const HubException(
        'INVALID_REF',
        'Tool reference must contain exactly one namespace and tool name',
      );
    }
    final namespace = path.substring(0, slash);
    final name = path.substring(slash + 1);
    if (!_namePattern.hasMatch(namespace) || !_namePattern.hasMatch(name)) {
      throw const HubException(
        'INVALID_REF',
        'Namespace and tool name must use lowercase letters, digits, ".", "_", or "-"',
      );
    }
    if (version.startsWith('v') || !_semverPattern.hasMatch(version)) {
      throw const HubException(
        'INVALID_REF',
        'Version must be a SemVer without a leading "v"',
      );
    }
    return ToolReference(namespace, name, version);
  }

  @override
  String toString() => '$namespace/$name:$version';
}
