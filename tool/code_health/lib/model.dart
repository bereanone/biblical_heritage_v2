/// Early warnings leave room to extract a responsibility before the hard limit.
const limits = <String, ({int warning, int maximum})>{
  'file_lines': (warning: 400, maximum: 600),
  'type_lines': (warning: 250, maximum: 400),
  'function_lines': (warning: 40, maximum: 80),
  'decision_complexity': (warning: 10, maximum: 15),
  'nesting': (warning: 3, maximum: 5),
};

class Measurement {
  const Measurement(this.file, this.symbol, this.line, this.metric, this.value);

  final String file;
  final String symbol;
  final int line;
  final String metric;
  final int value;
  String get id => '$file::$symbol::$metric';
  bool get overLimit => value > limits[metric]!.maximum;
  bool get warning => value > limits[metric]!.warning;

  Map<String, Object> toJson() => {
    'file': file,
    'symbol': symbol,
    'line': line,
    'metric': metric,
    'value': value,
    'limit': limits[metric]!.maximum,
  };
}

class ScanResult {
  final measurements = <Measurement>[];
  final errors = <String>[];
  int files = 0;
}
