module ValueCollections {
  datatype Key<T> = Key(value: T)

  function GenericSet<T(==)>(x: T): bool { x in {x} }
  function GenericMap<K(==), V>(key: K, value: V): V { map[key := value][key] }

  function Sets(a: int, b: int, c: int): seq<bool> {
    var s := {a, b, a};
    var t := {b, c};
    [a in s, c !in s, s == {b, a}, s != t,
     s <= t, s < t, s >= t, s > t, s !! t,
     s + t == {a, b, c}, s * t == t * s,
     s - t == {a} - {b, c}, {} <= s, {} < s,
     ({s, t} == {t, s}), [s, t] == [s, t]]
  }

  function SetSizes(a: int, b: int, c: int): seq<int> {
    var s := {a, b, a};
    var t := {b, c};
    var empty: set<int> := {};
    [|s|, |t|, |s + t|, |s * t|, |s - t|, |empty|]
  }

  function Multis(a: int, b: int, c: int, n: nat): seq<int> {
    var s := multiset{a, b, a};
    var t := multiset{b, c};
    var empty: multiset<int> := multiset{};
    var emptySeq: seq<int> := [];
    var emptySet: set<int> := {};
    var u := s[c := n];
    [|s|, |t|, s[a], s[c], (s + t)[a], (s * t)[a],
     (s - t)[a], |s - t|, u[c], |u|, |u[c := 0]|,
     multiset([a, b, a])[a], multiset({a, b})[a],
     |empty|, |multiset(emptySeq)|, |multiset(emptySet)|]
  }

  function MultiRelations(a: int, b: int, c: int): seq<bool> {
    var s := multiset{a, b, a};
    var t := multiset{b, c};
    [a in s, c !in s, s == multiset{b, a, a}, s != t,
     s <= t, s < t, s >= t, s > t, s !! t,
     (s - s) == multiset{}, s[a := 0][a] == 0,
     s[a := 0] == s - multiset{a, a, a},
     multiset([a, b, a]) == s]
  }

  function Maps(a: int, b: int): seq<int> {
    var m := map[a := 10, b := 20, a := 30];
    var u := m[a := 99];
    var merged := m + map[b := 77];
    var empty: map<int, int> := map[];
    [m[a], u[a], m[a], merged[b], |m|, |u|,
     |m.Keys|, |m.Values|, |m.Items|, |m - {a}|, |empty|]
  }
  function MapRelations(a: int, b: int): seq<bool> {
    var m := map[a := 10, b := 20, a := 30];
    [a in m, b in m.Keys, a + b !in m,
     m == map[b := 20, a := 30], m != map[],
     (a, 30) in m.Items, 30 in m.Values,
     m - {a, b} == map[],
     m + map[a := 99] == m[a := 99],
     (map[a := 99] + m)[a] == 30]
  }

  function Nested(x: int): seq<bool> {
    var s := {[x], [x, x], []};
    var tuples := map[(x, [x]) := {x}];
    var adts := map[Key([x]) := multiset{x, x}];
    [GenericSet([x]), GenericSet((x, [x])), GenericSet(Key([x])),
     GenericMap((x, [x]), x) == x, [x] in s,
     tuples[(x, [x])] == {x}, adts[Key([x])][x] == 2,
     (Key([x]), multiset{x, x}) in adts.Items,
     {map[x := {x}]} == {map[x := {x}]},
     multiset{map[x := {x}]}[map[x := {x}]] == 1]
  }

  function FiniteInfinite(a: int, b: int): seq<bool> {
    var s := iset{a, b};
    var m := imap[a := 7, b := 8];
    [a in s, a in s + iset{b}, s * iset{a} == iset{a},
     s - iset{a, b} == iset{}, iset{} < s,
     a in m, m[a := 9][a] == 9, a in m.Keys,
     (a, m[a]) in m.Items, m[a] in m.Values,
     m - {a, b} == imap[], (m + imap[a := 9])[a] == 9]
  }

  function FunctionMaps(x: int): seq<int> {
    var f: int -> int := y => y + x;
    var g: int -> int := y => y * 2;
    var m := map[0 := f, 1 := g, 0 := f];
    var u := m[0 := g];
    [m[0](7), u[0](7), m[0](7), GenericMap(0, f)(7),
     (m + map[0 := g])[0](7), |m|, |m.Keys|]
  }

  function CallStored(f: int -> int, x: int): int { map[0 := f][0](x) }

  function Lookup(m: map<int, int>, k: int): int
    requires k in m
  { m[k] }

  function UpdateMap(m: map<int, int>, k: int, v: int): map<int, int> { m[k := v] }
  function Count(m: multiset<int>, k: int): int { m[k] }
  function UpdateMulti(m: multiset<int>, k: int, n: nat): multiset<int> { m[k := n] }

  function RealKeys(): seq<bool> {
    var half := 1.0 / 2.0;
    [half in {0.5}, [half] in {[0.5]},
     Key(half) in {Key(0.5)}, (half, [half]) in {(0.5, [0.5])},
     map[[half] := 7][[0.5]] == 7,
     multiset{half, 0.5}[0.5] == 2]
  }

  function OperandOrder(f: int -> int): bool { f(1) in {f(2)} }
  function DisplayOrder(f: int -> int): map<int, int> {
    map[f(1) := f(2), f(1) := f(3)]
  }
}
