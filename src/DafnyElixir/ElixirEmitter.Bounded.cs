using Microsoft.Dafny;

namespace DafnyElixir;

internal sealed partial class ElixirEmitter {
  private const string EnumerationRuntime = Runtime + ".Enumeration";

  private AstTerm? TryBoundedExpr(Expression expression) {
    if (expression is not (SetComprehension or MapComprehension or QuantifierExpr)) {
      return null;
    }
    var comprehension = (ComprehensionExpr)expression;
    CheckAttributes(comprehension, comprehension.Attributes);
    // Keep the resolver's executable-domain and subtype-test requirements. In particular,
    // an iset/imap result does not license enumerating an infinite mathematical domain.
    if (comprehension.UncompilableBoundVars().Count != 0 || comprehension.Bounds == null ||
        comprehension.Bounds.Count != comprehension.BoundVars.Count) {
      throw Fail(comprehension, "comprehension or quantifier without finite executable bounds");
    }

    var quantified = comprehension is QuantifierExpr;
    var universal = comprehension is ForallExpr;
    var neutral = Ast.Atom(universal ? "true" : "false");
    var boundNames = comprehension.BoundVars.Select(Variable).ToArray();
    List<Expression> conjuncts = comprehension.Range == null ? [] : Expression.Conjuncts(comprehension.Range).ToList();
    var dependencies = conjuncts.Select(ModuleResolver.FreeVariables).ToArray();
    var boundVariables = new HashSet<IVariable>(comprehension.BoundVars, ReferenceEqualityComparer.Instance);
    foreach (var dependency in dependencies) {
      dependency.IntersectWith(boundVariables);
    }

    AstTerm Guard(AstTerm condition, AstTerm body, AstTerm otherwise) =>
      Ast.Call("if", condition, Ast.Keyword(("do", body), ("else", otherwise)));

    AstTerm Nest(int index, int nextConjunct, AstTerm accumulator) {
      if (index == boundNames.Length) {
        AstTerm term;
        if (quantified) {
          term = Expr(comprehension.Term);
        } else {
          var value = comprehension is MapComprehension map
            ? Ast.TupleValue([map.TermLeft == null ? boundNames[0] : Expr(map.TermLeft), Expr(map.Term)])
            : Expr(comprehension.Term);
          term = Ast.List(Ast.Call("|", value, accumulator));
        }
        // Zero-variable quantifiers and any remaining range fragments still retain
        // source-order short circuiting; terms are never evaluated for a rejected range.
        for (var j = conjuncts.Count - 1; j >= nextConjunct; j--) {
          term = Guard(Expr(conjuncts[j]), term, quantified ? neutral : accumulator);
        }
        return term;
      }

      var variable = comprehension.BoundVars[index];
      var pool = comprehension.Bounds[index] ?? throw Fail(comprehension, "missing executable bounded pool");
      var domain = BoundedDomain(pool, variable, !quantified);
      var localAccumulator = quantified ? accumulator : Fresh();
      var available = new HashSet<IVariable>(comprehension.BoundVars.Take(index + 1), ReferenceEqualityComparer.Instance);
      var endConjunct = nextConjunct;
      // Only a contiguous source-order prefix may move into this binder. In particular,
      // callbacks independent of a binder are not hoisted ahead of an empty outer domain.
      while (endConjunct < conjuncts.Count && dependencies[endConjunct].IsSubsetOf(available)) {
        endConjunct++;
      }
      var body = Nest(index + 1, endConjunct, localAccumulator);
      for (var j = endConjunct - 1; j >= nextConjunct; j--) {
        body = Guard(Expr(conjuncts[j]), body, quantified ? neutral : localAccumulator);
      }
      // A pool can enumerate the representation/ancestor type rather than precisely
      // the binder's subset/newtype (nat, constrained chars, finite enum subsets, ...).
      // This guard belongs inside the binder, before both dependent domains and range.
      var typeConstraint = ModuleResolver.GetImpliedTypeConstraint(variable, variable.Type);
      body = Guard(Expr(typeConstraint), body, quantified ? neutral : localAccumulator);
      body = Ast.Block([Use([boundNames[index]]), body]);
      return quantified
        ? Ast.Remote("Enum", universal ? "all?" : "any?", [domain, Lambda([boundNames[index]], body)])
        : Ast.Remote("Enum", "reduce", [domain, accumulator, Lambda([boundNames[index], localAccumulator], body)]);
    }

    var result = Nest(0, 0, Ast.List());
    if (quantified) {
      return result;
    }
    return Ast.Remote(Runtime + ".Collections", comprehension is MapComprehension ? "map_from_pairs" : "set_from_list",
      [Ast.Remote("Enum", "reverse", [result])]);
  }

  private AstTerm BoundedDomain(BoundedPool pool, BoundVar variable, bool includeDuplicates) {
    static AstTerm Enumerate(string name, params AstTerm[] arguments) => Ast.Remote(EnumerationRuntime, name, arguments);
    var duplicates = Ast.Atom(includeDuplicates ? "true" : "false");
    switch (pool) {
      case BoolBoundedPool:
        return Ast.List(Ast.Atom("false"), Ast.Atom("true"));
      case CharBoundedPool:
        return Enumerate("chars", Ast.Atom(program.Options.Get(CommonOptionBag.UnicodeCharacters) ? "true" : "false"));
      case IntBoundedPool { LowerBound: not null, UpperBound: not null } integers:
        return Enumerate("integer_range", Expr(integers.LowerBound), Expr(integers.UpperBound));
      case ExactBoundedPool exact:
        return Ast.List(Expr(exact.E));
      case SetBoundedPool set:
        return Enumerate("set_domain", Expr(set.Set));
      case MapBoundedPool map:
        return Enumerate("map_domain", Expr(map.Map));
      case SeqBoundedPool sequence:
        return Enumerate("sequence_domain", Expr(sequence.Seq), duplicates);
      case MultiSetBoundedPool multiset:
        return Enumerate("multiset_domain", Expr(multiset.MultiSet), duplicates);
      case SubSetBoundedPool subsets:
        return Enumerate("subsets", Expr(subsets.UpperBound));
      case DatatypeBoundedPool { Decl: IndDatatypeDecl datatype }:
        if (!datatypes.Contains(datatype) || !datatype.HasFinitePossibleValues) {
          throw Fail(variable, "bounded enumeration outside supported finite inductive datatypes");
        }
        return Ast.List(datatype.Ctors.Where(constructor => !constructor.IsGhost)
          .Select(constructor => Ast.TupleValue([ConstructorTag(constructor)])));
      default:
        throw Fail(variable, "non-finite or unsupported executable bounded pool " + pool.GetType().Name);
    }
  }
}
