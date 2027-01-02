module ValueSequences {
  function Build(n: nat, bias: int): seq<int> { seq(n, i => i * i + bias) }

  function Nested(n: nat): seq<seq<int>> {
    seq(n, (i: int) requires 0 <= i < n => seq(i, j => i + j))
  }

  function Prefix(a: seq<int>, b: seq<int>): bool { a <= b }
  function ProperPrefix(a: seq<int>, b: seq<int>): bool { a < b }

  function Split(xs: seq<int>, count: nat): seq<seq<int>>
    requires count <= |xs|
  { xs[count:] }

  function Construct(n: nat, initializer: int -> int): seq<int> { seq(n, initializer) }

  function Factory(n: nat, maker: () -> (int -> int)): seq<int> { seq(n, maker()) }

  function Saved(n: nat, bias: int): seq<int -> int> {
    seq(n, (i: int) => (x: int) => i + bias + x)
  }

  function SetHeads(xs: seq<int>): (result: seq<set<int>>)
    ensures |result| == |xs|
    decreases |xs|
  { if |xs| == 0 then [] else [{xs[0]}] + SetHeads(xs[1..]) }

  function FilterSetHeads(xs: seq<int>): seq<set<int>>
    decreases |xs|
  {
    if |xs| == 0 then []
    else if xs[0] >= 0 then [{xs[0]}] + FilterSetHeads(xs[1..])
    else FilterSetHeads(xs[1..])
  }

  function HeadFacts(xs: seq<int>): seq<bool> {
    var heads := SetHeads(xs);
    seq(|heads|, (i: int) requires 0 <= i < |heads| => |heads[i]| == 1 && xs[i] in heads[i])
  }

  function Membership(element: () -> int, source: () -> seq<int>): bool { element() in source() }
  function Nonmembership(element: () -> int, source: () -> seq<int>): bool { element() !in source() }

  function TotalSetSizes(xs: seq<set<int>>): int
    decreases |xs|
  { if |xs| == 0 then 0 else |xs[0]| + TotalSetSizes(xs[1..]) }

  function CountHeadSizes(xs: seq<int>): int { TotalSetSizes(SetHeads(xs)) }
}
