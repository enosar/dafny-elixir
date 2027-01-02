module FilterKernels {
  function Select<T>(xs: seq<T>, p: T -> bool): seq<T>
    ensures |Select(xs, p)| <= |xs|
    decreases |xs|
  { if |xs| == 0 then [] else if p(xs[0]) then [xs[0]] + Select(xs[1..], p) else Select(xs[1..], p) }

  function Choose<T, U>(p: T -> bool, xs: seq<T>, f: T -> U): seq<U>
    ensures |Choose(p, xs, f)| <= |xs|
    decreases |xs|
  { if |xs| == 0 then [] else if p(xs[0]) then [f(xs[0])] + Choose(p, xs[1..], f) else Choose(p, xs[1..], f) }

  function Inverted<T, U>(p: T -> bool, f: T -> U, xs: seq<T>): seq<U>
    ensures |Inverted(p, f, xs)| <= |xs|
    decreases |xs|
  { if 0 == |xs| then [] else if p(xs[0]) then Inverted(p, f, xs[1..|xs|]) else [f(xs[0])] + Inverted(p, f, xs[1..|xs|]) }

  function GhostChoose<T, U>(xs: seq<T>, ghost proofWitness: int, p: T -> bool, f: T -> U): seq<U>
    ensures |GhostChoose(xs, proofWitness, p, f)| <= |xs|
    decreases |xs|
  { if |xs| == 0 then [] else if p(xs[0]) then [f(xs[0])] + GhostChoose(xs[1..], proofWitness + 1, p, f) else GhostChoose(xs[1..], proofWitness - 1, p, f) }

  function HeadLength(xs: seq<int>, p: int -> bool, f: int -> int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else if p(xs[0] + |xs|) then [f(xs[0]) + f(|xs|)] + HeadLength(xs[1..], p, f) else HeadLength(xs[1..], p, f) }

  function Closures(xs: seq<int>, p: (int -> int) -> bool, f: int -> int): seq<int -> int>
    decreases |xs|
  { if |xs| == 0 then [] else if p((n: int) => xs[0] + |xs| + n) then [(n: int) => f(xs[0] + |xs| * 10 + n)] + Closures(xs[1..], p, f) else Closures(xs[1..], p, f) }

  function Strict(xs: seq<int>, needle: int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else if xs[0] == needle then [xs[0]] + Strict(xs[1..], needle) else Strict(xs[1..], needle) }

  // A normal map must keep its existing optimization and source ABI.
  function Map<T, U>(xs: seq<T>, f: T -> U): seq<U>
    ensures |Map(xs, f)| == |xs|
    decreases |xs|
  { if |xs| == 0 then [] else [f(xs[0])] + Map(xs[1..], f) }

  // Adjacent shapes exercise fallbacks as well as an advancing-state filter.
  function WholePredicate(xs: seq<int>, p: seq<int> -> bool, f: int -> int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else if p(xs) then [f(xs[0])] + WholePredicate(xs[1..], p, f) else WholePredicate(xs[1..], p, f) }

  function WholeHead(xs: seq<int>, p: int -> bool, f: seq<int> -> int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else if p(xs[0]) then [f(xs)] + WholeHead(xs[1..], p, f) else WholeHead(xs[1..], p, f) }

  function WholeClosure(xs: seq<int>, p: int -> bool): seq<int -> seq<int>>
    decreases |xs|
  { if |xs| == 0 then [] else if p(xs[0]) then [(n: int) => xs] + WholeClosure(xs[1..], p) else WholeClosure(xs[1..], p) }

  function Changed(xs: seq<int>, offset: int, p: int -> bool, f: int -> int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else if p(xs[0] + offset) then [f(xs[0] + offset)] + Changed(xs[1..], offset + 1, p, f) else Changed(xs[1..], offset + 1, p, f) }

  function MultiHead(xs: seq<int>, p: int -> bool, f: int -> int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else if p(xs[0]) then [f(xs[0]), f(-xs[0])] + MultiHead(xs[1..], p, f) else MultiHead(xs[1..], p, f) }

  function Reverse(xs: seq<int>, p: int -> bool, f: int -> int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else if p(xs[0]) then Reverse(xs[1..], p, f) + [f(xs[0])] else Reverse(xs[1..], p, f) }

  function OtherIndex(xs: seq<int>, p: int -> bool, f: int -> int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else if p(if |xs| == 1 then xs[0] else xs[1]) then [f(xs[0])] + OtherIndex(xs[1..], p, f) else OtherIndex(xs[1..], p, f) }

  function AlternateGuard(xs: seq<int>, p: int -> bool, f: int -> int): seq<int>
    decreases |xs|
  { if |xs| > 0 then (if p(xs[0]) then [f(xs[0])] + AlternateGuard(xs[1..], p, f) else AlternateGuard(xs[1..], p, f)) else [] }

  function SkipTwo(xs: seq<int>, p: int -> bool, f: int -> int): seq<int>
    decreases |xs|
  { if |xs| < 2 then [] else if p(xs[0]) then [f(xs[0])] + SkipTwo(xs[2..], p, f) else SkipTwo(xs[2..], p, f) }

  function UnequalTails(xs: seq<int>, p: int -> bool, f: int -> int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else if p(xs[0]) then [f(xs[0])] + UnequalTails(xs[1..], p, f) else UnequalTails(xs[(if |xs| == 1 then 1 else 2)..], p, f) }
}

module FilterClients {
  import K = FilterKernels

  function Numbers(xs: seq<int>, threshold: int): seq<int> {
    K.Select(xs, (x: int) => x >= threshold)
  }
  function Mapped(xs: seq<int>, threshold: int): seq<int> {
    K.Choose((x: int) => x >= threshold, xs, (x: int) => x * 3 - 2)
  }
  function Inverted(xs: seq<int>, threshold: int): seq<int> {
    K.Inverted((x: int) => x < threshold, (x: int) => x * 3 - 2, xs)
  }
  function GhostMapped(xs: seq<int>, threshold: int): seq<int> {
    K.GhostChoose(xs, 19, (x: int) => x >= threshold, (x: int) => x * 3 - 2)
  }
  function Booleans(xs: seq<bool>): seq<bool> {
    K.Choose((x: bool) => x, xs, (x: bool) => !x)
  }
  function Nested(xs: seq<seq<int>>): seq<seq<int>> {
    K.Choose((ys: seq<int>) => |ys| > 0, xs, (ys: seq<int>) => K.Select(ys, (x: int) => x >= 0))
  }
  function Lengths(xs: seq<int>): seq<int> {
    K.HeadLength(xs, (n: int) => n >= 4, (n: int) => n * 2)
  }
  function Captures(xs: seq<int>, y: int): seq<int> {
    K.Map(K.Closures(xs, (f: int -> int) => f(0) >= 4, (n: int) => n * 2), (f: int -> int) => f(y))
  }
  function Adjacent(xs: seq<int>): seq<seq<int>> {
    [K.WholePredicate(xs, (ys: seq<int>) => |ys| % 2 == 1, (x: int) => x * 3),
     K.WholeHead(xs, (x: int) => x >= 0, (ys: seq<int>) => |ys|),
     K.Changed(xs, -2, (x: int) => x >= 0, (x: int) => x * 3),
     K.MultiHead(xs, (x: int) => x >= 0, (x: int) => x * 3),
     K.Reverse(xs, (x: int) => x >= 0, (x: int) => x * 3),
     K.OtherIndex(xs, (x: int) => x >= 0, (x: int) => x * 3),
     K.AlternateGuard(xs, (x: int) => x >= 0, (x: int) => x * 3),
     K.SkipTwo(xs, (x: int) => x >= 0, (x: int) => x * 3),
     K.UnequalTails(xs, (x: int) => x >= 0, (x: int) => x * 3)]
  }
}
