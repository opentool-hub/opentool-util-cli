import 'dart:io';
import 'dart:math';

import 'package:opentool_cli/opentool_cli.dart';
import 'package:test/test.dart';

void main() {
  test('reuses idempotency key across store instances', () {
    final temp = Directory.systemTemp.createTempSync('opentool-upload-state-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final file = File('${temp.path}/state.json');
    final first = UploadStateStore(file, random: Random(1));
    final key = first.getOrCreate('registry|tool|platform|digest');
    final second = UploadStateStore(file, random: Random(2));

    expect(second.getOrCreate('registry|tool|platform|digest'), key);
    expect(
      second.getOrCreate('registry|tool|platform|different-digest'),
      isNot(key),
    );
    expect(key.length, inInclusiveRange(8, 128));
  });
}
