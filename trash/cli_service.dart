// import 'dart:convert';
// import 'dart:io';
// import 'package:opentool_daemon/opentool_daemon_client.dart';
//
// class CliService {
//   DaemonClient daemonClient;
//
//   CliService({required this.daemonClient});
//
//   /// opentool -v, --version
//   Future<String> getVersion() async {
//     VersionDto versionDto = await daemonClient.getVersion();
//     return "${versionDto.toJson()}";
//   }
//
//   /// opentool login <registry>/<username>
//   /// Default registry `opentool-hub.com`
//   Future<String> login(LoginInfoDto loginInfoDto) async {
//     LoginResultDto loginResultDto = await daemonClient.loginHub(loginInfoDto);
//     return "${loginResultDto.toJson()}";
//   }
//
//   /// opentool whoami
//   Future<String> whoami() async {
//     UserInfoDto userInfoDto = await daemonClient.userHub();
//     return "${userInfoDto.toJson()}";
//   }
//
//   /// opentool logout
//   Future<String> logout() async {
//     UserInfoDto userInfoDto = await daemonClient.logoutHub();
//     return "${userInfoDto.toJson()}";
//   }
//
//   /// opentool server ls
//   Future<String> listServer() async {
//     List<OpenToolServerDto> serverDtoList = await daemonClient.listServer();
//
//     String title = "id\talias\tregistry\trepo\tname\ttag";
//     String separator = "===================================";
//     List<String> lineList = [];
//
//     serverDtoList.forEach((serverDto) {
//       String id = serverDto.id;
//       String alias = serverDto.alias;
//       String registry = serverDto.registry;
//       String repo = serverDto.repo;
//       String name = serverDto.name;
//       String tag = serverDto.tag;
//       String line = "${id}\t${alias}\t${registry}\t${repo}\t${name}\t${tag}";
//       lineList.add(line);
//     });
//
//     String multiline = lineList.join('\n');
//     return "$title\n$separator\n$multiline";
//   }
//
//   /// opentool server build
//   Future<String> buildServer(BuildInfoDto buildInfoDto, void Function(String startMessage) onStart, void Function(String commandOutput) onData, void Function(String doneMessage) onDone) async {
//     await daemonClient.buildServer(buildInfoDto, onStart: (startMessage) => onStart(startMessage.message), onData: (commandOutput) => onData(commandOutput), onDone: (doneMessage) => onDone(doneMessage), void Function(CommandOutputDto commandOutput) onData, void Function(EventMessageDto doneMessage) onDone);
//   }
//
//   /// opentool server rm <server_id>
//
//   /// opentool server tag <server_id> <tag>
//
//   /// opentool server pull <repo>/<name>:<tag>
//
//   /// opentool server push <server_id>
//
//   /// opentool server export <server_id> [--output <file>]
//
//   /// opentool server import [--file <file>]
//
//   /// opentool server alias <server_id> <alias>
//
//   /// opentool tool ls [--all]
//
//   /// opentool tool start <server_id>
//
//   /// opentool tool stop <tool_id>
//
//   /// opentool tool rm <tool_id>
//
//   /// opentool tool call <tool_id> [--input <json>]
//
//   /// opentool tool stream-call <tool_id> [--input <json>]
//
//   /// opentool tool load <tool_id>
//
//   /// opentool tool alias <tool_id> <alias>
//
//
//   Future<String> setAliasServer(String id, String name) async {
//     RenameDto renameDto = RenameDto(id: id, name: name);
//     StatusDto statusDto = await daemonClient.rename(renameDto);
//     return "OpenTool Server ${statusDto.id}: ${statusDto.status}";
//   }
//
//   Future<String> call(String id, String callId, String functionName, String argumentsJson) async {
//     FunctionCallDto functionCall = FunctionCallDto(
//       id: callId,
//       name: functionName,
//       arguments: jsonDecode(argumentsJson)
//     );
//     ServerFunctionCallDto serverFunctionCallDto = ServerFunctionCallDto(id: id, functionCall: functionCall);
//     ToolReturnDto toolReturnDto = await daemonClient.call(serverFunctionCallDto);
//     return jsonEncode(toolReturnDto.toJson());
//   }
//
//   Future<String> load(String id) async {
//     Map<String, dynamic> opentoolJson = await daemonClient.load(id);
//
//     if(opentoolJson["opentool"] == null) return "OpenTool Server $id OpenTool: NULL";
//
//     String jsonString = JsonEncoder.withIndent('  ').convert(opentoolJson);
//
//     String filePath = '${Directory.current.path}/$id.json';
//
//     File file = File(filePath);
//     await file.writeAsString(jsonString);
//
//     return "OpenTool JSON: $filePath";
//   }
//
//   Future<String> stop(String id) async {
//     StatusDto statusDto = await daemonClient.stop(id);
//     return "OpenTool Server ${statusDto.id}: ${statusDto.status}";
//   }
//
//   Future<String> remove(String id) async {
//     StatusDto statusDto = await daemonClient.remove(id);
//     return "OpenTool Server ${statusDto.id}: ${statusDto.status}";
//   }
//
// }