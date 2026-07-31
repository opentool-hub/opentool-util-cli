import 'package:args/args.dart';

import '../command.dart';
import '../hub/hub_error.dart';
import 'hub_command_support.dart';

class SearchCommand implements Command {
  final HubCommandContext context;

  SearchCommand(this.context);

  @override
  String get name => 'search';

  @override
  String get description => 'Search public tools in OpenTool Hub';

  @override
  void configure(ArgParser parser) {
    parser
      ..addOption('registry', help: 'Hub registry origin')
      ..addOption('category')
      ..addOption('os', help: 'Comma-separated: macos,windows,linux')
      ..addOption('arch', help: 'Comma-separated: arm64,x64')
      ..addOption('publisher', allowed: const ['official', 'community'])
      ..addOption('page', defaultsTo: '1')
      ..addOption('page-size', defaultsTo: '20')
      ..addFlag('json', negatable: false, help: 'Output stable JSON')
      ..addFlag('help', abbr: 'h', negatable: false);
  }

  @override
  Future<void> run(ArgResults results) async {
    final jsonMode = results['json'] as bool;
    if (results['help'] == true) {
      context.out.writeln(
        'Usage: opentool search [QUERY] [--category VALUE] [--os VALUE] '
        '[--arch VALUE] [--publisher official|community] '
        '[--page N] [--page-size N] [--registry URL] [--json]',
      );
      return;
    }
    await context.guard(jsonMode, () async {
      if (results.rest.length > 1) {
        throw const HubException(
          'INVALID_INPUT',
          'search accepts at most one QUERY argument',
        );
      }
      final page = int.tryParse(results['page'] as String);
      final pageSize = int.tryParse(results['page-size'] as String);
      if (page == null ||
          page < 1 ||
          pageSize == null ||
          pageSize < 1 ||
          pageSize > 100) {
        throw const HubException(
          'INVALID_INPUT',
          'page must be >= 1 and page-size must be between 1 and 100',
        );
      }
      _validateCSV(results['os'] as String?, const {
        'macos',
        'windows',
        'linux',
      }, 'os');
      _validateCSV(results['arch'] as String?, const {'arm64', 'x64'}, 'arch');
      final registry = context.registries.resolve(
        option: results['registry'] as String?,
      );
      final query = <String, String>{
        if (results.rest.isNotEmpty && results.rest.first.trim().isNotEmpty)
          'q': results.rest.first.trim(),
        if ((results['category'] as String?)?.trim().isNotEmpty == true)
          'category': (results['category'] as String).trim(),
        if ((results['os'] as String?)?.trim().isNotEmpty == true)
          'os': (results['os'] as String).trim(),
        if ((results['arch'] as String?)?.trim().isNotEmpty == true)
          'arch': (results['arch'] as String).trim(),
        if ((results['publisher'] as String?) != null)
          'publisher': results['publisher'] as String,
        'page': '$page',
        'pageSize': '$pageSize',
      };
      final result = await context.createClient(registry).search(query);
      if (jsonMode) {
        context.jsonResult(result.raw);
        return;
      }
      const headers = ['NAME', 'LATEST', 'PLATFORMS', 'DESCRIPTION'];
      final rows = result.items
          .map(
            (item) => [
              '${item.namespace}/${item.name}',
              item.recommendedVersion,
              '${item.platforms.length}',
              item.summary,
            ],
          )
          .toList();
      final widths = List<int>.generate(headers.length, (index) {
        var width = headers[index].length;
        for (final row in rows) {
          if (row[index].length > width) width = row[index].length;
        }
        return width;
      });
      String format(List<String> row) => List.generate(
        row.length,
        (index) => index == row.length - 1
            ? row[index]
            : row[index].padRight(widths[index] + 2),
      ).join();
      context.out.writeln(format(headers));
      for (final row in rows) {
        context.out.writeln(format(row));
      }
    });
  }

  void _validateCSV(String? value, Set<String> allowed, String field) {
    if (value == null || value.trim().isEmpty) return;
    final values = value.split(',').map((item) => item.trim()).toList();
    if (values.any((item) => !allowed.contains(item))) {
      throw HubException(
        'INVALID_INPUT',
        '$field must contain only ${allowed.join(', ')}',
      );
    }
  }
}
