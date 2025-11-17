import 'dart:io';
import 'package:path/path.dart' as p;

class PathUtil {
  /// Converts [inputPath] to an absolute, normalized path.
  ///
  /// [relativeToExe] = true → for **internal files** (relative to the executable's directory).
  /// [relativeToExe] = false → for **user / bin runtime files** (relative to current working directory).
  static String absolute(String inputPath, {bool relativeToExe = false}) {
    final expandedInput = _expandHome(inputPath);
    final baseDir = relativeToExe
        ? p.dirname(Platform.resolvedExecutable)
        : Directory.current.path;

    if (p.isAbsolute(expandedInput)) {
      return p.normalize(expandedInput);
    }

    final resolved =
        p.normalize(p.absolute(p.join(baseDir, expandedInput)));
    return resolved;
  }

  static String _expandHome(String inputPath) {
    if (inputPath == '~' || inputPath.startsWith('~/')) {
      final home = _homeDirectory;
      if (home != null && home.isNotEmpty) {
        if (inputPath == '~') return home;
        final relative = inputPath.substring(2);
        return p.join(home, relative);
      }
    }
    return inputPath;
  }

  static String? get _homeDirectory {
    final env = Platform.environment;
    return env['HOME'] ?? env['USERPROFILE'];
  }
}
