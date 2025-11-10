import 'dart:io';
import 'package:path/path.dart' as p;

class PathUtil {
  /// Converts [inputPath] to an absolute, normalized path.
  ///
  /// [relativeToExe] = true → for **internal files** (relative to the executable's directory).
  /// [relativeToExe] = false → for **user / bin runtime files** (relative to current working directory).
  static String absolute(String inputPath, {bool relativeToExe = false}) {
    final baseDir = relativeToExe
        ? p.dirname(Platform.resolvedExecutable)
        : Directory.current.path;

    if (p.isAbsolute(inputPath)) {
      return p.normalize(inputPath);
    }

    final resolved = p.normalize(p.absolute(p.join(baseDir, inputPath)));
    return resolved;
  }
}