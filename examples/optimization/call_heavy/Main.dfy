// Copyright (c) enosar. MIT License.
include "Routing.dfy"

module CallHeavy {
  import T = CallHeavyTypes
  import R = CallHeavyRouting

  // These stateful structural maps intentionally match the generated cursor
  // shape: only the head escapes, while the position changes once per element.
  function PassOne(xs: seq<int>, seed: int, position: int): seq<int>
    ensures |PassOne(xs, seed, position)| == |xs|
    decreases |xs|
  {
    if |xs| == 0 then []
    else [R.First(xs[0], T.ContextAt(seed, position))] + PassOne(xs[1..], seed, position + 1)
  }

  function PassTwo(xs: seq<int>, seed: int, position: int): seq<int>
    ensures |PassTwo(xs, seed, position)| == |xs|
    decreases |xs|
  {
    if |xs| == 0 then []
    else [R.Second(xs[0], T.ContextAt(seed, position))] + PassTwo(xs[1..], seed, position + 1)
  }

  function Sum(xs: seq<int>): int
    decreases |xs|
  { if |xs| == 0 then 0 else xs[0] + Sum(xs[1..]) }

  function Alternating(xs: seq<int>): int
    decreases |xs|
  { if |xs| == 0 then 0 else xs[0] - Alternating(xs[1..]) }

  function Summary(first: seq<int>, second: seq<int>): seq<int>
    requires |first| == |second|
    ensures |Summary(first, second)| == 4
  { [|first|, Sum(first), Sum(second), Alternating(second)] }

  function Run(xs: seq<int>, seed: int, start: int): seq<seq<int>>
    ensures |Run(xs, seed, start)| == 3
    ensures |Run(xs, seed, start)[0]| == |xs|
    ensures |Run(xs, seed, start)[1]| == |xs|
    ensures |Run(xs, seed, start)[2]| == 4
  {
    var first := PassOne(xs, seed, start);
    var second := PassTwo(first, seed - 5, start);
    [first, second, Summary(first, second)]
  }
}
