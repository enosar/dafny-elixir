module StatefulKernels {
  function GenericMap<T, U>(a: int, xs: seq<T>, b: int, head: T -> U, first: int -> int, last: int -> int): seq<U>
    decreases |xs|
  { if |xs| == 0 then [] else [head(xs[0])] + GenericMap(first(a + b), xs[1..|xs|], last(a - b), head, first, last) }

  function Map(a: int, xs: seq<int>, b: int, head: int -> int, first: int -> int, last: int -> int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else [head(xs[0] + a * 100 + b)] + Map(first(a + b + xs[0] + |xs|), xs[1..|xs|], last(a - b), head, first, last) }

  function Positions(start: int, xs: seq<int>): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else [xs[0] + start] + Positions(start + 1, xs[1..]) }

  function Select(xs: seq<int>, a: int, b: int, p: int -> bool, head: int -> int, first: int -> int, last: int -> int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else if p(xs[0] + a) then
      [head(xs[0] + a * 100 + b)] + Select(xs[1..], first(a + b + xs[0] + |xs|), last(a - b), p, head, first, last)
    else Select(xs[1..], first(a - b - xs[0] - |xs|), last(a + b), p, head, first, last) }

  function Inverted(a: int, p: int -> bool, xs: seq<int>, b: int, head: int -> int, first: int -> int, last: int -> int): seq<int>
    decreases |xs|
  { if 0 == |xs| then [] else if p(xs[0] + a) then
      Inverted(first(a - b - xs[0] - |xs|), p, xs[1..|xs|], last(a + b), head, first, last)
    else [head(xs[0] + a * 100 + b)] + Inverted(first(a + b + xs[0] + |xs|), p, xs[1..|xs|], last(a - b), head, first, last) }

  function Eligible(xs: seq<int>, threshold: int, start: int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else if xs[0] >= threshold then [start] + Eligible(xs[1..], threshold, start + 1)
    else Eligible(xs[1..], threshold, start + 1) }

  function GhostMap(xs: seq<int>, ghost proofWitness: int, state: int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else [xs[0] + state] + GhostMap(xs[1..], proofWitness + state, state + 1) }

  function GhostSelect(xs: seq<int>, state: int, ghost proofWitness: int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else if xs[0] >= state then [state] + GhostSelect(xs[1..], state + 1, proofWitness + state)
    else GhostSelect(xs[1..], state - 1, proofWitness - state) }

  function Carry(xs: seq<int>, state: int, prior: int -> int): seq<int -> int>
    decreases |xs|
  { if |xs| == 0 then [] else [(n: int) => state + xs[0] + |xs| * 10 + prior(n)] + Carry(xs[1..], state + 1, (n: int) => state + xs[0] + |xs| + n) }

  function FilterCarry(xs: seq<int>, state: int, prior: int -> int): seq<int -> int>
    decreases |xs|
  { if |xs| == 0 then [] else if xs[0] >= 0 then
      [(n: int) => state + xs[0] + |xs| * 10 + prior(n)] +
      FilterCarry(xs[1..], state + 1, (n: int) => state + xs[0] + |xs| + n)
    else FilterCarry(xs[1..], state + 2, (n: int) => state - xs[0] - |xs| + n) }

  // These remain ordinary recursion: a suffix escapes through changed state.
  function Escape(xs: seq<int>, seen: seq<int>, f: seq<int> -> int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else [f(seen)] + Escape(xs[1..], xs, f) }

  function FilterEscape(xs: seq<int>, seen: seq<int>, f: seq<int> -> int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else if xs[0] >= 0 then [f(seen)] + FilterEscape(xs[1..], xs, f)
    else FilterEscape(xs[1..], xs[1..], f) }

  function SkipTwo(xs: seq<int>, state: int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else [xs[0] + state] + SkipTwo(xs[(if |xs| == 1 then 1 else 2)..], state + 1) }

  function FilterTails(xs: seq<int>, state: int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else if xs[0] >= 0 then [xs[0] + state] + FilterTails(xs[1..], state + 1)
    else FilterTails(xs[(if |xs| == 1 then 1 else 2)..], state - 1) }

  function SelfArgument(xs: seq<int>, state: int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else [xs[0] + state] + SelfArgument(xs[1..], |SelfArgument(xs[1..], state)|) }

  function FilterSelf(xs: seq<int>, state: int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else if xs[0] >= 0 then [xs[0] + state] + FilterSelf(xs[1..], |FilterSelf(xs[1..], state)|)
    else FilterSelf(xs[1..], state - 1) }

  function DeferredSelf(xs: seq<int>, state: int -> int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else [state(xs[0])] + DeferredSelf(xs[1..], (n: int) => n + |DeferredSelf([], (m: int) => m)|) }

  function FilterDeferredSelf(xs: seq<int>, state: int -> int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else if xs[0] >= 0 then [state(xs[0])] +
      FilterDeferredSelf(xs[1..], (n: int) => n + |FilterDeferredSelf([], (m: int) => m)|)
    else FilterDeferredSelf(xs[1..], (n: int) => n - |FilterDeferredSelf([], (m: int) => m)|) }
}

module StatefulClients {
  import K = StatefulKernels

  function Positions(xs: seq<int>, state: int): seq<int> { K.Positions(state, xs) }
  function Eligible(xs: seq<int>, threshold: int, state: int): seq<int> { K.Eligible(xs, threshold, state) }
  function Mapped(xs: seq<int>, a: int, b: int): seq<int> {
    K.GenericMap(a, xs, b, (x: int) => x * 3 - 2, (n: int) => n, (n: int) => n)
  }
  function StatefulMapped(xs: seq<int>, a: int, b: int): seq<int> {
    K.Map(a, xs, b, (x: int) => x * 2, (n: int) => n, (n: int) => n)
  }
  function Selected(xs: seq<int>, a: int, b: int): seq<int> {
    K.Select(xs, a, b, (n: int) => n >= 0, (n: int) => n * 2, (n: int) => n, (n: int) => n)
  }
  function Inverted(xs: seq<int>, a: int, b: int): seq<int> {
    K.Inverted(a, (n: int) => n < 0, xs, b, (n: int) => n * 2, (n: int) => n, (n: int) => n)
  }
  function GhostMapped(xs: seq<int>, state: int): seq<int> { K.GhostMap(xs, 9, state) }
  function GhostSelected(xs: seq<int>, state: int): seq<int> { K.GhostSelect(xs, state, 9) }
  function Captures(xs: seq<int>, state: int, n: int): seq<int> {
    K.GenericMap(0, K.Carry(xs, state, (n: int) => n), 0, (f: int -> int) => f(n), (n: int) => n, (n: int) => n)
  }
  function FilterCaptures(xs: seq<int>, state: int, n: int): seq<int> {
    K.GenericMap(0, K.FilterCarry(xs, state, (n: int) => n), 0, (f: int -> int) => f(n), (n: int) => n, (n: int) => n)
  }
  function Fallback(xs: seq<int>): seq<seq<int>> {
    [K.Escape(xs, [], (ys: seq<int>) => |ys|), K.FilterEscape(xs, [], (ys: seq<int>) => |ys|),
     K.SkipTwo(xs, 10), K.FilterTails(xs, 10), K.SelfArgument(xs, 10), K.FilterSelf(xs, 10),
     K.DeferredSelf(xs, (n: int) => n), K.FilterDeferredSelf(xs, (n: int) => n)]
  }
}
