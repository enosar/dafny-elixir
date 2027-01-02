module NamedTypes {
  type Alias = int
  type IdentityAlias<T> = T
  type NestedAlias = IdentityAlias<IdentityAlias<Alias>>
  type Sequence<T> = seq<T>
  type NonEmpty<T> = xs: Sequence<T> | 0 < |xs| witness *
  type NonNegative = x: Alias | 0 <= x witness 0
  type Positive = x: NonNegative | 0 < x witness 1
  type GhostPositive = x: int | 0 < x ghost witness 1
  type Empty = x: int | false witness *
  type DefaultZero = x: int | x == 0
  type Pair<T> = (T, Sequence<T>)
  type NonEmptyPair<T> = p: Pair<T> | 0 < |p.1| witness *
  type Transform = int -> int
  type AliasTransform = Transform
  type RestrictedTransform = f: AliasTransform | true witness (x: int) => x

  newtype {:nativeType false} IntegerBase = int
  newtype {:nativeType false} IntegerChain = IntegerBase
  newtype RealBase = real
  newtype RealChain = RealBase
  newtype {:nativeType "byte"} Byte = x: int | 0 <= x < 256 witness 0
  newtype {:nativeType "sbyte"} Signed = x: int | -128 <= x < 128 witness 0
  newtype {:nativeType "ushort"} UShort = x: int | 0 <= x < 65536 witness 0
  newtype {:nativeType "short"} Short = x: int | -32768 <= x < 32768 witness 0
  newtype {:nativeType "uint"} UInt = x: int | 0 <= x < 4294967296 witness 0
  newtype {:nativeType "int"} Int32 = x: int | -2147483648 <= x < 2147483648 witness 0
  newtype {:nativeType "ulong"} ULong = x: int | 0 <= x < 18446744073709551616 witness 0
  newtype {:nativeType "long"} Long = x: int | -9223372036854775808 <= x < 9223372036854775808 witness 0
  newtype {:nativeType} Auto = x: int | 0 <= x < 32 witness 0
  newtype {:nativeType true} Requested = x: int | 0 <= x < 32 witness 0
  newtype {:nativeType "byte", "ushort"} Choice = x: int | 0 <= x < 32 witness 0

  function AliasValue(n: NestedAlias): Alias { n + 3 }
  function Generic<T>(xs: NonEmpty<T>): T { xs[0] }
  function PairValue(p: NonEmptyPair<int>): int { p.0 + p.1[0] }
  function ApplyAlias(f: RestrictedTransform, n: int): int { f(n) }
  function MakeAlias(n: int): RestrictedTransform { (x: int) => x + n }
  function PositiveValue(n: Positive): int { n }
  function WitnessKinds(a: GhostPositive, z: DefaultZero): int { a + z }

  function Casts(n: int): seq<int> {
    var a := n as IntegerBase;
    var b := a as IntegerChain;
    var r := (b as int) as RealBase;
    var s := r as RealChain;
    [b as int, s as int, ((s as real) + 0.75).Floor]
  }
  function IntegralReal(r: RealChain): int
    requires r as real == ((r as real).Floor as real)
  { r as int }
  function EchoReal(r: RealChain): RealChain { r }
  function Native(n: int): seq<int>
    requires -128 <= n < 128
  {
    var u := (n + 128) as Byte;
    var s := n as Signed;
    [u as int, s as int, ((u as int) as UShort) as int,
     ((s as int) as Short) as int, ((u as int) as UInt) as int,
     ((s as int) as Int32) as int, ((u as int) as ULong) as int,
     ((s as int) as Long) as int]
  }
  function NativePreferences(): seq<int> {
    [(31 as Auto) as int, (30 as Requested) as int, (29 as Choice) as int]
  }
  function NativeExtremes(): seq<int> {
    [(255 as Byte) as int, (-128 as Signed) as int, (65535 as UShort) as int,
     (-32768 as Short) as int, (4294967295 as UInt) as int,
     (-2147483648 as Int32) as int, (18446744073709551615 as ULong) as int,
     (-9223372036854775808 as Long) as int]
  }

  function Unit(): () { () }
  function Tuple(n: int): (int, bool, ()) { (n, n >= 0, ()) }
  function BigTuple(n: int): (int, int, int, int, int, int, int, int, int) {
    (n, n+1, n+2, n+3, n+4, n+5, n+6, n+7, n+8)
  }
  function GhostTuple(n: int): (int, ghost int, bool, ghost object?) {
    (n, ghost n + 1, n >= 0, ghost null)
  }
  function GhostUnit(n: int): (ghost int, ghost bool) { (ghost n, ghost true) }
  function AcceptPair(p: Pair<int>): int
    requires |p.1| > 0
  { p.0 + p.1[0] }
  function UpdateTuple(n: int): (int, bool, ()) { Tuple(n).(0 := n + 3, 1 := true) }
  function UpdateGhostTuple(n: int): (int, ghost int, bool, ghost object?) {
    GhostTuple(n).(0 := n + 5, 2 := true)
  }
}

module NamedTypeClients {
  import A = NamedTypes

  function Aliases(n: int): seq<int> {
    var positive: A.Positive := (if n < 0 then -n else n) + 1;
    var xs: A.NonEmpty<int> := [n, n+1];
    var p: A.NonEmptyPair<int> := (n, [n+2]);
    [A.AliasValue(n), A.Generic(xs), A.PairValue(p), A.PositiveValue(positive),
     A.WitnessKinds(1, 0), A.ApplyAlias(A.MakeAlias(n), 7)]
  }
  function Nested(n: int): seq<int> {
    var xs: A.NonEmpty<A.NonEmpty<int>> := [[n, n+1]];
    var value: A.IdentityAlias<A.IdentityAlias<int>> := A.Generic(A.Generic(xs));
    [value, A.AcceptPair((n, [n+2]))]
  }
  function Tuples(n: int): seq<int> {
    var (a, b, c) := A.Tuple(n);
    var (d, e, f) := A.UpdateTuple(n);
    var ghosted := A.UpdateGhostTuple(n);
    var wide := A.BigTuple(n).(8 := n + 20);
    [a, if b then 1 else 0, if c == A.Unit() then 1 else 0,
     d, if e then 1 else 0, if f == () then 1 else 0,
     ghosted.0, if ghosted.2 then 1 else 0, wide.0, wide.8]
  }
  function GhostDestructure(n: int): seq<int> {
    var (value, proof, flag, objectProof) := A.GhostTuple(n);
    assert proof == n + 1;
    assert objectProof == null;
    var unit := A.GhostUnit(n);
    [value, if flag then 1 else 0, A.Tuple(n).0]
  }
  function Numeric(n: int): seq<int> { A.Casts(n) }
  function Native(n: int): seq<int>
    requires -128 <= n < 128
  { A.Native(n) }
  function NativePreferences(): seq<int> { A.NativePreferences() }
  function NativeExtremes(): seq<int> { A.NativeExtremes() }
}
