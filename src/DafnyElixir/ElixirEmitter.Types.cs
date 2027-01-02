using Microsoft.Dafny;
using DafnyType = Microsoft.Dafny.Type;

namespace DafnyElixir;

internal sealed partial class ElixirEmitter {
  // Native storage widths do not change the mathematical representation on the BEAM.
  // Dafny resolves the attribute and proves the range/constraint obligations before emission.
  internal static readonly IReadOnlySet<string> ValueNativeTypes = new HashSet<string>(StringComparer.Ordinal) {
    "byte", "sbyte", "ushort", "short", "uint", "int", "number", "ulong", "long",
    "udoublelong", "doublelong"
  };

  private static DafnyType RepresentationType(DafnyType type) {
    type = type.Normalize();
    if (type is not UserDefinedType { ResolvedClass: TypeSynonymDecl or NewtypeDecl } ||
        type is ArrowType || type is UserDefinedType { ResolvedClass: NonNullTypeDecl }) {
      return type;
    }
    return RepresentationType(type, new HashSet<TopLevelDecl>(ReferenceEqualityComparer.Instance));
  }

  private static DafnyType RepresentationType(DafnyType type, HashSet<TopLevelDecl> expanding) {
    type = type.Normalize();
    // ArrowType derives from UserDefinedType. Do not erase its class or reconstruct it as a UDT.
    if (type is ArrowType || type is not UserDefinedType user || user.ResolvedClass is NonNullTypeDecl) {
      return type;
    }
    DafnyType rhs;
    switch (user.ResolvedClass) {
      case TypeSynonymDecl synonym:
        rhs = synonym.Rhs;
        break;
      case NewtypeDecl newtype:
        rhs = newtype.BaseType;
        break;
      default:
        return type;
    }
    if (!expanding.Add(user.ResolvedClass)) {
      throw Fail(user.ResolvedClass, "cyclic value type aliases or newtypes");
    }
    // Expand the declared head before substituting arguments. A<T> = T instantiated as
    // A<A<int>> is finite, whereas A<T> = B<T>; B<T> = A<T> is a declaration cycle.
    rhs = RepresentationType(rhs, expanding);
    expanding.Remove(user.ResolvedClass);
    if (user.TypeArgs.Count != 0) {
      rhs = rhs.Subst(TypeParameter.SubstitutionMap(user.ResolvedClass.TypeArgs, user.TypeArgs));
    }
    return RepresentationType(rhs, expanding);
  }

  private bool TryValueDeclaration(TopLevelDecl declaration) {
    switch (declaration) {
      case NonNullTypeDecl:
        return false; // Heap types are not value aliases, even though the AST models them as subsets.
      case TypeSynonymDecl synonym:
        CheckAttributes(synonym, synonym.Attributes);
        CheckValueTypeParameters(synonym);
        CheckType(synonym.Rhs, synonym);
        // Constraints and all witness kinds remain in Dafny's verified source. No witness
        // evaluation/default initializer is emitted: arrays and method locals are excluded.
        return true;
      case NewtypeDecl newtype:
        CheckAttributes(newtype, newtype.Attributes, allowNativeType: true);
        CheckValueTypeParameters(newtype);
        if (newtype.Traits.Count != 0 || newtype.InheritedMembers.Count != 0) {
          throw Fail(newtype, "newtype inheritance");
        }
        CheckNativeType(newtype);
        CheckType(newtype.BaseType, newtype);
        foreach (var member in newtype.Members) {
          ValidateMember(member); // Checks attributes and rejects every unsupported runtime member.
        }
        return true;
      default:
        return false;
    }
  }

  private static void CheckValueTypeParameters(TopLevelDecl declaration) {
    foreach (var parameter in declaration.TypeArgs) {
      CheckAttributes(parameter, parameter.Attributes);
      if (parameter.TypeBounds.Count != 0) {
        throw Fail(parameter, "value type parameters with trait bounds");
      }
    }
  }

  private static void CheckNativeType(NewtypeDecl declaration) {
    Attributes? requested = null;
    for (var attribute = declaration.Attributes; attribute != null; attribute = attribute.Prev) {
      if (attribute.Name != "nativeType") {
        continue;
      }
      if (requested != null) {
        throw Fail(declaration, "multiple nativeType attributes on one newtype");
      }
      requested = attribute;
    }
    if (declaration.NativeType != null && !ValueNativeTypes.Contains(declaration.NativeType.Name)) {
      throw Fail(declaration, "unsupported nativeType " + declaration.NativeType.Name);
    }
    if (requested == null) {
      return;
    }
    if (requested.Args.Count == 1 && requested.Args[0] is LiteralExpr { Value: bool enabled }) {
      if (enabled != (declaration.NativeType != null)) {
        throw Fail(declaration, "unresolved nativeType preference");
      }
      return;
    }
    foreach (var argument in requested.Args) {
      if (argument is not LiteralExpr { Value: string name } || !ValueNativeTypes.Contains(name)) {
        throw Fail(declaration, "nativeType requires no arguments, one boolean, or supported native type names");
      }
    }
    if (declaration.NativeType == null) {
      throw Fail(declaration, "unresolved nativeType preference");
    }
  }

  private bool CheckTupleType(DafnyType type, INode node) {
    if (type is not UserDefinedType { ResolvedClass: TupleTypeDecl tuple } user) {
      return false;
    }
    if (tuple.EnclosingModuleDefinition != program.SystemModuleManager.SystemModule ||
        user.TypeArgs.Count != tuple.ArgumentGhostness.Count) {
      throw Fail(node, "unresolved system tuple type");
    }
    CheckAttributes(tuple, tuple.Attributes);
    if (tuple.Traits.Count != 0 || tuple.InheritedMembers.Count != 0) {
      throw Fail(tuple, "tuple inheritance");
    }
    foreach (var constructor in tuple.Ctors) {
      CheckAttributes(constructor, constructor.Attributes);
      if (constructor.IsGhost) {
        throw Fail(constructor, "ghost tuple constructors");
      }
      foreach (var field in constructor.Formals) {
        CheckAttributes(field, field.Attributes);
      }
    }
    foreach (var member in tuple.Members) {
      CheckAttributes(member, member.Attributes);
      if (member is not DatatypeDestructor and not DatatypeDiscriminator && !member.IsGhost) {
        throw Fail(member, "runtime tuple members other than discriminators and destructors");
      }
    }
    // Ghost tuple components can have proof-only types and must not enter runtime type checking.
    for (var i = 0; i < user.TypeArgs.Count; i++) {
      if (!tuple.ArgumentGhostness[i]) {
        CheckType(user.TypeArgs[i], node);
      }
    }
    datatypes.Add(tuple);
    return true;
  }

  private static bool IsTupleDatatype(IndDatatypeDecl datatype) => datatype is TupleTypeDecl;
}
