module ValueBounds {
  datatype Color = Red | Green | Blue
  type Small = x: int | 0 <= x < 4 witness 0
  type Even = x: int | x % 2 == 0 witness 0
  ghost function Pattern<T>(value: T): T { value }

  function Distinct<T(==)>(xs: seq<T>): set<T> {
    set x | x in xs :: x
  }

  function IdentityMap<T(==)>(xs: seq<T>): map<T, T> {
    map x | x in xs :: x
  }

  function Range(lo: int, hi: int): seq<int> {
    var selected := set i | lo <= i < hi && i % 2 == 0 :: i % 3;
    var table := map i | lo <= i < hi :: i * 2;
    [|selected|, |table|,
     if forall i {:trigger Pattern(i)} | lo <= i < hi :: i + 1 > i then 1 else 0,
     if exists i | lo <= i < hi :: i % 2 == 0 then 1 else 0]
  }

  function Generic(): seq<int> {
    [|Distinct([4, 1, 4, 2, 1])|, |Distinct([false, true, false])|,
     |IdentityMap([4, 1, 4, 2, 1])|,
     |set x | x in [0, 0, 1, 1, 2, 3] && x < 3 :: x % 2|]
  }

  function Dependent(n: nat): seq<int> {
    var pairs := set x, y | 0 <= x < n && 0 <= y < x :: (x, y);
    var nested := set x {:trigger Pattern(x)} | 0 <= x < n :: set y {:trigger Pattern(y)} | 0 <= y < x :: y;
    var table := map x, y {:trigger Pattern(x), Pattern(y)} | 0 <= x < n && 0 <= y < x :: x := x * x;
    [|pairs|, |nested|, |table|]
  }

  function Shadow(x: int): seq<int> {
    var outer := x;
    var values := set x {:trigger Pattern(x)} | 0 <= x < 3 :: set x {:trigger Pattern(x)} | 0 <= x < 2 :: outer + x;
    [|values|, |set x {:trigger Pattern(x)} | x in {0, 1, 2} :: ((x: int) => x + outer)(7)|]
  }

  function Collisions(): seq<bool> {
    var table := map x | 0 <= x < 8 :: x % 2 := x % 2;
    var defaultKey := map x | x in [3, 3, 4] :: x + 1;
    [table == map[0 := 0, 1 := 1], defaultKey == map[3 := 4, 4 := 5],
     (set x | x in [1, 1, 2, 3] :: x % 2) == {0, 1}]
  }

  function Typed(): seq<int> {
    [|set b: bool {:trigger Pattern(b)} :: b|, |set c: Color {:trigger Pattern(c)} :: c|,
     |set i: Small {:trigger Pattern(i)} :: i|, |set i: Even {:trigger Pattern(i)} | -3 <= i < 4 :: i|,
     |set s: set<int> | s <= {1, 2, 3} :: s|,
     |set x {:trigger Pattern(x)} | x == 42 :: x|,
     |set i: nat {:trigger Pattern(i)} | i < 4 :: i|]
  }

  function Domains(): seq<bool> {
    var xs := [3, 1, 3, 2];
    var ss := {1, 2, 3};
    var mm := map[1 := 10, 2 := 20, 3 := 30];
    var ms := multiset{1, 1, 2, 3, 3};
    [(set x | x in xs :: x) == ss,
     (set x | x in ss :: x) == ss,
     (set x | x in mm :: x) == ss,
     (set x | x in ms :: x) == ss,
     (forall x | x in ms :: x > 0),
     (exists x | x in mm :: x == 2)]
  }

  function InfiniteResult(): seq<bool> {
    var xs := iset x {:trigger Pattern(x)} | 0 <= x < 3 :: x;
    var mm := imap x {:trigger Pattern(x)} | 0 <= x < 3 :: x + 1;
    [xs == iset{0, 1, 2}, mm == imap[0 := 1, 1 := 2, 2 := 3]]
  }

  function Characters(): seq<bool> {
    [(exists c: char {:trigger Pattern(c)} :: c == 'a'), (forall c: char {:trigger Pattern(c)} :: c != '\0'),
     (set c: char | c in ['a', 'b', 'a'] :: c) == {'a', 'b'}]
  }

  function All(lo: int, hi: int, pred: int -> bool): bool {
    forall i | lo <= i < hi :: pred(i)
  }

  function Any(lo: int, hi: int, pred: int -> bool): bool {
    exists i | lo <= i < hi :: pred(i)
  }

  function Filter(lo: int, hi: int, selected: int -> bool, term: int -> int): set<int> {
    set i | lo <= i < hi && selected(i) :: term(i)
  }

  function FilterMap(lo: int, hi: int, selected: int -> bool, term: int -> int): map<int, int> {
    map i | lo <= i < hi && selected(i) :: term(i)
  }

  function NestedAny(n: nat, pred: (int, int) -> bool): bool {
    exists x, y | 0 <= x < n && 0 <= y < x :: pred(x, y)
  }

  function Closures(n: nat): map<int, int -> int> {
    map i {:trigger Pattern(i)} | 0 <= i < n :: ((x: int) => i + x)
  }

  function DomainsNative(xs: seq<int>, ss: set<int>, mm: map<int, int>, ms: multiset<int>): seq<int> {
    [|set x | x in xs :: x|, |set x | x in ss :: x|,
     |set x | x in mm :: x|, |set x | x in ms :: x|]
  }

  function UniqueAny(xs: seq<int>, pred: int -> bool): bool {
    exists x | x in xs :: pred(x)
  }

  function EmptyRange(n: nat, selected: int -> bool): bool {
    forall x | 0 <= x < n && selected(x) :: false
  }
}
