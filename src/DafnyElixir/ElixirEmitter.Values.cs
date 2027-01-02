using System.Numerics;
using Microsoft.BaseTypes;
using Microsoft.Dafny;
using DafnyType = Microsoft.Dafny.Type;

namespace DafnyElixir;

internal sealed partial class ElixirEmitter {
  private const string ValuesRuntime = "DafnyElixir.Runtime.Values";
  private static AstTerm ValueCall(string name, params AstTerm[] arguments) =>
    Ast.Remote(ValuesRuntime, name, arguments);

  private bool CheckScalarType(DafnyType type, INode node) =>
    type is CharType or RealType or BitvectorType or BigOrdinalType;

  private bool UnicodeCharacters => program.Options.Get(CommonOptionBag.UnicodeCharacters);

  private IEnumerable<AstTerm> CharacterValues(string text, bool verbatim) {
    // The upstream decoder also preserves UTF-16 units in verbatim strings. Join pairs
    // in scalar mode, without normalization or conversion through UTF-8/graphemes.
    using var characters = Util.UnescapedCharacters(program.Options, text, verbatim).GetEnumerator();
    while (characters.MoveNext()) {
      var character = characters.Current;
      if (UnicodeCharacters && character is >= 0xD800 and <= 0xDBFF) {
        if (!characters.MoveNext() || characters.Current is < 0xDC00 or > 0xDFFF) {
          throw new InvalidOperationException("Unpaired surrogate in resolved Unicode literal");
        }
        character = char.ConvertToUtf32((char)character, (char)characters.Current);
      }
      yield return Ast.Int(character);
    }
  }

  private AstTerm? TryScalarExpr(Expression expression) {
    switch (expression) {
      case CharLiteralExpr character:
        return CharacterValues((string)character.Value!, false).Single();
      case StringLiteralExpr text:
        return Ast.TupleValue(CharacterValues((string)text.Value!, text.IsVerbatim));
      case LiteralExpr { Value: BigDec number }:
        var numerator = number.Mantissa;
        var denominator = BigInteger.One;
        if (number.Exponent >= 0) {
          numerator *= BigInteger.Pow(10, number.Exponent);
        } else {
          denominator = BigInteger.Pow(10, checked(-number.Exponent));
        }
        var gcd = BigInteger.GreatestCommonDivisor(numerator, denominator);
        return Ast.TupleValue([Ast.Atom("$dafny.real"), Ast.Int(numerator / gcd), Ast.Int(denominator / gcd)]);
      case LiteralExpr { Value: BigInteger integer } when RepresentationType(expression.Type) is RealType:
        return ValueCall("real", Ast.Int(integer), Ast.Int(1));
      case UnaryOpExpr { ResolvedOp: UnaryOpExpr.ResolvedOpcode.BVNot } unary:
        var bitvector = (BitvectorType)RepresentationType(unary.Type);
        return ValueCall("bv_not", Expr(unary.E), Ast.Int(bitvector.Width));
      case ConversionExpr conversion:
        return ScalarConversion(conversion);
      case FunctionCallExpr call when IsBuiltinRotation(call.Function, call.Receiver.Type):
        if (call.Args.Count != 1 || call.AtLabel != null || call.IsByMethodCall) {
          throw Fail(call, "invalid bitvector rotation call");
        }
        return ValueCall(call.Function.Name == "RotateLeft" ? "bv_rotate_left" : "bv_rotate_right",
          Expr(call.Receiver), Expr(call.Args[0]), Ast.Int(((BitvectorType)RepresentationType(call.Receiver.Type)).Width));
      default:
        return null;
    }
  }

  private AstTerm ScalarConversion(ConversionExpr conversion) {
    var from = RepresentationType(conversion.E.Type);
    var to = RepresentationType(conversion.ToType);
    // Erased aliases/subsets/newtypes, including nonnumeric value representations.
    // CheckType still rejects heap/object types before this hook is reached.
    if (from.Equals(to)) {
      return Expr(conversion.E);
    }
    static bool Numeric(DafnyType type) => type is IntType or RealType or CharType or BitvectorType or BigOrdinalType;
    if (!Numeric(from) || !Numeric(to)) {
      throw Fail(conversion, $"conversion from '{conversion.E.Type}' to '{conversion.ToType}'");
    }
    var value = Expr(conversion.E);
    if (from is RealType) {
      value = ValueCall("real_to_int", value);
    }
    return to switch {
      RealType => ValueCall("real", value, Ast.Int(1)),
      CharType => ValueCall("char", value, Ast.Atom(UnicodeCharacters ? "true" : "false")),
      BitvectorType vector => ValueCall("bv_cast", value, Ast.Int(vector.Width)),
      BigOrdinalType => ValueCall("ordinal", value),
      IntType => value,
      _ => throw Fail(conversion, "unsupported scalar conversion")
    };
  }

  private AstTerm? TryScalarBinary(BinaryExpr binary, AstTerm left, AstTerm right) {
    var operandType = RepresentationType(binary.E0.Type);
    if (operandType is RealType) {
      var name = binary.ResolvedOp switch {
        BinaryExpr.ResolvedOpcode.Add => "real_add",
        BinaryExpr.ResolvedOpcode.Sub => "real_sub",
        BinaryExpr.ResolvedOpcode.Mul => "real_mul",
        BinaryExpr.ResolvedOpcode.Div => "real_div",
        BinaryExpr.ResolvedOpcode.Lt => "real_lt",
        BinaryExpr.ResolvedOpcode.Le => "real_le",
        BinaryExpr.ResolvedOpcode.Gt => "real_gt",
        BinaryExpr.ResolvedOpcode.Ge => "real_ge",
        // Canonical representation makes structural equality valid even as map keys.
        _ => null
      };
      return name == null ? null : ValueCall(name, left, right);
    }
    if (operandType is BitvectorType vector) {
      var name = binary.ResolvedOp switch {
        BinaryExpr.ResolvedOpcode.Add => "bv_add",
        BinaryExpr.ResolvedOpcode.Sub => "bv_sub",
        BinaryExpr.ResolvedOpcode.Mul => "bv_mul",
        BinaryExpr.ResolvedOpcode.Div => "bv_div",
        BinaryExpr.ResolvedOpcode.Mod => "bv_mod",
        BinaryExpr.ResolvedOpcode.BitwiseAnd => "bv_and",
        BinaryExpr.ResolvedOpcode.BitwiseOr => "bv_or",
        BinaryExpr.ResolvedOpcode.BitwiseXor => "bv_xor",
        BinaryExpr.ResolvedOpcode.LeftShift => "bv_shl",
        BinaryExpr.ResolvedOpcode.RightShift => "bv_shr",
        _ => null
      };
      return name == null ? null : ValueCall(name, left, right, Ast.Int(vector.Width));
    }
    if (operandType is CharType) {
      var op = binary.ResolvedOp switch {
        BinaryExpr.ResolvedOpcode.LtChar => "<",
        BinaryExpr.ResolvedOpcode.LeChar => "<=",
        BinaryExpr.ResolvedOpcode.GtChar => ">",
        BinaryExpr.ResolvedOpcode.GeChar => ">=",
        BinaryExpr.ResolvedOpcode.Add => "+",
        BinaryExpr.ResolvedOpcode.Sub => "-",
        _ => null
      };
      if (op != null) {
        var result = Ast.Call(op, left, right);
        return RepresentationType(binary.Type) is CharType
          ? ValueCall("char", result, Ast.Atom(UnicodeCharacters ? "true" : "false")) : result;
      }
    }
    if (operandType is BigOrdinalType && binary.ResolvedOp == BinaryExpr.ResolvedOpcode.Sub) {
      return ValueCall("ordinal_sub", left, right);
    }
    return null;
  }

  private bool IsBuiltinRotation(MemberDecl member, DafnyType receiver) =>
    member is SpecialFunction && member.Name is "RotateLeft" or "RotateRight" &&
    member.EnclosingClass is ValuetypeDecl &&
    member.EnclosingClass.EnclosingModuleDefinition == program.SystemModuleManager.SystemModule &&
    RepresentationType(receiver) is BitvectorType;

  private AstTerm? TryScalarMember(MemberSelectExpr select) {
    if (IsBuiltinRotation(select.Member, select.Obj.Type)) {
      // Evaluate the receiver now, not when the returned function is invoked.
      var receiver = Fresh();
      var count = Fresh();
      var width = ((BitvectorType)RepresentationType(select.Obj.Type)).Width;
      return Ast.Invoke(Lambda([receiver], Lambda([count],
        ValueCall(select.Member.Name == "RotateLeft" ? "bv_rotate_left" : "bv_rotate_right",
          receiver, count, Ast.Int(width)))), [Expr(select.Obj)]);
    }
    if (select.Member is not SpecialField field ||
        field.EnclosingClass.EnclosingModuleDefinition != program.SystemModuleManager.SystemModule) {
      return null;
    }
    var name = field.SpecialId switch {
      SpecialField.ID.Floor when RepresentationType(select.Obj.Type) is RealType => "real_floor",
      SpecialField.ID.IsNat when RepresentationType(select.Obj.Type) is BigOrdinalType => "ordinal_is_nat",
      SpecialField.ID.IsLimit when RepresentationType(select.Obj.Type) is BigOrdinalType => "ordinal_is_limit",
      SpecialField.ID.IsSucc when RepresentationType(select.Obj.Type) is BigOrdinalType => "ordinal_is_succ",
      SpecialField.ID.Offset when RepresentationType(select.Obj.Type) is BigOrdinalType => "ordinal",
      _ => null
    };
    return name == null ? null : ValueCall(name, Expr(select.Obj));
  }
}
