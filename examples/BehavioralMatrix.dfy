// Executable contracts and boundary-oriented examples for the supported subset.
// Native correspondence is tested finitely; it is not a compiler-correctness proof.
module Qualification {
  module Inner {
    function Offset(x: int): int { x + 17 }
  }
}

module Matrix {
  import Qualification

  datatype Tree<T> = Leaf(value: T) | Branch(left: Tree<T>, right: Tree<T>)
  datatype Box<T> = Box(item: T)
  datatype Evidence = Evidence(value: int, ghost proofToken: int)

  function Absolute(x: int): int
    ensures Absolute(x) >= 0
    ensures Absolute(x) == x || Absolute(x) == -x
  { if x < 0 then -x else x }

  function Maximum(x: int, y: int): int
    ensures Maximum(x, y) >= x && Maximum(x, y) >= y
    ensures Maximum(x, y) == x || Maximum(x, y) == y
  { if x >= y then x else y }

  function Arithmetic(a: int, b: int): seq<int>
    requires b != 0
  { [a + b, a - b, a * b, a / b, a % b, -a] }

  function Compare(a: int, b: int): seq<bool>
  { [a == b, a != b, a < b, a <= b, a > b, a >= b] }

  function Logic(a: bool, b: bool): seq<bool>
  { [a && b, a || b, a ==> b, a <== b, a <==> b, !a] }

  function Lazy(n: int): seq<bool>
  { [n == 0 || 10 / n > 0,
     n != 0 && 10 / n > 0,
     n != 0 ==> 10 / n > 0,
     10 / n > 0 <== n != 0,
     if n == 0 then true else 10 / n > 0] }

  function Shadow(x: int, x_: int, when: int, end: int): int {
    var x := x + x_;
    (var x := x * 2; x + when) + x + end
  }

  function Qualified(x: int): int { Qualification.Inner.Offset(x) }

  function Sum(n: nat): nat
    decreases n
  { if n == 0 then 0 else n + Sum(n - 1) }

  function Echo<T>(x: T): T { x }
  function BoxInt(x: int): Box<int> { Box(Echo(x)) }
  function BoxBool(x: bool): Box<bool> { Box(Echo(x)) }
  function Unbox<T>(b: Box<T>): T { b.item }
  function EvidenceOf(x: int): Evidence { Evidence(x, x + 1) }

  function Mirror<T>(t: Tree<T>): Tree<T>
    decreases t
  {
    match t
    case Leaf(x) => Leaf(x)
    case Branch(left, right) => Branch(Mirror(right), Mirror(left))
  }

  function TreeEqual<T(==)>(a: Tree<T>, b: Tree<T>): bool { a == b }
  function SeqEqual<T(==)>(a: seq<T>, b: seq<T>): bool { a == b }
  function Length<T>(xs: seq<T>): nat { |xs| }
  function Index<T>(xs: seq<T>, i: int): T
    requires 0 <= i < |xs|
  { xs[i] }
  function Slice<T>(xs: seq<T>, lo: int, hi: int): seq<T>
    requires 0 <= lo <= hi <= |xs|
  { xs[lo..hi] }
  function Prefix<T>(xs: seq<T>, hi: int): seq<T>
    requires 0 <= hi <= |xs|
  { xs[..hi] }
  function Suffix<T>(xs: seq<T>, lo: int): seq<T>
    requires 0 <= lo <= |xs|
  { xs[lo..] }
  function Concat<T>(xs: seq<T>, ys: seq<T>): seq<T> { xs + ys }
  function Update<T>(xs: seq<T>, i: int, value: T): seq<T>
    requires 0 <= i < |xs|
  { xs[i := value] }
  function Contains<T(==)>(xs: seq<T>, value: T): bool { value in xs }
  function NotContains<T(==)>(xs: seq<T>, value: T): bool { value !in xs }
}

function DefaultIdentity(x: int): int { x }
