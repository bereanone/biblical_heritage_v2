import 'dart:math' as math;

import 'package:analyzer/dart/ast/ast.dart';

/// Syntax-based decision count; strings/comments cannot introduce decisions.
({int complexity, int nesting}) measureDecisions(AstNode root) {
  var complexity = 1;
  var nesting = 0;
  void walk(AstNode node, int depth) {
    if (_statementDecision(node) || _expressionDecision(node)) {
      complexity++;
    }
    final next = depth + (_nestedControl(node) ? 1 : 0);
    nesting = math.max(nesting, next);
    for (final child in node.childEntities.whereType<AstNode>()) {
      walk(child, next);
    }
  }

  walk(root, 0);
  return (complexity: complexity, nesting: nesting);
}

bool _statementDecision(AstNode node) =>
    node is IfStatement ||
    node is IfElement ||
    node is ForStatement ||
    node is ForElement ||
    node is WhileStatement ||
    node is DoStatement ||
    node is CatchClause ||
    node is SwitchCase ||
    node is SwitchPatternCase;

bool _expressionDecision(AstNode node) =>
    node is ConditionalExpression ||
    node is SwitchExpressionCase ||
    node is WhenClause ||
    (node is BinaryExpression &&
        const {'&&', '||', '??'}.contains(node.operator.lexeme)) ||
    (node is AssignmentExpression && node.operator.lexeme == '??=');

bool _nestedControl(AstNode node) =>
    _loopOrIf(node) ||
    node is SwitchStatement ||
    node is SwitchExpression ||
    node is CatchClause ||
    node is ConditionalExpression;

bool _loopOrIf(AstNode node) =>
    node is IfStatement ||
    node is IfElement ||
    node is ForStatement ||
    node is ForElement ||
    node is WhileStatement ||
    node is DoStatement;
