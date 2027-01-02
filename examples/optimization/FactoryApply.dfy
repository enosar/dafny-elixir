module FactoryKernels {
  function Make(a: int, b: int): (int, int) -> int {
    (x: int, y: int) => a * 1000 + b * 100 + x * 10 + y
  }

  function WithBody(a: int, b: int, body: int -> int): (int, int) -> int {
    (x: int, y: int) => body(a * 1000 + b * 100 + x * 10 + y)
  }

  function Ignore(a: int, b: int, body: int -> int): (int, int) -> int {
    (x: int, y: int) => body(a + x)
  }

  function Ghost(a: int, ghost proofWitness: int, b: int): (int, int) -> int {
    (x: int, y: int) => a * 7 - b * 11 + x * 13 - y * 17
  }

  function Combine<T>(a: T, combine: (T, T) -> T): T -> T {
    (x: T) => combine(a, x)
  }

  function Shadow(x: int, y: int): int -> int {
    (y: int) => x * 100 + y
  }

  function Pass<T>(value: T): int -> T { (ignored: int) => value }

  function Nested(a: int): int -> (int -> int) {
    (x: int) => ((y: int) => a + x * 2 + y * 3)
  }

  function Compose(a: int -> int): (int -> int) -> (int -> int) {
    (b: int -> int) => ((x: int) => a(x) + b(x))
  }

  function Defer(xs: seq<int>, state: int): int -> (int -> int) {
    (offset: int) => ((x: int) => state + |xs| * 10 + offset + x)
  }

  function SequenceFactory(state: int): seq<int> -> int {
    (xs: seq<int>) => |xs| * 100 + state
  }

  function Mapped(xs: seq<int>, state: int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else
      [SequenceFactory(state + xs[0])(xs[1..])] + Mapped(xs[1..], state + 1) }

  function Folded(xs: seq<int>, state: int): int
    decreases |xs|
  { if |xs| == 0 then state else Folded(xs[1..], SequenceFactory(state + xs[0])(xs[1..])) }

  function CursorMap(xs: seq<int>, state: int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else [One(state + xs[0])(|xs|)] + CursorMap(xs[1..], state + 1) }

  function CursorFold(xs: seq<int>, state: int): int
    decreases |xs|
  { if |xs| == 0 then 0 else One(state + xs[0])(|xs|) + CursorFold(xs[1..], state) }

  function DeferredMap(xs: seq<int>, state: int): seq<int -> int>
    decreases |xs|
  { if |xs| == 0 then [] else [Defer(xs, state)(xs[0])] + DeferredMap(xs[1..], state + 1) }

  function ApplyAll(fs: seq<int -> int>, n: int): seq<int>
    decreases |fs|
  { if |fs| == 0 then [] else [fs[0](n)] + ApplyAll(fs[1..], n) }

  function One(a: int): int -> int { (x: int) => a + x }

  // These creator bodies are not literal lambdas: their callbacks run at creation.
  function Conditional(p: int -> bool, creator: int -> int): int -> int {
    if p(1) then One(creator(2)) else One(-creator(2))
  }

  function LetFactory(a: int, creator: int -> int): int -> int {
    var saved := creator(a);
    (x: int) => saved * 10 + x
  }

  // The recursive call has a valid, strictly decreasing source argument.
  function Recursive(n: nat): int -> int
    decreases n
  { (x: int) => if n == 0 then x else Recursive(n - 1)(x + 1) }
}

module FactoryClients {
  import K = FactoryKernels

  function Invoke(p: int -> int, q: int -> int, r: int -> int, s: int -> int): int {
    K.Make(p(1), q(2))(r(3), s(4))
  }

  function InvokeBody(p: int -> int, q: int -> int, r: int -> int, s: int -> int, body: int -> int): int {
    K.WithBody(p(1), q(2), body)(r(3), s(4))
  }

  function InvokeUnused(p: int -> int, q: int -> int, r: int -> int, s: int -> int, body: int -> int): int {
    K.Ignore(p(1), q(2), body)(r(3), s(4))
  }

  function InvokeUnknown(factory: (int, int) -> ((int, int) -> int), p: int -> int,
      q: int -> int, r: int -> int, s: int -> int): int {
    factory(p(1), q(2))(r(3), s(4))
  }

  function InvokeConditional(p: int -> bool, creator: int -> int, argument: int -> int): int {
    K.Conditional(p, creator)(argument(3))
  }

  function InvokeLet(creator: int -> int, argument: int -> int): int {
    K.LetFactory(1, creator)(argument(3))
  }

  function Escaped(a: int, b: int): (int, int) -> int { K.Make(a, b) }
  function EscapedFactory(): (int, int) -> ((int, int) -> int) { K.Make }
  function Deferred(n: int): int -> int { K.Nested(n)(n + 1) }
  function Pass(f: int -> int, n: int): int -> int { K.Pass(f)(n) }

  function Arithmetic(n: int): seq<int> {
    [K.Make(n, n + 1)(n + 2, n + 3), K.Ghost(n, 99, n + 1)(n + 2, n + 3),
     K.Nested(n)(n + 1)(n + 2), K.Compose((x: int) => n * 10 + x)((x: int) => n - x)(7)]
  }
  function LambdaDeferred(n: int): int -> int {
    K.Compose((x: int) => n * 10 + x)((x: int) => n - x)
  }


  function Shadow(x: int, y: int): int {
    var first := K.Shadow(x, y)(y + 1);
    var second := K.Shadow(y, x)(x - 1);
    first * 1000 + second
  }

  function Repeated(n: int): seq<int> {
    [K.Make(n, 1)(2, 3), K.Make(4, n)(5, 6), K.Make(7, 8)(n, 9), K.Make(-n, n)(n, -n)]
  }

  function GenericInt(a: int, b: int): int {
    K.Combine(a, (x: int, y: int) => x * 3 - y)(b)
  }

  function GenericBool(a: bool, b: bool): bool {
    K.Combine(a, (x: bool, y: bool) => if x then !y else y)(b)
  }

  // Dafny sequences are native tuples, including as generic capture/application values.
  function GenericTuple(a: seq<int>, b: seq<int>): seq<int> {
    K.Combine(a, (xs: seq<int>, ys: seq<int>) => xs + ys)(b)
  }

  function Unknown(n: int): int {
    var factory := K.Make;
    factory(n, n + 1)(n + 2, n + 3)
  }

  function Adjacent(n: int): seq<int> {
    [K.Conditional((x: int) => n >= x, (x: int) => n + x)(n + 3),
     K.LetFactory(n, (x: int) => x * 2)(n + 1)]
  }

  function Mapped(xs: seq<int>, state: int): seq<int> { K.Mapped(xs, state) }
  function Folded(xs: seq<int>, state: int): int { K.Folded(xs, state) }
  function CursorMap(xs: seq<int>, state: int): seq<int> { K.CursorMap(xs, state) }
  function CursorFold(xs: seq<int>, state: int): int { K.CursorFold(xs, state) }
  function DeferredValues(xs: seq<int>, state: int, n: int): seq<int> {
    K.ApplyAll(K.DeferredMap(xs, state), n)
  }
  function RecursiveValue(n: nat): int {
    var initial: int := n;
    K.Recursive(n)(-initial * 3)
  }
}
