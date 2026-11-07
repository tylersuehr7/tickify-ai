import 'dart:io';

import 'package:tickify_cli/tickify_cli.dart';

Future<void> main(List<String> args) async {
  final code = await runCli(args);
  await stdout.flush();
  exit(code);
}
