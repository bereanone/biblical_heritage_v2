import 'dart:io';

import 'package:studybible_code_health/cli.dart' as code_health;

void main(List<String> arguments) {
  exitCode = code_health.run(arguments);
}
