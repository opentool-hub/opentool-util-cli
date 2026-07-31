import 'dart:async';
import 'package:args/args.dart';
import 'dart:io';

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

class CommandRegistry {
  final Map<String, Command> _commands = {};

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
    await command.run(results.command!);
  }

  void _printHelp(ArgParser parser) {
    stdout.writeln('Commands:\n');
    for (final cmd in _commands.values) {
      stdout.writeln('  ${cmd.name.padRight(12)} ${cmd.description}');
    }
    stdout.writeln('\nUsage: ${CommandName.opentool} <command> [options]');
  }
}

class CommandArgumentSpec {
  final String name;
  final bool required;
  final bool isPositional;
  final String? defaultValue;
  final String? example;
  final String description;

  const CommandArgumentSpec({
    required this.name,
    required this.description,
    this.required = false,
    this.isPositional = false,
    this.defaultValue,
    this.example,
  });
}

class SubCommandSpec {
  final String name;
  final String description;
  final List<CommandArgumentSpec> args;

  const SubCommandSpec(this.name, this.description, this.args);
}
