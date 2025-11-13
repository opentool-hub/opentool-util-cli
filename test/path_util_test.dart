import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'package:opentool_cli/src/util/path_util.dart';

void main() {
  group('PathUtil.absolute', () {
    test('resolves relative paths against current directory', () {
      final tempDir = Directory.systemTemp.createTempSync();
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final resolved = IOOverrides.runZoned(
        () => PathUtil.absolute('nested/file.txt'),
        getCurrentDirectory: () => Directory(tempDir.path),
      );

      expect(resolved, p.join(tempDir.path, 'nested', 'file.txt'));
    });

    test('resolves relative paths against executable when requested', () {
      final exeDir = p.dirname(Platform.resolvedExecutable);
      final resolved = PathUtil.absolute('configs/opentool.json', relativeToExe: true);

      expect(resolved, p.join(exeDir, 'configs', 'opentool.json'));
    });

    test('returns normalized absolute path when absolute input provided', () {
      final absolutePath = p.join(Directory.systemTemp.path, '..', 'tmp', 'artifact.ots');
      final resolved = PathUtil.absolute(absolutePath);

      expect(p.isAbsolute(resolved), isTrue);
      expect(resolved.contains('..'), isFalse);
    });
  });
}
