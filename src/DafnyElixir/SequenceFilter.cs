using Microsoft.Dafny;
using static DafnyElixir.SequenceRecursion;

namespace DafnyElixir;

internal sealed record SequenceFilterPlan(
  IVariable Sequence, Expression Predicate, Expression Element, bool KeepWhenTrue,
  FunctionCallExpr KeptCall, FunctionCallExpr SkippedCall);

/// <summary>Only singleton/skip branches over the same unit tail can use a cursor.</summary>
internal static class SequenceFilter {
  internal static SequenceFilterPlan? Match(Function function) {
    if (function.Ins.Count(parameter => !parameter.IsGhost) > 252 ||
        function.ResultType.Normalize() is not SeqType || function.Body == null ||
        Resolve(function.Body) is not ITEExpr conditional || !Ordinary(conditional) ||
        Resolve(conditional.Test) is not BinaryExpr { ResolvedOp: BinaryExpr.ResolvedOpcode.EqCommon } equality ||
        Resolve(conditional.Thn) is not SeqDisplayExpr { Elements.Count: 0 } ||
        Resolve(conditional.Els) is not ITEExpr selection || !Ordinary(selection)) {
      return null;
    }
    var length = IsInteger(equality.E1, 0) ? Resolve(equality.E0) :
      IsInteger(equality.E0, 0) ? Resolve(equality.E1) : null;
    if (length is not UnaryOpExpr { ResolvedOp: UnaryOpExpr.ResolvedOpcode.SeqLength } size ||
        Resolve(size.E) is not IdentifierExpr identifier || identifier.Var.IsGhost ||
        identifier.Var.Type.Normalize() is not SeqType ||
        !function.Ins.Any(parameter => ReferenceEquals(parameter, identifier.Var))) {
      return null;
    }
    var sequence = identifier.Var;
    var keepWhenTrue = true;
    var kept = Resolve(selection.Thn);
    var skipped = Resolve(selection.Els);
    if (kept is not BinaryExpr { ResolvedOp: BinaryExpr.ResolvedOpcode.Concat }) {
      (kept, skipped) = (skipped, kept);
      keepWhenTrue = false;
    }
    if (kept is not BinaryExpr { ResolvedOp: BinaryExpr.ResolvedOpcode.Concat } concat ||
        Resolve(concat.E0) is not SeqDisplayExpr { Elements.Count: 1 } head ||
        UnitTail(concat.E1, function, sequence) is not { } keptCall ||
        UnitTail(skipped, function, sequence) is not { } skippedCall ||
        !CursorOnly(selection.Test, sequence) || !CursorOnly(head.Elements[0], sequence) ||
        !NoSelfReference(selection.Test, function) || !NoSelfReference(head.Elements[0], function)) {
      return null;
    }
    return new SequenceFilterPlan(sequence, selection.Test, head.Elements[0], keepWhenTrue,
      keptCall, skippedCall);
  }

  private static bool Ordinary(ITEExpr conditional) =>
    !conditional.IsBindingGuard && conditional.HowToCompile is not
      (ITEExpr.ITECompilation.CompileJustThenBranch or ITEExpr.ITECompilation.CompileJustElseBranch);

}
