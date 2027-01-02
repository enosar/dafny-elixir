using Microsoft.Dafny;
using static DafnyElixir.SequenceRecursion;

namespace DafnyElixir;

internal sealed record DatatypeRecursionStep(Expression Element, FunctionCallExpr RecursiveCall);

internal sealed record DatatypeRecursionPlan(
  MatchExpr Match, IReadOnlyList<DatatypeRecursionStep?> Steps);

/// <summary>Recognizes singleton collectors that follow a bound recursive constructor field.</summary>
internal static class DatatypeRecursion {
  internal static DatatypeRecursionPlan? Match(Function function) {
    // One compiler-private accumulator must still fit the native function arity.
    if (function.Ins.Count(parameter => !parameter.IsGhost) > 254 ||
        function.ResultType.Normalize() is not SeqType || function.Body == null ||
        ResolveMatch(function.Body) is not MatchExpr match || match.Cases.Count == 0 ||
        ResolveMatch(match.Source) is not IdentifierExpr identifier || identifier.Var.IsGhost ||
        Datatype(identifier.Var.Type) is not { } datatype) {
      return null;
    }
    var rootIndex = -1;
    for (var i = 0; i < function.Ins.Count; i++) {
      if (ReferenceEquals(function.Ins[i], identifier.Var)) {
        rootIndex = i;
        break;
      }
    }
    if (rootIndex < 0) {
      return null;
    }

    var steps = new DatatypeRecursionStep?[match.Cases.Count];
    var hasStep = false;
    for (var i = 0; i < match.Cases.Count; i++) {
      var clause = match.Cases[i];
      if (clause.Ctor.IsGhost) {
        continue;
      }
      if (!ReferenceEquals(clause.Ctor.EnclosingDatatype, datatype) ||
          clause.Arguments.Count != clause.Ctor.Formals.Count) {
        return null;
      }
      var aliases = new Dictionary<IVariable, IVariable>(ReferenceEqualityComparer.Instance);
      foreach (var argument in clause.Arguments) {
        aliases.Add(argument, argument);
      }
      var body = ResolveCaseBody(clause.Body, aliases);
      if (body == null) {
        return null;
      }
      if (body is SeqDisplayExpr { Elements.Count: 0 }) {
        continue;
      }
      if (body is not BinaryExpr { ResolvedOp: BinaryExpr.ResolvedOpcode.Concat } concat ||
          ResolveMatch(concat.E0) is not SeqDisplayExpr { Elements.Count: 1 } head ||
          ResolveMatch(concat.E1) is not FunctionCallExpr call || call.IsByMethodCall ||
          !ReferenceEquals(call.Function, function) || call.Args.Count != function.Ins.Count ||
          ResolveMatch(call.Args[rootIndex]) is not IdentifierExpr next || next.Var.IsGhost ||
          !NoSelfReference(head.Elements[0], function)) {
        return null;
      }
      if (!aliases.TryGetValue(next.Var, out var nextField)) {
        return null;
      }
      var fieldIndex = -1;
      for (var argumentIndex = 0; argumentIndex < clause.Arguments.Count; argumentIndex++) {
        if (ReferenceEquals(clause.Arguments[argumentIndex], nextField)) {
          fieldIndex = argumentIndex;
          break;
        }
      }
      if (fieldIndex < 0 || clause.Ctor.Formals[fieldIndex].IsGhost ||
          !ReferenceEquals(Datatype(clause.Ctor.Formals[fieldIndex].Type), datatype) ||
          !ReferenceEquals(Datatype(next.Var.Type), datatype)) {
        return null;
      }
      for (var argumentIndex = 0; argumentIndex < call.Args.Count; argumentIndex++) {
        if (!function.Ins[argumentIndex].IsGhost &&
            !NoSelfReference(call.Args[argumentIndex], function)) {
          return null;
        }
      }
      steps[i] = new DatatypeRecursionStep(head.Elements[0], call);
      hasStep = true;
    }
    return hasStep ? new DatatypeRecursionPlan(match, steps) : null;
  }

  // Flattening introduces exact lets that rename constructor fields. Preserve
  // their scope during emission; only these effect-free aliases are transparent.
  private static Expression? ResolveCaseBody(Expression expression, Dictionary<IVariable, IVariable> aliases) {
    var body = ResolveMatch(expression);
    while (body is LetExpr { Exact: true } let) {
      if (let.LHSs.Count != let.RHSs.Count) {
        return null;
      }
      var bindings = new List<(IVariable Variable, IVariable Field)>();
      for (var i = 0; i < let.LHSs.Count; i++) {
        if (let.LHSs[i].Var is not { } variable ||
            ResolveMatch(let.RHSs[i]) is not IdentifierExpr value ||
            !aliases.TryGetValue(value.Var, out var field)) {
          return null;
        }
        bindings.Add((variable, field));
      }
      foreach (var (variable, field) in bindings) {
        aliases[variable] = field;
      }
      body = ResolveMatch(let.Body);
    }
    return body;
  }

  private static IndDatatypeDecl? Datatype(Microsoft.Dafny.Type type) =>
    (type.Normalize() as UserDefinedType)?.ResolvedClass as IndDatatypeDecl;

  // Only syntax wrappers are transparent here; ResolveCaseBody separately
  // constrains the exact constructor-field alias lets introduced by flattening.
  internal static Expression ResolveMatch(Expression expression) {
    while (true) {
      if (expression is ConcreteSyntaxExpression { ResolvedExpression: { } resolved }) {
        expression = resolved;
      } else if (expression is NestedMatchExpr { Flattened: { } flattened }) {
        expression = flattened;
      } else {
        return expression;
      }
    }
  }
}
