using System.Numerics;
using Microsoft.Dafny;

namespace DafnyElixir;

internal sealed record SequenceRecursionPlan(IVariable Sequence, Expression Element);

/// <summary>
/// Recognizes a structural map, not a function name. Only accesses that can use
/// an immutable tuple cursor are accepted; sequence values never escape it.
/// </summary>
internal static class SequenceRecursion {
  internal static SequenceRecursionPlan? Match(Function function) {
    // Three compiler-private arguments are added without changing the public ABI.
    if (function.Ins.Count(parameter => !parameter.IsGhost) > 252 ||
        function.ResultType.Normalize() is not SeqType || function.Body == null ||
        Resolve(function.Body) is not ITEExpr conditional || conditional.IsBindingGuard ||
        conditional.HowToCompile is ITEExpr.ITECompilation.CompileJustThenBranch or
          ITEExpr.ITECompilation.CompileJustElseBranch ||
        Resolve(conditional.Test) is not BinaryExpr { ResolvedOp: BinaryExpr.ResolvedOpcode.EqCommon } equality ||
        Resolve(conditional.Thn) is not SeqDisplayExpr { Elements.Count: 0 } ||
        Resolve(conditional.Els) is not BinaryExpr { ResolvedOp: BinaryExpr.ResolvedOpcode.Concat } concat ||
        Resolve(concat.E0) is not SeqDisplayExpr { Elements.Count: 1 } head ||
        Resolve(concat.E1) is not FunctionCallExpr recursive || recursive.IsByMethodCall ||
        !ReferenceEquals(recursive.Function, function) || recursive.Args.Count != function.Ins.Count) {
      return null;
    }

    Expression length;
    if (IsInteger(equality.E1, 0)) {
      length = Resolve(equality.E0);
    } else if (IsInteger(equality.E0, 0)) {
      length = Resolve(equality.E1);
    } else {
      return null;
    }
    if (length is not UnaryOpExpr { ResolvedOp: UnaryOpExpr.ResolvedOpcode.SeqLength } size ||
        Resolve(size.E) is not IdentifierExpr identifier || identifier.Var.IsGhost ||
        identifier.Var.Type.Normalize() is not SeqType ||
        !function.Ins.Any(parameter => ReferenceEquals(parameter, identifier.Var))) {
      return null;
    }
    var sequence = identifier.Var;
    for (var index = 0; index < function.Ins.Count; index++) {
      var parameter = function.Ins[index];
      if (parameter.IsGhost) {
        continue;
      }
      var argument = Resolve(recursive.Args[index]);
      if (ReferenceEquals(parameter, sequence)) {
        if (argument is not SeqSelectExpr { SelectOne: false } tail ||
            !IsVariable(tail.Seq, sequence) || !IsInteger(tail.E0, 1) ||
            (tail.E1 != null && !IsLength(tail.E1, sequence))) {
          return null;
        }
      } else if (!IsVariable(argument, parameter)) {
        // Dropping/reordering a changed argument could also drop opaque effects.
        return null;
      }
    }
    return CursorOnly(head.Elements[0], sequence)
      ? new SequenceRecursionPlan(sequence, head.Elements[0])
      : null;
  }

  internal static bool IsHead(Expression expression, IVariable sequence) =>
    Resolve(expression) is SeqSelectExpr { SelectOne: true } select &&
    IsVariable(select.Seq, sequence) && IsInteger(select.E0, 0);

  internal static bool IsLength(Expression expression, IVariable sequence) =>
    Resolve(expression) is UnaryOpExpr { ResolvedOp: UnaryOpExpr.ResolvedOpcode.SeqLength } length &&
    IsVariable(length.E, sequence);

  internal static bool CursorOnly(Expression expression, IVariable sequence) {
    expression = Resolve(expression);
    if (IsHead(expression, sequence) || IsLength(expression, sequence)) {
      return true;
    }
    if (IsVariable(expression, sequence)) {
      return false;
    }
    // Proof statements are erased by the ordinary emitter as well.
    if (expression is StmtExpr { S.IsGhost: true } proof) {
      return CursorOnly(proof.E, sequence);
    }
    return expression.SubExpressions.All(child => CursorOnly(child, sequence));
  }

  internal static bool IsVariable(Expression expression, IVariable variable) =>
    Resolve(expression) is IdentifierExpr identifier && ReferenceEquals(identifier.Var, variable);

  internal static bool IsInteger(Expression? expression, int expected) =>
    expression != null && Resolve(expression) is LiteralExpr { Value: BigInteger value } && value == expected;

  internal static Expression Resolve(Expression expression) {
    while (expression is ConcreteSyntaxExpression { ResolvedExpression: { } resolved }) {
      expression = resolved;
    }
    return expression;
  }
}
