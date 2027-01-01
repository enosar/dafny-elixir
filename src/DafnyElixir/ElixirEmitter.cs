using System.Globalization;
using System.Numerics;
using System.Reflection;
using System.Text;
using Microsoft.Dafny;
using DafnyProgram = Microsoft.Dafny.Program;
using DafnyType = Microsoft.Dafny.Type;

namespace DafnyElixir;

internal sealed class ElixirEmitter(DafnyProgram program) {
  private readonly HashSet<Function> functions = new(ReferenceEqualityComparer.Instance);
  private readonly HashSet<IndDatatypeDecl> datatypes = new(ReferenceEqualityComparer.Instance);
  private readonly Dictionary<IVariable, string> variables = new(ReferenceEqualityComparer.Instance);
  private int nextVariable;
  private const string Runtime = "DafnyElixir.Runtime.";

  private static Unsupported Fail(INode node, string description) => new(node.Origin, description);

  public string Emit() {
    var include = program.Compilation.Includes.Concat(program.DefaultModuleDef.Includes)
      .Concat(program.Files.SelectMany(f => f.Includes)).FirstOrDefault();
    if (include != null) {
      throw Fail(include, "include directives; this experiment accepts one audited source file");
    }
    var assumption = Microsoft.Dafny.Auditor.AuditReport.BuildReport(program).AllAssumptions()
      .SelectMany(entry => entry.Value).FirstOrDefault();
    if (assumption != null) {
      throw new Unsupported(assumption.Tok, "audit finding: " + assumption.desc.Issue);
    }
    var modules = program.RawModules().Where(m => m != program.SystemModuleManager.SystemModule).ToList();
    foreach (var module in modules) {
      ValidateModule(module);
    }
    // Check every runtime declaration, including unreferenced declarations, before emitting any bodies.
    foreach (var module in modules) {
      foreach (var declaration in module.TopLevelDecls) {
        ValidateDeclaration(declaration);
      }
    }
    var output = new StringBuilder();
    using (var runtime = Assembly.GetExecutingAssembly().GetManifestResourceStream("DafnyElixir.Runtime.ex")
      ?? throw new InvalidOperationException("Embedded Elixir runtime is missing.")) {
      using var reader = new StreamReader(runtime);
      output.AppendLine(reader.ReadToEnd());
    }
    foreach (var module in modules) {
      var members = module.TopLevelDecls.OfType<DefaultClassDecl>().SelectMany(c => c.Members)
        .OfType<Function>().Where(f => !f.IsGhost).ToList();
      output.Append("defmodule ").Append(ModuleName(module)).AppendLine(" do");
      foreach (var function in members) {
        variables.Clear();
        nextVariable = 0;
        var arguments = function.Ins.Where(f => !f.IsGhost).Select(Variable).ToList();
        var body = Expr(function.Body!);
        output.Append("  def df_").Append(function.Name).Append('(').Append(string.Join(", ", arguments))
          .AppendLine(") do");
        output.Append("    ").AppendLine(Use(arguments));
        output.Append("    ").AppendLine(body);
        output.AppendLine("  end");
      }
      output.AppendLine("end");
    }
    return output.ToString();
  }

  private static void Name(INode node, string name) {
    if (name.Length == 0 || name.Any(c => !(c is >= 'A' and <= 'Z' or >= 'a' and <= 'z' or >= '0' and <= '9' or '_'))) {
      throw Fail(node, $"runtime declaration name '{name}'; use ASCII letters, digits and underscores");
    }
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

  private static string ConstructorTag(DatatypeCtor constructor) {
    var datatype = constructor.EnclosingDatatype!;
    var path = ModulePath(datatype.EnclosingModuleDefinition);
    var prefix = path.Count == 0 ? "$default" : string.Join(".", path.Select(m => m.Name));
    return ":\"" + prefix + "." + datatype.Name + "." + constructor.Name + "\"";
  }

  // Only proof/diagnostic metadata has a meaning that can safely be erased here. Unknown attributes
  // fail closed instead of accidentally accepting an attribute that changes runtime representation.
  private static readonly HashSet<string> ErasableAttributes = new(StringComparer.Ordinal) {
    "opaque", "transparent", "auto_generated", "induction", "fuel", "rlimit", "timeLimit",
    "timeLimitMultiplier", "vcs_split_on_every_assert", "vcs_max_cost", "vcs_max_splits",
    "vcs_max_keep_going_splits", "vcs_keep_going_timeout", "isolate_assertions", "priority",
    "focus", "split_here", "trigger", "nowarn", "warnShadowing", "autoRevealDependencies",
    "abstemious", "resource_limit", "error", "success"
  };

  private static void CheckAttributes(INode node, Attributes? attributes) {
    for (var attribute = attributes; attribute != null; attribute = attribute.Prev) {
      if (!ErasableAttributes.Contains(attribute.Name)) {
        throw Fail(node, $"attribute {{:{attribute.Name}}}");
      }
    }
  }

  private static void ValidateModule(ModuleDefinition module) {
    CheckAttributes(module, module.Attributes);
    foreach (var part in ModulePath(module)) {
      Name(part, part.Name);
    }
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
        Name(datatype, datatype.Name);
        CheckAttributes(datatype, datatype.Attributes);
        if (datatype.Traits.Count != 0) {
          throw Fail(datatype, "datatype inheritance");
        }
        datatypes.Add(datatype);
        foreach (var constructor in datatype.Ctors) {
          Name(constructor, constructor.Name);
          CheckAttributes(constructor, constructor.Attributes);
          if (constructor.IsGhost) {
            throw Fail(constructor, "ghost datatype constructors");
          }
          foreach (var field in constructor.Formals.Where(f => !f.IsGhost)) {
            if (field.HasName) {
              Name(field, field.Name);
            }
            CheckAttributes(field, field.Attributes);
            CheckType(field.Type, field);
          }
        }
        foreach (var member in datatype.Members) {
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
    if (member.IsGhost) {
      return; // Verification has checked proofs. Do not inspect or compile ghost statements.
    }
    Name(member, member.Name);
    CheckAttributes(member, member.Attributes);
    if (member is not Function function || !function.IsStatic || function.EnclosingClass is not DefaultClassDecl) {
      throw Fail(member, "runtime methods, fields, classes and heap operations; only top-level pure functions are supported");
    }
    if (function is TwoStateFunction or ExtremePredicate or PrefixPredicate || function.ByMethodBody != null || function.Body == null) {
      throw Fail(function, "two-state, extreme, bodyless or by-method functions");
    }
    if (function.Reads.Expressions is { Count: > 0 }) {
      throw Fail(function, "heap-dependent function reads clauses");
    }
    foreach (var parameter in function.Ins.Where(p => !p.IsGhost)) {
      CheckAttributes(parameter, parameter.Attributes);
      CheckType(parameter.Type, parameter);
    }
    CheckType(function.ResultType, function);
    functions.Add(function);
  }

  private void CheckType(DafnyType type, INode node) {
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

  private string Variable(IVariable variable) {
    if (variable.IsGhost) {
      throw new Unsupported(variable.Origin, "ghost value in runtime expression");
    }
    CheckType(variable.Type, variable);
    if (!variables.TryGetValue(variable, out var name)) {
      name = Fresh();
      variables.Add(variable, name);
    }
    return name;
  }

  private string Fresh() => "v" + nextVariable++;
  private static string Tuple(IEnumerable<string> elements) => "{" + string.Join(", ", elements) + "}";
  private static string Use(IEnumerable<string> names) =>
    string.Join("; ", names.Select(name => "_ = " + name).DefaultIfEmpty("_ = nil"));
  private static string Call(string name, params string[] arguments) => Runtime + name + "(" + string.Join(", ", arguments) + ")";

  private string Expr(Expression expression) {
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
    switch (expression) {
      case LiteralExpr { Value: bool value }:
        return value ? "true" : "false";
      case LiteralExpr { Value: BigInteger integer }:
        return integer.ToString(CultureInfo.InvariantCulture);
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
        return "(if " + Expr(conditional.Test) + ", do: " + Expr(conditional.Thn) + ", else: " + Expr(conditional.Els) + ")";
      case BinaryExpr binary:
        return Binary(binary);
      case UnaryOpExpr unary:
        return unary.ResolvedOp switch {
          UnaryOpExpr.ResolvedOpcode.BoolNot => "(not " + Expr(unary.E) + ")",
          UnaryOpExpr.ResolvedOpcode.SeqLength => Call("seq_length", Expr(unary.E)),
          UnaryOpExpr.ResolvedOpcode.Lit => Expr(unary.E),
          _ => throw Fail(unary, "unary operator " + unary.ResolvedOp)
        };
      case FunctionCallExpr call:
        if (!functions.Contains(call.Function) || call.Function.IsGhost || call.IsByMethodCall) {
          throw Fail(call, "call to a function outside the supported pure library");
        }
        var arguments = call.Args.Where((_, i) => !call.Function.Ins[i].IsGhost).Select(Expr);
        return ModuleName(call.Function.EnclosingClass.EnclosingModuleDefinition) + ".df_" + call.Function.Name +
          "(" + string.Join(", ", arguments) + ")";
      case DatatypeValue value:
        if (value.Ctor == null || value.Ctor.EnclosingDatatype is not IndDatatypeDecl datatype || !datatypes.Contains(datatype)) {
          throw Fail(value, "constructor outside the supported inductive datatypes");
        }
        return Tuple(new[] { ConstructorTag(value.Ctor) }.Concat(value.Arguments
          .Where((_, i) => !value.Ctor.Formals[i].IsGhost).Select(Expr)));
      case MemberSelectExpr select:
        return Member(select);
      case SeqDisplayExpr sequence:
        return Tuple(sequence.Elements.Select(Expr));
      case SeqSelectExpr select:
        if (select.SelectOne) {
          return Call("seq_index", Expr(select.Seq), Expr(select.E0!));
        }
        var low = select.E0 == null ? "0" : Expr(select.E0);
        if (select.E1 != null) {
          return Call("seq_slice", Expr(select.Seq), low, Expr(select.E1));
        }
        var source = Fresh();
        return "(fn " + source + " -> " + Call("seq_slice", source, low, Call("seq_length", source)) + " end).(" + Expr(select.Seq) + ")";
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

  private string Binary(BinaryExpr binary) {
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
      return "(" + left + " " + op + " " + right + ")";
    }
    return binary.ResolvedOp switch {
      BinaryExpr.ResolvedOpcode.Imp => "((not " + left + ") or " + right + ")",
      BinaryExpr.ResolvedOpcode.Div => Call("int_div", left, right),
      BinaryExpr.ResolvedOpcode.Mod => Call("int_mod", left, right),
      BinaryExpr.ResolvedOpcode.Concat => Call("seq_concat", left, right),
      BinaryExpr.ResolvedOpcode.InSeq => Call("seq_contains", right, left),
      BinaryExpr.ResolvedOpcode.NotInSeq => "(not " + Call("seq_contains", right, left) + ")",
      _ => throw Fail(binary, "binary operator " + binary.ResolvedOp)
    };
  }

  private string Member(MemberSelectExpr select) {
    if (select.Member.IsGhost) {
      throw Fail(select, "ghost member in runtime expression");
    }
    if (select.Member is DatatypeDiscriminator && select.Member.EnclosingClass is IndDatatypeDecl datatype) {
      var constructor = datatype.Ctors.SingleOrDefault(c => c.QueryField == select.Member)
        ?? throw Fail(select, "unresolved datatype discriminator");
      return "(elem(" + Expr(select.Obj) + ", 0) === " + ConstructorTag(constructor) + ")";
    }
    if (select.Member is DatatypeDestructor destructor) {
      var branches = new List<string>();
      for (var i = 0; i < destructor.EnclosingCtors.Count; i++) {
        var constructor = destructor.EnclosingCtors[i];
        var selected = destructor.CorrespondingFormals[i];
        var value = Fresh();
        var fields = constructor.Formals.Where(f => !f.IsGhost).Select(f => f == selected ? value : "_");
        branches.Add(Tuple(new[] { ConstructorTag(constructor) }.Concat(fields)) + " -> " + value);
      }
      return "(case " + Expr(select.Obj) + " do " + string.Join("; ", branches) + " end)";
    }
    throw Fail(select, "member access other than datatype discriminators and destructors");
  }

  private string Pattern(CasePattern<BoundVar> pattern) {
    if (pattern.Var != null) {
      return pattern.Var.IsGhost ? "_" : Variable(pattern.Var);
    }
    if (pattern.Ctor == null || pattern.Ctor.EnclosingDatatype is not IndDatatypeDecl datatype || !datatypes.Contains(datatype)) {
      throw Fail(pattern, "pattern outside the supported inductive datatypes");
    }
    return Tuple(new[] { ConstructorTag(pattern.Ctor) }.Concat((pattern.Arguments ?? [])
      .Where((_, i) => !pattern.Ctor.Formals[i].IsGhost).Select(Pattern)));
  }

  private string Let(LetExpr let) {
    CheckAttributes(let, let.Attributes);
    if (!let.Exact) {
      throw Fail(let, "nondeterministic let-such-that expressions");
    }
    var patterns = new List<string>();
    var values = new List<string>();
    var bound = new List<string>();
    for (var i = 0; i < let.LHSs.Count; i++) {
      var pattern = let.LHSs[i];
      if (pattern.Vars.Any() && pattern.Vars.All(v => v.IsGhost)) {
        continue;
      }
      values.Add(Expr(let.RHSs[i]));
      patterns.Add(Pattern(pattern));
      bound.AddRange(pattern.Vars.Where(v => !v.IsGhost).Select(Variable));
    }
    var body = Expr(let.Body);
    return patterns.Count == 0 ? body : "(case " + Tuple(values) + " do " + Tuple(patterns) + " -> " + Use(bound) + "; " + body + " end)";
  }

  private string Match(MatchExpr match) {
    if (match.Cases.Count == 0) {
      throw Fail(match, "empty runtime match");
    }
    var source = Expr(match.Source);
    var branches = new List<string>();
    foreach (var clause in match.Cases) {
      CheckAttributes(clause, clause.Attributes);
      if (clause.Ctor.IsGhost) {
        continue;
      }
      var arguments = clause.Arguments.Where((_, i) => !clause.Ctor.Formals[i].IsGhost).Select(Variable).ToList();
      branches.Add(Tuple(new[] { ConstructorTag(clause.Ctor) }.Concat(arguments)) + " -> " + Use(arguments) + "; " + Expr(clause.Body));
    }
    return "(case " + source + " do " + string.Join("; ", branches) + " end)";
  }
}
