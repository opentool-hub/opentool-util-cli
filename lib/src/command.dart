import 'dart:async';
import 'package:args/args.dart';
import 'dart:io';

import 'daemon_error.dart';

class CommandName {
  static const String opentool = 'opentool';
  static const String server = 'server';
  static const String tool = 'tool';
}

abstract class Command {
  String get name;
  String get description;
  void configure(ArgParser parser);
  Future<void> run(ArgResults results);
}

class CommandHelpEntry {
  final String usage;
  final String description;

  const CommandHelpEntry(this.usage, this.description);
}

class CommandHelpSection {
  final String title;
  final List<CommandHelpEntry> entries;

  const CommandHelpSection(this.title, this.entries);
}

class CommandRegistry {
  final Map<String, Command> _commands = {};
  final List<CommandHelpSection> additionalHelpSections;
  final List<String> helpFooter;

  CommandRegistry({
    this.additionalHelpSections = const [],
    this.helpFooter = const [],
  });

  void register(Command command) {
    _commands[command.name] = command;
  }

  Future<void> run(List<String> args) async {
    final parser = ArgParser();
    parser.addFlag('help', abbr: 'h', negatable: false, help: 'Show this help');

    for (final cmd in _commands.values) {
      final subParser = ArgParser();
      cmd.configure(subParser);
      parser.addCommand(cmd.name, subParser);
    }

    ArgResults results;
    try {
      results = parser.parse(args);
    } on FormatException catch (error) {
      stderr.writeln('Invalid arguments: ${error.message}');
      _printHelp(parser);
      exitCode = 2;
      return;
    }

    if (results['help'] == true) {
      _printHelp(parser);
      return;
    }

    final commandName = results.command?.name;
    if (commandName == null) {
      _printHelp(parser);
      if (args.isNotEmpty) exitCode = 2;
      return;
    }

    final command = _commands[commandName]!;
    try {
      await command.run(results.command!);
    } catch (error) {
      exitCode = 1;
      stderr.writeln('${command.name} failed: ${formatDaemonError(error)}');
    }
  }

  void _printHelp(ArgParser parser) {
    stdout.write(buildHelp());
  }

  String buildHelp() {
    final buffer = StringBuffer()
      ..writeln('Commands:')
      ..writeln();
    for (final cmd in _commands.values) {
      buffer.writeln('  ${cmd.name.padRight(12)} ${cmd.description}');
    }

    for (final section in additionalHelpSections) {
      buffer
        ..writeln()
        ..writeln('${section.title}:')
        ..writeln();
      _writeHelpEntries(buffer, section.entries);
    }

    buffer
      ..writeln()
      ..writeln('Usage: ${CommandName.opentool} <command> [options]');

    if (helpFooter.isNotEmpty) {
      buffer.writeln();
      for (final line in helpFooter) {
        buffer.writeln(line);
      }
    }

    return buffer.toString();
  }

  void _writeHelpEntries(StringBuffer buffer, List<CommandHelpEntry> entries) {
    var usageWidth = 12;
    for (final entry in entries) {
      if (entry.usage.length > usageWidth) {
        usageWidth = entry.usage.length;
      }
    }
    for (final entry in entries) {
      buffer.writeln(
        '  ${entry.usage.padRight(usageWidth + 1)} ${entry.description}',
      );
    }
  }
}

class CommandArgumentSpec {
  final String name;
  final String? abbreviation;
  final List<String> aliases;
  final bool required;
  final bool isPositional;
  final bool isFlag;
  final String? fallbackOption;
  final String? defaultValue;
  final String? example;
  final String description;

  const CommandArgumentSpec({
    required this.name,
    required this.description,
    this.abbreviation,
    this.aliases = const [],
    this.required = false,
    this.isPositional = false,
    this.isFlag = false,
    this.fallbackOption,
    this.defaultValue,
    this.example,
  });
}

class SubCommandSpec {
  final String name;
  final String description;
  final List<CommandArgumentSpec> args;
  final List<String> aliases;

  const SubCommandSpec(
    this.name,
    this.description,
    this.args, {
    this.aliases = const [],
  });
}
