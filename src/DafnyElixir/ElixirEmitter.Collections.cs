using Microsoft.Dafny;
using DafnyType = Microsoft.Dafny.Type;

namespace DafnyElixir;

internal sealed partial class ElixirEmitter {
  private const string CollectionsRuntime = "DafnyElixir.Runtime.Collections";
  private static AstTerm CollectionCall(string name, params AstTerm[] arguments) =>
    Ast.Remote(CollectionsRuntime, name, arguments);

  private bool CheckCollectionType(DafnyType type, INode node) {
    switch (type) {
      case SetType set:
        CheckType(set.Arg!, node);
        return true;
      case MultiSetType multiset:
        CheckType(multiset.Arg!, node);
        return true;
      case MapType map:
        CheckType(map.Domain, node);
        // Values need not support equality: e.g. map<int, int -> int> is executable.
        CheckType(map.Range, node);
        return true;
      default:
        return false;
    }
  }

  private AstTerm? TryCollectionExpr(Expression expression) {
    switch (expression) {
      case SetDisplayExpr set:
        return CollectionCall("set_from_list", Ast.List(set.Elements.Select(Expr)));
      case MultiSetDisplayExpr multiset:
        return CollectionCall("multiset_from_list", Ast.List(multiset.Elements.Select(Expr)));
      case MapDisplayExpr map:
        return CollectionCall("map_from_pairs", Ast.List(map.Elements.Select(pair =>
          Ast.TupleValue([Expr(pair.A), Expr(pair.B)]))));
      case MultiSetFormingExpr forming:
        return RepresentationType(forming.E.Type) switch {
          SeqType => CollectionCall("multiset_from_seq", Expr(forming.E)),
          SetType => CollectionCall("multiset_from_set", Expr(forming.E)),
          _ => throw Fail(forming, "multiset conversion requires a sequence or finite set")
        };
      case SeqSelectExpr { SelectOne: true } select:
        return RepresentationType(select.Seq.Type) switch {
          MapType => CollectionCall("map_get", Expr(select.Seq), Expr(select.E0!)),
          MultiSetType => CollectionCall("multiset_count", Expr(select.Seq), Expr(select.E0!)),
          _ => null
        };
      case SeqUpdateExpr update:
        return RepresentationType(update.Seq.Type) switch {
          MapType => CollectionCall("map_update", Expr(update.Seq), Expr(update.Index), Expr(update.Value)),
          MultiSetType => CollectionCall("multiset_update", Expr(update.Seq), Expr(update.Index), Expr(update.Value)),
          _ => null
        };
      case UnaryOpExpr unary:
        var helper = unary.ResolvedOp switch {
          UnaryOpExpr.ResolvedOpcode.SetCard => "set_cardinality",
          UnaryOpExpr.ResolvedOpcode.MultiSetCard => "multiset_cardinality",
          UnaryOpExpr.ResolvedOpcode.MapCard => "map_cardinality",
          _ => null
        };
        return helper == null ? null : CollectionCall(helper, Expr(unary.E));
      default:
        return null;
    }
  }

  private AstTerm? TryCollectionBinary(BinaryExpr binary, AstTerm left, AstTerm right) {
    var helper = binary.ResolvedOp switch {
      BinaryExpr.ResolvedOpcode.SetEq or BinaryExpr.ResolvedOpcode.SetNeq => "set_equal",
      BinaryExpr.ResolvedOpcode.Subset => "set_subset",
      BinaryExpr.ResolvedOpcode.ProperSubset => "set_proper_subset",
      BinaryExpr.ResolvedOpcode.Superset => "set_subset",
      BinaryExpr.ResolvedOpcode.ProperSuperset => "set_proper_subset",
      BinaryExpr.ResolvedOpcode.Disjoint => "set_disjoint",
      BinaryExpr.ResolvedOpcode.InSet or BinaryExpr.ResolvedOpcode.NotInSet => "set_contains",
      BinaryExpr.ResolvedOpcode.Union => "set_union",
      BinaryExpr.ResolvedOpcode.Intersection => "set_intersection",
      BinaryExpr.ResolvedOpcode.SetDifference => "set_difference",
      BinaryExpr.ResolvedOpcode.MultiSetEq or BinaryExpr.ResolvedOpcode.MultiSetNeq => "multiset_equal",
      BinaryExpr.ResolvedOpcode.MultiSubset or BinaryExpr.ResolvedOpcode.MultiSuperset => "multiset_subset",
      BinaryExpr.ResolvedOpcode.ProperMultiSubset or BinaryExpr.ResolvedOpcode.ProperMultiSuperset => "multiset_proper_subset",
      BinaryExpr.ResolvedOpcode.MultiSetDisjoint => "multiset_disjoint",
      BinaryExpr.ResolvedOpcode.InMultiSet or BinaryExpr.ResolvedOpcode.NotInMultiSet => "multiset_contains",
      BinaryExpr.ResolvedOpcode.MultiSetUnion => "multiset_union",
      BinaryExpr.ResolvedOpcode.MultiSetIntersection => "multiset_intersection",
      BinaryExpr.ResolvedOpcode.MultiSetDifference => "multiset_difference",
      BinaryExpr.ResolvedOpcode.MapEq or BinaryExpr.ResolvedOpcode.MapNeq => "map_equal",
      BinaryExpr.ResolvedOpcode.InMap or BinaryExpr.ResolvedOpcode.NotInMap => "map_contains",
      BinaryExpr.ResolvedOpcode.MapMerge => "map_merge",
      BinaryExpr.ResolvedOpcode.MapSubtraction => "map_subtract",
      _ => null
    };
    if (helper == null) {
      return null;
    }
    var reverse = binary.ResolvedOp is BinaryExpr.ResolvedOpcode.Superset or
      BinaryExpr.ResolvedOpcode.ProperSuperset or BinaryExpr.ResolvedOpcode.MultiSuperset or
      BinaryExpr.ResolvedOpcode.ProperMultiSuperset or BinaryExpr.ResolvedOpcode.InSet or
      BinaryExpr.ResolvedOpcode.NotInSet or BinaryExpr.ResolvedOpcode.InMultiSet or
      BinaryExpr.ResolvedOpcode.NotInMultiSet or BinaryExpr.ResolvedOpcode.InMap or
      BinaryExpr.ResolvedOpcode.NotInMap;
    AstTerm result;
    if (reverse) {
      // Keep source operand order even when the helper takes collection before key.
      var first = Fresh();
      var second = Fresh();
      result = Ast.Block([Ast.Call("=", first, left), Ast.Call("=", second, right),
        CollectionCall(helper, second, first)]);
    } else {
      result = CollectionCall(helper, left, right);
    }
    return binary.ResolvedOp is BinaryExpr.ResolvedOpcode.SetNeq or BinaryExpr.ResolvedOpcode.MultiSetNeq or
      BinaryExpr.ResolvedOpcode.MapNeq or BinaryExpr.ResolvedOpcode.NotInSet or
      BinaryExpr.ResolvedOpcode.NotInMultiSet or BinaryExpr.ResolvedOpcode.NotInMap
      ? Ast.Call("not", result) : result;
  }

  private AstTerm? TryCollectionMember(MemberSelectExpr select) {
    if (RepresentationType(select.Obj.Type) is not MapType) {
      return null;
    }
    var helper = select.Member.Name switch {
      "Keys" => "map_keys",
      "Values" => "map_values",
      "Items" => "map_items",
      _ => null
    };
    return helper == null ? null : CollectionCall(helper, Expr(select.Obj));
  }
}
