include "SequenceLibrary.dfy"

module SequenceKernels {
  import L = SequenceLibrary

  // Structural maps: source contracts apply equally to the indexed implementation.
  function Map<T, U>(xs: seq<T>, f: T -> U): seq<U>
    ensures |Map(xs, f)| == |xs|
    ensures forall i :: 0 <= i < |xs| ==> Map(xs, f)[i] == f(xs[i])
    decreases |xs|
  {
    if |xs| == 0 then [] else [f(xs[0])] + Map(xs[1..], f)
  }

  function MapLater<T, U>(f: T -> U, xs: seq<T>): seq<U>
    ensures |MapLater(f, xs)| == |xs|
    decreases |xs|
  {
    if |xs| == 0 then [] else [f(xs[0])] + MapLater(f, xs[1..])
  }

  function MapLast(offset: int, f: int -> int, xs: seq<int>): seq<int>
    ensures |MapLast(offset, f, xs)| == |xs|
    decreases |xs|
  {
    if |xs| == 0 then [] else [f(xs[0]) + offset] + MapLast(offset, f, xs[1..])
  }

  function GhostMap<T, U>(xs: seq<T>, ghost proofWitness: int, f: T -> U): seq<U>
    ensures |GhostMap(xs, proofWitness, f)| == |xs|
    decreases |xs|
  {
    if |xs| == 0 then [] else [f(xs[0])] + GhostMap(xs[1..], proofWitness, f)
  }

  function Commuted(xs: seq<int>): seq<int>
    ensures |Commuted(xs)| == |xs|
    decreases |xs|
  {
    if 0 == |xs| then [] else [xs[0] * 2] + Commuted(xs[1..|xs|])
  }

  function HeadLength(xs: seq<int>, element: int -> int, remaining: int -> int): seq<int>
    ensures |HeadLength(xs, element, remaining)| == |xs|
    decreases |xs|
  {
    if |xs| == 0 then []
    else [element(xs[0]) + remaining(|xs|)] + HeadLength(xs[1..], element, remaining)
  }

  function Closures(xs: seq<int>): seq<int -> int>
    ensures |Closures(xs)| == |xs|
    decreases |xs|
  {
    if |xs| == 0 then []
    else [(y: int) => xs[0] + |xs| * 10 + y] + Closures(xs[1..])
  }

  function NestedClosures(xs: seq<int>): seq<int -> (int -> int)>
    ensures |NestedClosures(xs)| == |xs|
    decreases |xs|
  {
    if |xs| == 0 then []
    else ([(x: int) => ((y: int) => xs[0] + |xs| * 10 + x * 100 + y)]
      + NestedClosures(xs[1..]))
  }

  function Deferred(xs: seq<int>, f: int -> int): seq<int -> int>
    ensures |Deferred(xs, f)| == |xs|
    decreases |xs|
  {
    if |xs| == 0 then []
    else [(y: int) => f(xs[0] + |xs| + y)] + Deferred(xs[1..], f)
  }

  function ImmediateClosure(xs: seq<int>, f: int -> int): seq<int>
    ensures |ImmediateClosure(xs, f)| == |xs|
    decreases |xs|
  {
    if |xs| == 0 then []
    else [((n: int) => f(xs[0] + n))(|xs|)] + ImmediateClosure(xs[1..], f)
  }

  function QualifiedMap(xs: seq<int>): seq<int>
    ensures |QualifiedMap(xs)| == |xs|
    decreases |xs|
  {
    if |xs| == 0 then [] else [L.Offset(xs[0])] + QualifiedMap(xs[1..])
  }

  function Map'(xs: seq<int>): seq<int>
    ensures |Map'(xs)| == |xs|
    decreases |xs|
  { if |xs| == 0 then [] else [xs[0] + 1] + Map'(xs[1..]) }

  function Map_(xs: seq<int>): seq<int>
    ensures |Map_(xs)| == |xs|
    decreases |xs|
  { if |xs| == 0 then [] else [xs[0] - 1] + Map_(xs[1..]) }

  function StrictEquals(xs: seq<int>, needle: int): seq<bool>
    ensures |StrictEquals(xs, needle)| == |xs|
    decreases |xs|
  { if |xs| == 0 then [] else [xs[0] == needle] + StrictEquals(xs[1..], needle) }

  function StrictContains(xs: seq<int>, needle: int): seq<bool>
    ensures |StrictContains(xs, needle)| == |xs|
    decreases |xs|
  { if |xs| == 0 then [] else [needle in [xs[0]]] + StrictContains(xs[1..], needle) }

  // Adjacent shapes must retain ordinary recursive evaluation, not become maps.
  function Whole(xs: seq<int>, f: seq<int> -> int): seq<int>
    ensures |Whole(xs, f)| == |xs|
    decreases |xs|
  { if |xs| == 0 then [] else [f(xs)] + Whole(xs[1..], f) }

  function Changed(xs: seq<int>, offset: int, f: int -> int): seq<int>
    ensures |Changed(xs, offset, f)| == |xs|
    decreases |xs|
  { if |xs| == 0 then [] else [f(xs[0] + offset)] + Changed(xs[1..], offset + 1, f) }

  function Reverse(xs: seq<int>, f: int -> int): seq<int>
    ensures |Reverse(xs, f)| == |xs|
    decreases |xs|
  { if |xs| == 0 then [] else Reverse(xs[1..], f) + [f(xs[0])] }

  function MultiHead(xs: seq<int>, f: int -> int): seq<int>
    ensures |MultiHead(xs, f)| == 2 * |xs|
    decreases |xs|
  { if |xs| == 0 then [] else [f(xs[0]), f(-xs[0])] + MultiHead(xs[1..], f) }

  function OtherIndex(xs: seq<int>, f: int -> int): seq<int>
    ensures |OtherIndex(xs, f)| == |xs|
    decreases |xs|
  {
    if |xs| == 0 then []
    else [f(if |xs| == 1 then xs[0] else xs[1])] + OtherIndex(xs[1..], f)
  }

  function TailEscape(xs: seq<int>, f: seq<int> -> int): seq<int>
    ensures |TailEscape(xs, f)| == |xs|
    decreases |xs|
  { if |xs| == 0 then [] else [f(xs[1..])] + TailEscape(xs[1..], f) }

  function AlternateGuard(xs: seq<int>, f: int -> int): seq<int>
    ensures |AlternateGuard(xs, f)| == |xs|
    decreases |xs|
  { if |xs| > 0 then [f(xs[0])] + AlternateGuard(xs[1..], f) else [] }

  function SkipTwo(xs: seq<int>, f: int -> int): seq<int>
    decreases |xs|
  { if |xs| < 2 then [] else [f(xs[0])] + SkipTwo(xs[2..], f) }
}

module SequenceClients {
  import K = SequenceKernels

  function Numbers(xs: seq<int>, offset: int): seq<int> {
    K.Map(xs, (x: int) => x * 3 + offset)
  }

  function GhostNumbers(xs: seq<int>): seq<int> {
    K.GhostMap(xs, 19, (x: int) => x - 7)
  }

  function Booleans(xs: seq<bool>): seq<bool> {
    K.MapLater((x: bool) => !x, xs)
  }

  function Nested(xs: seq<seq<int>>): seq<seq<int>> {
    K.Map(xs, (ys: seq<int>) => K.Map(ys, (x: int) => x * 2 - 1))
  }

  function ClosureValues(xs: seq<int>, x: int, y: int): seq<int> {
    K.Map(K.NestedClosures(xs), (f: int -> (int -> int)) => f(x)(y))
  }

  function LengthValues(xs: seq<int>): seq<int> {
    K.HeadLength(xs, (x: int) => x * 2, (n: int) => n * 10)
  }

  function Adjacent(xs: seq<int>): seq<seq<int>> {
    [K.Whole(xs, (ys: seq<int>) => |ys|),
     K.Changed(xs, -2, (x: int) => x * 3),
     K.Reverse(xs, (x: int) => x * 3),
     K.MultiHead(xs, (x: int) => x * 3),
     K.OtherIndex(xs, (x: int) => x * 3),
     K.TailEscape(xs, (ys: seq<int>) => |ys|),
     K.AlternateGuard(xs, (x: int) => x * 3),
     K.SkipTwo(xs, (x: int) => x * 3)]
  }
}
