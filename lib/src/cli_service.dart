import 'dart:convert';
import 'dart:io';

import 'package:opentool_daemon/opentool_daemon_client.dart';

class CliService {
  DaemonClient daemonClient;

  CliService({required this.daemonClient});

  Future<String> getVersion() async {
    try {
      VersionDto versionDto = await daemonClient.getVersion();
      return "OpenTool Daemon version: ${versionDto.version}";
    } catch(e) {
      return "Error: Daemon failed, Please run OpenTool Daemon First. \n${e.toString()}";
    }
  }

  Future<String> list() async {
    List<OpenToolServerDto> serverDtoList = await daemonClient.list();

    String title = "id\tname\tfile\tport\tpid";
    String separator = "===================================";
    List<String> lineList = [];

    serverDtoList.forEach((serverDto) {
      String id = serverDto.id;
      String name = serverDto.name;
      String file = serverDto.file;
      int port = serverDto.port;
      String pid = serverDto.pid != null? "${serverDto.pid}" : "N/A";
      String line = "${id}\t${name}\t${file}\t${port}\t${pid}";
      lineList.add(line);
    });

    String multiline = lineList.join('\n');
    return "$title\n$separator\n$multiline";
  }

  Future<String> rename(String id, String name) async {
    RenameDto renameDto = RenameDto(id: id, name: name);
    StatusDto statusDto = await daemonClient.rename(renameDto);
    return "OpenTool Server ${statusDto.id}: ${statusDto.status}";
  }

  Future<String> call(String id, String callId, String functionName, String argumentsJson) async {
    FunctionCallDto functionCall = FunctionCallDto(
      id: callId,
      name: functionName,
      arguments: jsonDecode(argumentsJson)
    );
    ServerFunctionCallDto serverFunctionCallDto = ServerFunctionCallDto(id: id, functionCall: functionCall);
    ToolReturnDto toolReturnDto = await daemonClient.call(serverFunctionCallDto);
    return jsonEncode(toolReturnDto.toJson());
  }

  Future<String> load(String id) async {
    Map<String, dynamic> opentoolJson = await daemonClient.load(id);

    if(opentoolJson["opentool"] == null) return "OpenTool Server $id OpenTool: NULL";

    String jsonString = JsonEncoder.withIndent('  ').convert(opentoolJson);

    String filePath = '${Directory.current.path}/$id.json';

    File file = File(filePath);
    await file.writeAsString(jsonString);

    return "OpenTool JSON: $filePath";
  }

  Future<String> stop(String id) async {
    StatusDto statusDto = await daemonClient.stop(id);
    return "OpenTool Server ${statusDto.id}: ${statusDto.status}";
  }

  Future<String> remove(String id) async {
    StatusDto statusDto = await daemonClient.remove(id);
    return "OpenTool Server ${statusDto.id}: ${statusDto.status}";
  }

}