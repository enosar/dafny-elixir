// Representative patterns, not claims about existing application hot sites.
// Only closed, effect-free functions over mathematical integers and sequences.
module OpportunityPureFixtures {
  function Membership(xs: seq<int>, members: seq<int>): seq<bool>
    ensures |Membership(xs, members)| == |xs|
    decreases |xs|
  {
    if |xs| == 0 then []
    else [xs[0] in members] + Membership(xs[1..], members)
  }

  // This helper deliberately remains the actual generated scalar sum.
  function Total(other: seq<int>): int
    decreases |other|
  {
    if |other| == 0 then 0 else other[0] + Total(other[1..])
  }

  function AddInvariant(xs: seq<int>, other: seq<int>): seq<int>
    ensures |AddInvariant(xs, other)| == |xs|
    decreases |xs|
  {
    if |xs| == 0 then []
    else [xs[0] + Total(other)] + AddInvariant(xs[1..], other)
  }

  // The current scalar cursor preserves these two distinct call expressions.
  function DuplicateTail(xs: seq<int>): int
    decreases |xs|
  {
    if |xs| == 0 then 1
    else DuplicateTail(xs[1..]) + DuplicateTail(xs[1..])
  }

  // Numeric-index recursion, not a unit-tail scalar/map kernel.
  function UpdateSuffix(xs: seq<int>, start: int, delta: int): seq<int>
    requires 0 <= start <= |xs|
    ensures |UpdateSuffix(xs, start, delta)| == |xs|
    decreases |xs| - start
  {
    if start == |xs| then xs
    else UpdateSuffix(xs[start := xs[start] + delta], start + 1, delta)
  }

  // An algebraic identity beyond replacing slices with cursors.
  function Count(xs: seq<int>): int
    ensures Count(xs) == |xs|
    decreases |xs|
  {
    if |xs| == 0 then 0 else 1 + Count(xs[1..])
  }

  // Append-right misses the prepend-map matcher.
  function Reverse(xs: seq<int>): seq<int>
    ensures |Reverse(xs)| == |xs|
    decreases |xs|
  {
    if |xs| == 0 then [] else Reverse(xs[1..]) + [xs[0]]
  }
}
