using System.Numerics;
using Microsoft.Dafny;
using DafnyProgram = Microsoft.Dafny.Program;
using DafnyType = Microsoft.Dafny.Type;

namespace DafnyElixir;

internal sealed class ElixirEmitter(DafnyProgram program, bool allowExterns = false) {
  private readonly HashSet<Function> functions = new(ReferenceEqualityComparer.Instance);
  private readonly HashSet<IndDatatypeDecl> datatypes = new(ReferenceEqualityComparer.Instance);
  private Dictionary<IVariable, string> variables = new(ReferenceEqualityComparer.Instance);
  private readonly Dictionary<Function, (string Module, string Name)> externs = new(ReferenceEqualityComparer.Instance);
  private int nextVariable;
  private int nextSequenceKernel;
  private readonly HashSet<Function> activeFactories = new(ReferenceEqualityComparer.Instance);
  private int factoryBudget;
  private const int FactoryBudgetPerFunction = 256;
  private const int FactoryDepthLimit = 8;
  private SequenceCursor? sequenceCursor;
  private sealed record SequenceCursor(IVariable Sequence, AstTerm Index, AstTerm Size);
  private ScalarCallCursor? scalarCallCursor;
  private sealed record ScalarCallCursor(Function Function, string Name, AstTerm[] Arguments);
  private const string Runtime = "DafnyElixir.Runtime";

  private static Unsupported Fail(INode node, string description) => new(node.Origin, description);

  public AstTerm Emit() {
    var modules = program.RawModules().Where(m => m != program.SystemModuleManager.SystemModule).ToList();
    foreach (var module in modules) {
      ValidateModule(module);
    }
    // Register and validate every runtime declaration before resolving any body or function value.
    foreach (var module in modules) {
      foreach (var declaration in module.TopLevelDecls) {
        ValidateDeclaration(declaration);
      }
    }
    var output = new List<AstTerm>();
    foreach (var module in modules) {
      var members = module.TopLevelDecls.OfType<DefaultClassDecl>().SelectMany(c => c.Members)
        .OfType<Function>().Where(f => !f.IsGhost).ToList();
      var definitions = new List<AstTerm>();
      foreach (var nativeModule in members.Where(externs.ContainsKey).Select(f => externs[f].Module)
                 .Where(m => !m.StartsWith(':')).Distinct(StringComparer.Ordinal)) {
        var atom = nativeModule.StartsWith("Elixir.", StringComparison.Ordinal) ? nativeModule : "Elixir." + nativeModule;
        definitions.Add(Ast.Call("require", Ast.Atom(atom)));
      }
      foreach (var function in members) {
        variables.Clear();
        nextVariable = 0;
        factoryBudget = FactoryBudgetPerFunction;
        var arguments = function.Ins.Where(f => !f.IsGhost).Select(Variable).ToList();
        AstTerm body;
        AstTerm? kernel = null;
        if (externs.TryGetValue(function, out var binding)) {
          body = Ast.Remote(binding.Module, binding.Name, arguments);
        } else if (SequenceRecursion.Match(function) is { } recursion) {
          (body, kernel) = EmitSequenceMap(arguments, recursion);
        } else if (SequenceFilter.Match(function) is { } filter) {
          (body, kernel) = EmitSequenceMap(arguments,
            new SequenceRecursionPlan(filter.Sequence, filter.Element, filter.KeptCall), filter);
        } else if (SequenceRecursion.MatchScalar(function) is { } scalar) {
          (body, kernel) = EmitScalarSequence(function, arguments, scalar);
        } else if (DatatypeRecursion.Match(function) is { } collector) {
          (body, kernel) = EmitDatatypeCollector(function, arguments, collector);
        } else {
          body = Expr(function.Body!);
        }
        definitions.Add(Ast.Def("df_" + function.Name, arguments, Ast.Block([Use(arguments), body])));
        if (kernel != null) {
          definitions.Add(kernel);
        }
      }
      output.Add(Ast.Module(ModuleName(module), definitions));
    }
    return Ast.Block(output);
  }

  private (AstTerm Body, AstTerm Kernel) EmitSequenceMap(
    List<AstTerm> arguments, SequenceRecursionPlan recursion, SequenceFilterPlan? filter = null) {
    var name = (filter == null ? "__dafny_sequence_map_" : "__dafny_sequence_filter_") + nextSequenceKernel++;
    var index = Fresh();
    var size = Fresh();
    var accumulator = Fresh();
    var parameters = new AstTerm[arguments.Count + 3];
    arguments.CopyTo(parameters);
    parameters[^3] = index;
    parameters[^2] = size;
    parameters[^1] = accumulator;

    var initial = (AstTerm[])parameters.Clone();
    initial[^3] = Ast.Int(0);
    initial[^2] = Call("seq_length", Variable(recursion.Sequence));
    initial[^1] = Ast.List();

    AstTerm Step(FunctionCallExpr call, bool keep) {
      // Keep each argument as an expression over OLD parameter bindings. Elixir
      // evaluates these left-to-right; rebinding state here would break parallel
      // updates and closures capturing the state of this particular iteration.
      var next = new AstTerm[parameters.Length];
      var runtimeIndex = 0;
      var stateChanges = false;
      for (var i = 0; i < call.Args.Count; i++) {
        var parameter = call.Function.Ins[i];
        if (!parameter.IsGhost) {
          var isSequence = ReferenceEquals(parameter, recursion.Sequence);
          stateChanges |= !isSequence && !SequenceRecursion.IsVariable(call.Args[i], parameter);
          next[runtimeIndex++] = isSequence ? Variable(recursion.Sequence) : Expr(call.Args[i]);
        }
      }
      var element = keep ? Expr(recursion.Element) : null;
      var head = keep && stateChanges ? Fresh() : element;
      next[^3] = Ast.Call("+", index, Ast.Int(1));
      next[^2] = size;
      next[^1] = keep ? Ast.List(Ast.Call("|", head!, accumulator)) : accumulator;
      var invoke = Ast.Call(name, next);
      // Preserve the old invariant-argument instruction order. Only changed
      // arguments require a head binding before the call's argument expressions.
      return keep && stateChanges ? Ast.Block([Ast.Call("=", head!, element!), invoke]) : invoke;
    }

    AstTerm step;
    sequenceCursor = new SequenceCursor(recursion.Sequence, index, size);
    try {
      step = Step(recursion.RecursiveCall, true);
      if (filter != null) {
        var skip = Step(filter.SkippedCall, false);
        // Exchange branches rather than negating foreign callback results.
        step = Ast.Call("if", Expr(filter.Predicate), Ast.Keyword(
          ("do", filter.KeepWhenTrue ? step : skip),
          ("else", filter.KeepWhenTrue ? skip : step)));
      }
    } finally {
      sequenceCursor = null;
    }
    var finish = Ast.Remote(":erlang", "list_to_tuple",
      [Ast.Remote(":lists", "reverse", [accumulator])]);
    var body = Ast.Call("if", Ast.Call("===", index, size),
      Ast.Keyword(("do", finish), ("else", step)));
    var kernel = Ast.Call("defp", Ast.Call(name, parameters),
      Ast.Keyword(("do", Ast.Block([Use(parameters), body]))));
    return (Ast.Call(name, initial), kernel);
  }

  private (AstTerm Body, AstTerm Kernel) EmitScalarSequence(
    Function function, List<AstTerm> arguments, ScalarSequenceRecursionPlan recursion) {
    var name = "__dafny_sequence_scalar_" + nextSequenceKernel++;
    var index = Fresh();
    var size = Fresh();
    var parameters = new AstTerm[arguments.Count + 2];
    arguments.CopyTo(parameters);
    parameters[^2] = index;
    parameters[^1] = size;
    var next = (AstTerm[])parameters.Clone();
    next[^2] = Ast.Call("+", index, Ast.Int(1));

    // A base-one source evaluates its original invalid-empty path, including
    // any callbacks before the checked head/slice failure.
    var empty = recursion.BaseLength == 1 ? Expr(function.Body!) : null;
    AstTerm body;
    sequenceCursor = new SequenceCursor(recursion.Sequence, index, size);
    scalarCallCursor = new ScalarCallCursor(function, name, next);
    try {
      body = Expr(function.Body!);
    } finally {
      scalarCallCursor = null;
      sequenceCursor = null;
    }
    var initial = (AstTerm[])parameters.Clone();
    initial[^2] = Ast.Int(0);
    var start = Ast.Call(name, initial);
    if (empty != null) {
      start = Ast.Call("if", Ast.Call("===", size, Ast.Int(0)),
        Ast.Keyword(("do", empty), ("else", start)));
    }
    var wrapper = Ast.Invoke(Lambda([size], start),
      [Call("seq_length", Variable(recursion.Sequence))]);
    var kernel = Ast.Call("defp", Ast.Call(name, parameters),
      Ast.Keyword(("do", Ast.Block([Use(parameters), body]))));
    return (wrapper, kernel);
  }

  private (AstTerm Body, AstTerm Kernel) EmitDatatypeCollector(
    Function function, List<AstTerm> arguments, DatatypeRecursionPlan collector) {
    var name = "__dafny_datatype_collect_" + nextSequenceKernel++;
    var accumulator = Fresh();
    var parameters = arguments.Append(accumulator).ToArray();
    var finish = Ast.Remote(":erlang", "list_to_tuple",
      [Ast.Remote(":lists", "reverse", [accumulator])]);

    // Retain the ordinary checks on transparent source wrappers, including
    // attributes on the nested match before it was flattened.
    CheckCollectorExpression(function.Body!);
    AstTerm EmitBranch(Expression expression, DatatypeRecursionStep? step) {
      var shape = CheckCollectorExpression(expression);
      if (shape is LetExpr let) {
        return Let(let, body => EmitBranch(body, step));
      }
      if (step == null) {
        return finish;
      }
      var concat = (BinaryExpr)shape;
      CheckCollectorExpression(concat.E0);
      var element = Expr(step.Element);
      var head = Fresh();
      CheckCollectorExpression(concat.E1);
      var call = step.RecursiveCall;
      var next = new List<AstTerm>(parameters.Length);
      for (var i = 0; i < call.Args.Count; i++) {
        if (!call.Function.Ins[i].IsGhost) {
          next.Add(Expr(call.Args[i]));
        }
      }
      next.Add(Ast.List(Ast.Call("|", head, accumulator)));
      // Bind the head before any updated argument runs. All next arguments
      // still refer to the old node/field/state bindings, including closures.
      return Ast.Block([Ast.Call("=", head, element), Ast.Call(name, next)]);
    }
    var body = Match(collector.Match,
      (expression, clauseIndex) => EmitBranch(expression, collector.Steps[clauseIndex]));
    var kernel = Ast.Call("defp", Ast.Call(name, parameters),
      Ast.Keyword(("do", Ast.Block([Use(parameters), body]))));
    return (Ast.Call(name, arguments.Append(Ast.List())), kernel);
  }

  private Expression CheckCollectorExpression(Expression expression) {
    CheckType(expression.Type, expression);
    if (expression is ConcreteSyntaxExpression concrete) {
      return CheckCollectorExpression(concrete.ResolvedExpression ??
        throw Fail(concrete, "unresolved concrete expression"));
    }
    if (expression is not LetExpr) {
      foreach (var type in expression.ComponentTypes) {
        CheckType(type, expression);
      }
    }
    if (expression is NestedMatchExpr match) {
      CheckAttributes(match, match.Attributes);
      return CheckCollectorExpression(match.Flattened ?? throw Fail(match, "unresolved nested match"));
    }
    return expression;
  }

  private static List<ModuleDefinition> ModulePath(ModuleDefinition module) {
    var path = new List<ModuleDefinition>();
    for (var current = module; current != null && !current.IsDefaultModule; current = current.EnclosingModule) {
      path.Add(current);
    }
    path.Reverse();
    return path;
  }

  private static string ModuleName(ModuleDefinition module) {
    var path = ModulePath(module);
    return path.Count == 0 ? "DafnyElixir.Default" : "DafnyElixir." + string.Join(".", path.Select(m => "M_" + m.Name));
  }

  private static AstTerm ConstructorTag(DatatypeCtor constructor) {
    var datatype = constructor.EnclosingDatatype!;
    var path = ModulePath(datatype.EnclosingModuleDefinition);
    var prefix = path.Count == 0 ? "$default" : string.Join(".", path.Select(m => m.Name));
    return Ast.Atom(prefix + "." + datatype.Name + "." + constructor.Name);
  }

  // Only proof/diagnostic metadata can safely be erased. Representation-changing attributes fail closed.
  private static readonly HashSet<string> ErasableAttributes = new(StringComparer.Ordinal) {
    "opaque", "transparent", "auto_generated", "induction", "fuel", "rlimit", "timeLimit",
    "timeLimitMultiplier", "vcs_split_on_every_assert", "vcs_max_cost", "vcs_max_splits",
    "vcs_max_keep_going_splits", "vcs_keep_going_timeout", "isolate_assertions", "priority",
    "focus", "split_here", "trigger", "nowarn", "warnShadowing", "autoRevealDependencies",
    "abstemious", "resource_limit", "error", "success"
  };

  private static void CheckAttributes(INode node, Attributes? attributes, bool allowFunctionExtern = false) {
    for (var attribute = attributes; attribute != null; attribute = attribute.Prev) {
      if (!ErasableAttributes.Contains(attribute.Name) && !(allowFunctionExtern && attribute.Name == "extern")) {
        throw Fail(node, $"attribute {{:{attribute.Name}}}");
      }
    }
  }

  private static void ValidateModule(ModuleDefinition module) {
    CheckAttributes(module, module.Attributes);
    if (module.ModuleKind != ModuleKindEnum.Concrete || module.IsFacade || module.Implements != null) {
      throw Fail(module, "abstract, replaceable, refined or replacement modules");
    }
  }

  private void ValidateDeclaration(TopLevelDecl declaration) {
    switch (declaration) {
      case DefaultClassDecl defaultClass:
        CheckAttributes(defaultClass, defaultClass.Attributes);
        foreach (var member in defaultClass.Members) {
          ValidateMember(member);
        }
        break;
      case IndDatatypeDecl datatype:
        CheckAttributes(datatype, datatype.Attributes);
        if (datatype.Traits.Count != 0) {
          throw Fail(datatype, "datatype inheritance");
        }
        datatypes.Add(datatype);
        foreach (var constructor in datatype.Ctors) {
          CheckAttributes(constructor, constructor.Attributes);
          if (constructor.IsGhost) {
            throw Fail(constructor, "ghost datatype constructors");
          }
          foreach (var field in constructor.Formals.Where(f => !f.IsGhost)) {
            CheckAttributes(field, field.Attributes);
            CheckType(field.Type, field);
          }
        }
        foreach (var member in datatype.Members) {
          CheckAttributes(member, member.Attributes);
          if (member is not DatatypeDestructor and not DatatypeDiscriminator && !member.IsGhost) {
            throw Fail(member, "runtime datatype members other than discriminators and destructors");
          }
        }
        break;
      case AliasModuleDecl alias:
        CheckAttributes(alias, alias.Attributes);
        var target = alias.Dereference();
        if (target == null || !program.RawModules().Contains(target) ||
            target.ModuleKind != ModuleKindEnum.Concrete || target.IsFacade) {
          throw Fail(alias, "import of an abstract, external or unresolved module");
        }
        break;
      case LiteralModuleDecl:
      case ModuleExportDecl:
        CheckAttributes(declaration, declaration.Attributes);
        break;
      default:
        throw Fail(declaration, $"runtime declaration {declaration.GetType().Name}");
    }
  }

  private void ValidateMember(MemberDecl member) {
    CheckAttributes(member, member.Attributes, allowFunctionExtern: member is Function && !member.IsGhost);
    if (member.IsGhost) {
      return; // Verified proofs are erased; no proof statements or values become runtime code.
    }
    if (member is not Function function || !function.IsStatic || function.EnclosingClass is not DefaultClassDecl) {
      throw Fail(member, "runtime methods, fields, classes and heap operations; only top-level pure functions are supported");
    }
    if (function is TwoStateFunction or ExtremePredicate or PrefixPredicate || function.ByMethodBody != null) {
      throw Fail(function, "two-state, extreme or by-method functions");
    }
    if (function.Reads.Expressions is { Count: > 0 }) {
      throw Fail(function, "heap-dependent function reads clauses");
    }
    Attributes? native = null;
    for (var attribute = function.Attributes; attribute != null; attribute = attribute.Prev) {
      if (attribute.Name != "extern") {
        continue;
      }
      if (native != null) {
        throw Fail(function, "multiple extern bindings on one function");
      }
      native = attribute;
    }
    if (native != null) {
      if (!allowExterns) {
        throw Fail(function, "native extern function without --allow-externs");
      }
      if (native.Args.Count != 2 || native.Args[0] is not StringLiteralExpr { Value: string nativeModule } ||
          native.Args[1] is not StringLiteralExpr { Value: string nativeName } || nativeModule.Length == 0 ||
          nativeModule == ":" || nativeModule == "Elixir." || nativeName.Length == 0) {
        throw Fail(function, "extern binding requires exactly two nonempty string arguments: module and function");
      }
      externs.Add(function, (nativeModule, nativeName));
    } else if (function.Body == null) {
      throw Fail(function, "bodyless function without an explicit native extern binding");
    }
    foreach (var parameter in function.Ins.Where(p => !p.IsGhost)) {
      CheckAttributes(parameter, parameter.Attributes);
      CheckType(parameter.Type, parameter);
    }
    CheckType(function.ResultType, function);
    functions.Add(function);
  }

  private void CheckType(DafnyType type, INode node) {
    // Dafny's -> and --> are built-in subset types of ArrowType, not ArrowType instances themselves.
    if (type.AsArrowType is { } arrow) {
      foreach (var argument in arrow.Args) {
        CheckType(argument, node);
      }
      CheckType(arrow.Result, node);
      return;
    }
    type = type.Normalize();
    if (type is BoolType or IntType) {
      return;
    }
    if (type is SeqType sequence) {
      CheckType(sequence.Arg, node);
      return;
    }
    if (type is UserDefinedType user) {
      if (user.ResolvedClass is TypeParameter) {
        return;
      }
      if (user.ResolvedClass is SubsetTypeDecl { Name: "nat" } natural &&
          natural.EnclosingModuleDefinition == program.SystemModuleManager.SystemModule) {
        return;
      }
      if (user.ResolvedClass is IndDatatypeDecl datatype &&
          datatype.EnclosingModuleDefinition != program.SystemModuleManager.SystemModule) {
        foreach (var argument in user.TypeArgs) {
          CheckType(argument, node);
        }
        return;
      }
    }
    throw Fail(node, $"runtime type '{type}' ({type.GetType().Name})");
  }

  private AstTerm Variable(IVariable variable) {
    if (variable.IsGhost) {
      throw new Unsupported(variable.Origin, "ghost value in runtime expression");
    }
    CheckType(variable.Type, variable);
    if (!variables.TryGetValue(variable, out var name)) {
      name = FreshName();
      variables.Add(variable, name);
    }
    // Identity, not source spelling, determines the variable. Nil-context fresh names also survive .ex publication.
    return Ast.Var(name);
  }

  private string FreshName() => "v" + nextVariable++;
  private AstTerm Fresh() => Ast.Var(FreshName());
  private static AstTerm Use(IEnumerable<AstTerm> names) => Ast.Block(names
    .Select(name => Ast.Call("=", Ast.Var("_"), name)).DefaultIfEmpty(Ast.Call("=", Ast.Var("_"), Ast.Atom("nil"))));
  private static AstTerm Call(string name, params AstTerm[] arguments) => Ast.Remote(Runtime, name, arguments);
  private static AstTerm Branch(IEnumerable<AstTerm> patterns, AstTerm body) => Ast.Call("->", Ast.List(patterns), body);
  private static AstTerm Lambda(IEnumerable<AstTerm> parameters, AstTerm body) => Ast.Call("fn", Branch(parameters, body));
  private static AstTerm Case(AstTerm source, IEnumerable<AstTerm> branches) =>
    Ast.Call("case", source, Ast.Keyword(("do", Ast.List(branches))));

  // Only eliminate a creation immediately consumed by application. Unknown or
  // effectful creators retain ordinary calls; all supplied arguments still run.
  private AstTerm? FactoryApplication(ApplyExpr apply) {
    if (SequenceRecursion.Resolve(apply.Function) is not FunctionCallExpr call ||
        !functions.Contains(call.Function) || call.Function.IsGhost || call.IsByMethodCall ||
        externs.ContainsKey(call.Function) || call.Function.Body == null ||
        call.Args.Count != call.Function.Ins.Count ||
        SequenceRecursion.Resolve(call.Function.Body) is not LambdaExpr lambda ||
        apply.Args.Count != lambda.BoundVars.Count ||
        activeFactories.Count >= FactoryDepthLimit || activeFactories.Contains(call.Function)) {
      return null;
    }
    var inputCount = call.Function.Ins.Count(parameter => !parameter.IsGhost) + apply.Args.Count;
    var cost = FactoryBodyCost(lambda.Body, factoryBudget - inputCount);
    if (cost < 0) {
      return null;
    }
    // Preserve checks normally performed while emitting the creator expression.
    foreach (var type in call.ComponentTypes) {
      CheckType(type, call);
    }
    CheckAttributes(lambda, lambda.Attributes);
    if (lambda.Reads.Expressions is { Count: > 0 }) {
      throw Fail(lambda, "heap-dependent lambda reads clauses");
    }
    factoryBudget -= cost + inputCount;

    // Materialize ASTs in the caller context before switching variable/cursor
    // environments. Their runtime bindings remain creator-first, then arguments.
    var inputs = new List<(IVariable Variable, AstTerm Value)>(inputCount);
    for (var i = 0; i < call.Args.Count; i++) {
      if (!call.Function.Ins[i].IsGhost) {
        inputs.Add((call.Function.Ins[i], Expr(call.Args[i])));
      }
    }
    for (var i = 0; i < apply.Args.Count; i++) {
      inputs.Add((lambda.BoundVars[i], Expr(apply.Args[i])));
    }
    var callerVariables = variables;
    var callerSequence = sequenceCursor;
    var callerScalar = scalarCallCursor;
    variables = new Dictionary<IVariable, string>(ReferenceEqualityComparer.Instance);
    sequenceCursor = null;
    scalarCallCursor = null;
    activeFactories.Add(call.Function);
    try {
      var bindings = new List<AstTerm>(inputCount + 2);
      var names = new AstTerm[inputCount];
      for (var i = 0; i < inputs.Count; i++) {
        names[i] = Variable(inputs[i].Variable);
        bindings.Add(Ast.Call("=", names[i], inputs[i].Value));
      }
      if (names.Length != 0) {
        bindings.Add(Use(names));
      }
      bindings.Add(Expr(lambda.Body));
      return Ast.Block(bindings);
    } finally {
      activeFactories.Remove(call.Function);
      variables = callerVariables;
      sequenceCursor = callerSequence;
      scalarCallCursor = callerScalar;
    }
  }

  private static int FactoryBodyCost(Expression expression, int limit) {
    if (limit <= 0) {
      return -1;
    }
    expression = SequenceRecursion.Resolve(expression);
    // Relocating a nested lambda could change the identity of an escaping
    // native function. Keep its original maker and code location instead.
    if (expression is LambdaExpr) {
      return -1;
    }
    var cost = 1;
    foreach (var child in expression.SubExpressions) {
      var childCost = FactoryBodyCost(child, limit - cost);
      if (childCost < 0) {
        return -1;
      }
      cost += childCost;
    }
    return cost;
  }

  private AstTerm Expr(Expression expression) {
    CheckType(expression.Type, expression);
    // Datatype update has a distinct compiled desugaring that erases ghost components.
    if (expression is DatatypeUpdateExpr datatypeUpdate) {
      return Expr(datatypeUpdate.ResolvedCompiledExpression ?? throw Fail(datatypeUpdate, "unresolved datatype update"));
    }
    if (expression is ConcreteSyntaxExpression concrete) {
      return Expr(concrete.ResolvedExpression ?? throw Fail(concrete, "unresolved concrete expression"));
    }
    if (expression is not LetExpr) {
      foreach (var type in expression.ComponentTypes) {
        CheckType(type, expression);
      }
    }
    if (sequenceCursor is { } cursor) {
      if (SequenceRecursion.IsHead(expression, cursor.Sequence)) {
        return Call("seq_index", Variable(cursor.Sequence), cursor.Index);
      }
      if (SequenceRecursion.IsLength(expression, cursor.Sequence)) {
        return Ast.Call("-", cursor.Size, cursor.Index);
      }
    }
    switch (expression) {
      case LiteralExpr { Value: bool value }:
        return Ast.Atom(value ? "true" : "false");
      case LiteralExpr { Value: BigInteger integer }:
        return Ast.Int(integer);
      case IdentifierExpr identifier:
        return Variable(identifier.Var);
      case ITEExpr conditional:
        if (conditional.HowToCompile == ITEExpr.ITECompilation.CompileJustThenBranch) {
          return Expr(conditional.Thn);
        }
        if (conditional.HowToCompile == ITEExpr.ITECompilation.CompileJustElseBranch) {
          return Expr(conditional.Els);
        }
        if (conditional.IsBindingGuard) {
          throw Fail(conditional, "nondeterministic binding guards");
        }
        return Ast.Call("if", Expr(conditional.Test), Ast.Keyword(("do", Expr(conditional.Thn)), ("else", Expr(conditional.Els))));
      case BinaryExpr binary:
        return Binary(binary);
      case UnaryOpExpr unary:
        return unary.ResolvedOp switch {
          UnaryOpExpr.ResolvedOpcode.BoolNot => Ast.Call("not", Expr(unary.E)),
          UnaryOpExpr.ResolvedOpcode.SeqLength => Call("seq_length", Expr(unary.E)),
          UnaryOpExpr.ResolvedOpcode.Lit => Expr(unary.E),
          _ => throw Fail(unary, "unary operator " + unary.ResolvedOp)
        };
      case FunctionCallExpr call:
        if (!functions.Contains(call.Function) || call.Function.IsGhost || call.IsByMethodCall) {
          throw Fail(call, "call to a function outside the supported pure library");
        }
        if (scalarCallCursor is { } scalar && ReferenceEquals(call.Function, scalar.Function)) {
          return Ast.Call(scalar.Name, scalar.Arguments);
        }
        var arguments = call.Args.Where((_, i) => !call.Function.Ins[i].IsGhost).Select(Expr);
        return Ast.Remote(ModuleName(call.Function.EnclosingClass.EnclosingModuleDefinition), "df_" + call.Function.Name, arguments);
      case LambdaExpr lambda:
        CheckAttributes(lambda, lambda.Attributes);
        if (lambda.Reads.Expressions is { Count: > 0 }) {
          throw Fail(lambda, "heap-dependent lambda reads clauses");
        }
        var parameters = lambda.BoundVars.Select(Variable).ToList();
        return Lambda(parameters, Ast.Block([Use(parameters), Expr(lambda.Body)]));
      case ApplyExpr apply:
        return FactoryApplication(apply) ?? Ast.Invoke(Expr(apply.Function), apply.Args.Select(Expr));
      case DatatypeValue value:
        if (value.Ctor == null || value.Ctor.EnclosingDatatype is not IndDatatypeDecl datatype || !datatypes.Contains(datatype)) {
          throw Fail(value, "constructor outside the supported inductive datatypes");
        }
        return Ast.TupleValue(new[] { ConstructorTag(value.Ctor) }.Concat(value.Arguments
          .Where((_, i) => !value.Ctor.Formals[i].IsGhost).Select(Expr)));
      case MemberSelectExpr select:
        return Member(select);
      case SeqDisplayExpr sequence:
        return Ast.TupleValue(sequence.Elements.Select(Expr));
      case SeqSelectExpr select:
        if (select.SelectOne) {
          return Call("seq_index", Expr(select.Seq), Expr(select.E0!));
        }
        var low = select.E0 == null ? Ast.Int(0) : Expr(select.E0);
        if (select.E1 != null) {
          return Call("seq_slice", Expr(select.Seq), low, Expr(select.E1));
        }
        var source = Fresh();
        return Ast.Invoke(Lambda([source], Call("seq_slice", source, low, Call("seq_length", source))), [Expr(select.Seq)]);
      case SeqUpdateExpr update:
        return Call("seq_update", Expr(update.Seq), Expr(update.Index), Expr(update.Value));
      case LetExpr let:
        return Let(let);
      case NestedMatchExpr match:
        CheckAttributes(match, match.Attributes);
        return Expr(match.Flattened ?? throw Fail(match, "unresolved nested match"));
      case MatchExpr match:
        return Match(match);
      case StmtExpr statement:
        if (!statement.S.IsGhost) {
          throw Fail(statement.S, "runtime statement in a function expression");
        }
        return Expr(statement.E);
      default:
        throw Fail(expression, "runtime expression " + expression.GetType().Name);
    }
  }

  private AstTerm Binary(BinaryExpr binary) {
    var left = Expr(binary.E0);
    var right = Expr(binary.E1);
    var op = binary.ResolvedOp switch {
      BinaryExpr.ResolvedOpcode.Iff or BinaryExpr.ResolvedOpcode.EqCommon or BinaryExpr.ResolvedOpcode.SeqEq => "===",
      BinaryExpr.ResolvedOpcode.NeqCommon or BinaryExpr.ResolvedOpcode.SeqNeq => "!==",
      BinaryExpr.ResolvedOpcode.And => "and",
      BinaryExpr.ResolvedOpcode.Or => "or",
      BinaryExpr.ResolvedOpcode.Lt => "<",
      BinaryExpr.ResolvedOpcode.Le => "<=",
      BinaryExpr.ResolvedOpcode.Gt => ">",
      BinaryExpr.ResolvedOpcode.Ge => ">=",
      BinaryExpr.ResolvedOpcode.Add => "+",
      BinaryExpr.ResolvedOpcode.Sub => "-",
      BinaryExpr.ResolvedOpcode.Mul => "*",
      _ => null
    };
    if (op != null) {
      return Ast.Call(op, left, right);
    }
    return binary.ResolvedOp switch {
      BinaryExpr.ResolvedOpcode.Imp => Ast.Call("or", Ast.Call("not", left), right),
      BinaryExpr.ResolvedOpcode.Div => Call("int_div", left, right),
      BinaryExpr.ResolvedOpcode.Mod => Call("int_mod", left, right),
      BinaryExpr.ResolvedOpcode.Concat => Call("seq_concat", left, right),
      BinaryExpr.ResolvedOpcode.InSeq => Call("seq_contains", right, left),
      BinaryExpr.ResolvedOpcode.NotInSeq => Ast.Call("not", Call("seq_contains", right, left)),
      _ => throw Fail(binary, "binary operator " + binary.ResolvedOp)
    };
  }

  private AstTerm Member(MemberSelectExpr select) {
    if (select.Member.IsGhost) {
      throw Fail(select, "ghost member in runtime expression");
    }
    if (select.Member is Function function) {
      if (!functions.Contains(function) || function.Ins.Any(p => p.IsGhost) || select.AtLabel != null) {
        throw Fail(select, "function value outside the supported pure library");
      }
      var reference = Ast.Remote(ModuleName(function.EnclosingClass.EnclosingModuleDefinition), "df_" + function.Name, []);
      return Ast.Call("&", Ast.Call("/", reference, Ast.Int(function.Ins.Count)));
    }
    if (select.Member is DatatypeDiscriminator && select.Member.EnclosingClass is IndDatatypeDecl datatype) {
      var constructor = datatype.Ctors.SingleOrDefault(c => c.QueryField == select.Member)
        ?? throw Fail(select, "unresolved datatype discriminator");
      return Ast.Call("===", Ast.Call("elem", Expr(select.Obj), Ast.Int(0)), ConstructorTag(constructor));
    }
    if (select.Member is DatatypeDestructor destructor) {
      var branches = new List<AstTerm>();
      for (var i = 0; i < destructor.EnclosingCtors.Count; i++) {
        var constructor = destructor.EnclosingCtors[i];
        var selected = destructor.CorrespondingFormals[i];
        var value = Fresh();
        var fields = constructor.Formals.Where(f => !f.IsGhost).Select(f => f == selected ? value : Ast.Var("_"));
        branches.Add(Branch([Ast.TupleValue(new[] { ConstructorTag(constructor) }.Concat(fields))], value));
      }
      return Case(Expr(select.Obj), branches);
    }
    throw Fail(select, "member access other than pure functions, datatype discriminators and destructors");
  }

  private AstTerm Pattern(CasePattern<BoundVar> pattern) {
    if (pattern.Var != null) {
      return pattern.Var.IsGhost ? Ast.Var("_") : Variable(pattern.Var);
    }
    if (pattern.Ctor == null || pattern.Ctor.EnclosingDatatype is not IndDatatypeDecl datatype || !datatypes.Contains(datatype)) {
      throw Fail(pattern, "pattern outside the supported inductive datatypes");
    }
    return Ast.TupleValue(new[] { ConstructorTag(pattern.Ctor) }.Concat((pattern.Arguments ?? [])
      .Where((_, i) => !pattern.Ctor.Formals[i].IsGhost).Select(Pattern)));
  }

  private AstTerm Let(LetExpr let, Func<Expression, AstTerm>? emitBody = null) {
    CheckAttributes(let, let.Attributes);
    if (!let.Exact) {
      throw Fail(let, "nondeterministic let-such-that expressions");
    }
    var patterns = new List<AstTerm>();
    var values = new List<AstTerm>();
    var bound = new List<AstTerm>();
    for (var i = 0; i < let.LHSs.Count; i++) {
      var pattern = let.LHSs[i];
      if (pattern.Vars.Any() && pattern.Vars.All(v => v.IsGhost)) {
        continue;
      }
      values.Add(Expr(let.RHSs[i]));
      patterns.Add(Pattern(pattern));
      bound.AddRange(pattern.Vars.Where(v => !v.IsGhost).Select(Variable));
    }
    var body = emitBody == null ? Expr(let.Body) : emitBody(let.Body);
    return patterns.Count == 0 ? body : Case(Ast.TupleValue(values),
      [Branch([Ast.TupleValue(patterns)], Ast.Block([Use(bound), body]))]);
  }

  private AstTerm Match(MatchExpr match, Func<Expression, int, AstTerm>? emitBody = null) {
    if (match.Cases.Count == 0) {
      throw Fail(match, "empty runtime match");
    }
    var source = Expr(match.Source);
    var branches = new List<AstTerm>();
    for (var clauseIndex = 0; clauseIndex < match.Cases.Count; clauseIndex++) {
      var clause = match.Cases[clauseIndex];
      CheckAttributes(clause, clause.Attributes);
      if (clause.Ctor.IsGhost) {
        continue;
      }
      var arguments = clause.Arguments.Where((_, i) => !clause.Ctor.Formals[i].IsGhost).Select(Variable).ToList();
      var pattern = Ast.TupleValue(new[] { ConstructorTag(clause.Ctor) }.Concat(arguments));
      branches.Add(Branch([pattern], Ast.Block([Use(arguments),
        emitBody == null ? Expr(clause.Body) : emitBody(clause.Body, clauseIndex)])));
    }
    return Case(source, branches);
  }
}
