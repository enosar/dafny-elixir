include "Library.dfy"

module Advanced {
  import A = AdvancedLibrary

  datatype Holder<!T> = Holder(run: T -> T)

  function Apply<T, U>(f: T -> U, x: T): U { f(x) }
  function Identity<T>(x: T): T { x }
  function Generic(n: int): seq<bool> {
    [Apply((b: bool) => !b, true), Apply((x: int) => x >= 0, n)]
  }
  function Increment(x: int): int { x + 1 }
  function Make(n: int): int -> int { (x: int) => x + n }
  function Nested(n: int): int -> (int -> int) {
    (x: int) => ((y: int) => n + x * 2 + y * 3)
  }
  function Shadow(x: int): int {
    var outer := x;
    var f := (x: int) => ((y: int) => outer + x * 2 + y);
    f(7)(9)
  }
  function Even(n: nat): bool
    decreases n
  { if n == 0 then true else Odd(n - 1) }
  function Odd(n: nat): bool
    decreases n
  { if n == 0 then false else Even(n - 1) }
  function Sum(n: nat): nat
    decreases n
  { if n == 0 then 0 else n + Sum(n - 1) }
  function Tick'(x: int): int { x + 29 }
  function Tick_(x: int): int { x + 31 }
  function Observe(n: int): seq<int> {
    var h := Holder(Make(n));
    var fs: seq<int -> int> := [Make(n), Increment];
    [Apply(Increment, n), Apply((x: int) => x * 2, n),
     Identity(n), h.run(5), fs[0](8), fs[1](8),
     Nested(n)(4)(5), Shadow(n), A.Offset(n), A.Nested.Scale(n),
     Tick'(n), Tick_(n)]
  }
  function Recursion(n: nat): seq<int> {
    [Sum(n), if Even(n) then 1 else 0, if Odd(n) then 1 else 0]
  }
}
