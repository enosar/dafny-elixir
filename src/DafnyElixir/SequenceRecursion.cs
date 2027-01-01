using System.Numerics;
using Microsoft.Dafny;

namespace DafnyElixir;

internal sealed record SequenceRecursionPlan(IVariable Sequence, Expression Element);

internal sealed record ScalarSequenceRecursionPlan(IVariable Sequence, int BaseLength);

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

  internal static ScalarSequenceRecursionPlan? MatchScalar(Function function) {
    // Keep the ordinary expression tree; only replace safe suffix operations.
    if (function.Ins.Count(parameter => !parameter.IsGhost) > 253 ||
        function.ResultType.Normalize() is not (IntType or BoolType) ||
        function.Body == null ||
        Resolve(function.Body) is not ITEExpr conditional || conditional.IsBindingGuard ||
        conditional.HowToCompile is ITEExpr.ITECompilation.CompileJustThenBranch or
          ITEExpr.ITECompilation.CompileJustElseBranch ||
        Resolve(conditional.Test) is not BinaryExpr { ResolvedOp: BinaryExpr.ResolvedOpcode.EqCommon } equality) {
      return null;
    }
    for (var baseLength = 0; baseLength <= 1; baseLength++) {
      var length = IsInteger(equality.E1, baseLength) ? Resolve(equality.E0) :
        IsInteger(equality.E0, baseLength) ? Resolve(equality.E1) : null;
      if (length is not UnaryOpExpr { ResolvedOp: UnaryOpExpr.ResolvedOpcode.SeqLength } size ||
          Resolve(size.E) is not IdentifierExpr identifier || identifier.Var.IsGhost ||
          identifier.Var.Type.Normalize() is not SeqType ||
          !function.Ins.Any(parameter => ReferenceEquals(parameter, identifier.Var))) {
        continue;
      }
      var calls = 0;
      if (ScalarCursorOnly(conditional.Thn, function, identifier.Var, false, ref calls) &&
          ScalarCursorOnly(conditional.Els, function, identifier.Var, true, ref calls) && calls > 0) {
        return new ScalarSequenceRecursionPlan(identifier.Var, baseLength);
      }
    }
    return null;
  }

  private static bool ScalarCursorOnly(Expression expression, Function function,
    IVariable sequence, bool allowRecursion, ref int calls) {
    expression = Resolve(expression);
    if (IsHead(expression, sequence) || IsLength(expression, sequence)) {
      return true;
    }
    if (IsVariable(expression, sequence) ||
        expression is MemberSelectExpr member && ReferenceEquals(member.Member, function)) {
      // A first-class self reference could recurse on an unexamined argument.
      return false;
    }
    if (expression is FunctionCallExpr call && ReferenceEquals(call.Function, function)) {
      if (!allowRecursion || call.IsByMethodCall || call.Args.Count != function.Ins.Count) {
        return false;
      }
      for (var index = 0; index < function.Ins.Count; index++) {
        var parameter = function.Ins[index];
        if (parameter.IsGhost) {
          continue;
        }
        var argument = Resolve(call.Args[index]);
        if (ReferenceEquals(parameter, sequence)) {
          if (argument is not SeqSelectExpr { SelectOne: false } tail ||
              !IsVariable(tail.Seq, sequence) || !IsInteger(tail.E0, 1) ||
              (tail.E1 != null && !IsLength(tail.E1, sequence))) {
            return false;
          }
        } else if (!IsVariable(argument, parameter)) {
          return false;
        }
      }
      calls++;
      return true;
    }
    if (expression is StmtExpr { S.IsGhost: true } proof) {
      return ScalarCursorOnly(proof.E, function, sequence, allowRecursion, ref calls);
    }
    foreach (var child in expression.SubExpressions) {
      // Even an immediately applied lambda is conservatively excluded if it
      // contains self recursion; its invocation/lifetime need not be inferred.
      if (!ScalarCursorOnly(child, function, sequence,
            allowRecursion && expression is not LambdaExpr, ref calls)) {
        return false;
      }
    }
    return true;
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
