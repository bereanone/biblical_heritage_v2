import 'dart:convert';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/source/line_info.dart';

import 'decisions.dart';
import 'model.dart';

/// Parse without resolving Flutter imports, so no app data or SDK build is needed.
List<Measurement> measureDart(String file, String source) {
  final parsed = parseString(content: source, path: file);
  final collector = _Collector(file, parsed.lineInfo);
  collector.values.add(
    Measurement(
      file,
      '<file>',
      1,
      'file_lines',
      LineSplitter.split(source).length,
    ),
  );
  collector.walk(parsed.unit, '');
  return collector.values;
}

class _Collector {
  _Collector(this.file, this.lines);

  final String file;
  final LineInfo lines;
  final values = <Measurement>[];
  final _ordinals = <String, int>{};

  int _line(int offset) => lines.getLocation(offset).lineNumber;

  void _add(AstNode node, String scope, String metric, int value) {
    values.add(Measurement(file, scope, _line(node.offset), metric, value));
  }

  String _anonymous(String scope, String kind) {
    final key = '$scope/$kind';
    final number = (_ordinals[key] ?? 0) + 1;
    _ordinals[key] = number;
    return '$kind#$number';
  }

  void walk(AstNode node, String scope) {
    final type = _typeName(node);
    final executable = _executableName(node, scope);
    final name = type ?? executable;
    final current = name == null ? scope : '$scope/$name';
    if (type != null) {
      _add(node, current, 'type_lines', _span(node));
    }
    if (executable != null) {
      _measureFunction(node, current);
    }
    for (final child in node.childEntities.whereType<AstNode>()) {
      walk(child, current);
    }
  }

  int _span(AstNode node) => _line(node.end - 1) - _line(node.offset) + 1;

  String? _typeName(AstNode node) => switch (node) {
    ClassDeclaration() => 'class ${node.namePart.typeName.lexeme}',
    MixinDeclaration() => 'mixin ${node.name.lexeme}',
    EnumDeclaration() => 'enum ${node.namePart.typeName.lexeme}',
    ExtensionDeclaration() =>
      'extension ${node.name?.lexeme ?? _anonymous('', 'extension')}',
    ExtensionTypeDeclaration() =>
      'extension type ${node.primaryConstructor.typeName.lexeme}',
    _ => null,
  };

  String? _executableName(AstNode node, String scope) => switch (node) {
    MethodDeclaration() =>
      '${node.propertyKeyword?.lexeme ?? 'method'} ${node.name.lexeme}',
    FunctionDeclaration() =>
      '${node.propertyKeyword?.lexeme ?? 'function'} ${node.name.lexeme}',
    ConstructorDeclaration() => 'constructor ${node.name?.lexeme ?? 'new'}',
    FunctionExpression() when node.parent is! FunctionDeclaration => _anonymous(
      scope,
      'callback',
    ),
    _ => null,
  };

  void _measureFunction(AstNode node, String scope) {
    final body = switch (node) {
      FunctionDeclaration() => node.functionExpression.body,
      MethodDeclaration() => node.body,
      ConstructorDeclaration() => node.body,
      FunctionExpression() => node.body,
      _ => throw StateError('Not an executable: $node'),
    };
    if (body is EmptyFunctionBody) {
      return;
    }
    // Count signatures and constructor initializers too. Nested callbacks also
    // contribute to their enclosing function, preventing hidden builder logic.
    final decisions = measureDecisions(node);
    _add(node, scope, 'function_lines', _span(node));
    _add(node, scope, 'decision_complexity', decisions.complexity);
    _add(node, scope, 'nesting', decisions.nesting);
  }
}
