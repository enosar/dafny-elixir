using Microsoft.Dafny;

namespace DafnyElixir;

internal sealed partial class ElixirEmitter {
  private AstTerm? TrySequenceExpr(Expression expression) => expression switch {
    SeqConstructionExpr construction => Call("seq_create", Expr(construction.N), Expr(construction.Initializer)),
    _ => null
  };

  private AstTerm? TrySequenceBinary(BinaryExpr binary, AstTerm left, AstTerm right) {
    if (binary.ResolvedOp is BinaryExpr.ResolvedOpcode.InSeq or BinaryExpr.ResolvedOpcode.NotInSeq) {
      var element = Fresh();
      var sequence = Fresh();
      var membership = Ast.Block([Ast.Call("=", element, left), Ast.Call("=", sequence, right),
        Call("seq_contains", sequence, element)]);
      return binary.ResolvedOp == BinaryExpr.ResolvedOpcode.InSeq
        ? membership : Ast.Call("not", membership);
    }
    return binary.ResolvedOp switch {
      BinaryExpr.ResolvedOpcode.Prefix => Call("seq_prefix", left, right, Ast.Atom("false")),
      BinaryExpr.ResolvedOpcode.ProperPrefix => Call("seq_prefix", left, right, Ast.Atom("true")),
      _ => null
    };
  }
}
