include "../paired/telemetry_pipeline/dafny/model/Main.dfy"

module ScalarKernels {
  function Subtract(xs: seq<int>): int
    decreases |xs|
  { if |xs| == 0 then 0 else xs[0] - Subtract(xs[1..]) }

  function LetTail(xs: seq<int>): int
    decreases |xs|
  {
    if 0 == |xs| then 0 else
      var tail := LetTail(xs[1..|xs|]);
      xs[0] - tail
  }

  function Around(xs: seq<int>, before: int -> int, after: int -> int): int
    decreases |xs|
  {
    if |xs| == 0 then 0
    else before(xs[0]) - (Around(xs[1..], before, after) - after(xs[0]))
  }

  function Divide(xs: seq<int>, f: int -> int): int
    decreases |xs|
  { if |xs| == 0 then 0 else (f(xs[0]) - Divide(xs[1..], f)) / 2 }

  function LastArgument<T>(f: T -> int, ghost proofWitness: int, xs: seq<T>): int
    decreases |xs|
  { if |xs| == 0 then 0 else f(xs[0]) + |xs| - LastArgument(f, proofWitness, xs[1..]) }

  function All<T>(xs: seq<T>, p: T -> bool): bool
    decreases |xs|
  { if |xs| == 0 then true else p(xs[0]) && All(xs[1..], p) }

  function Any<T>(xs: seq<T>, p: T -> bool): bool
    decreases |xs|
  { if |xs| == 0 then false else p(xs[0]) || Any(xs[1..], p) }

  function Capture(xs: seq<int>, use: (int -> int) -> int): int
    decreases |xs|
  {
    if |xs| == 0 then 0
    else use((n: int) => xs[0] + |xs| + n) - Capture(xs[1..], use)
  }

  function EqualAll(xs: seq<int>, needle: int): bool
    decreases |xs|
  { if |xs| == 0 then true else xs[0] == needle && EqualAll(xs[1..], needle) }

  function BaseOne(xs: seq<int>, before: int -> int, after: int -> int): int
    requires |xs| > 0
    decreases |xs|
  {
    if |xs| == 1 then after(xs[0]) else
      var marker := before(|xs|);
      var tail := BaseOne(xs[1..], before, after);
      after(marker - tail)
  }

  function HeadFirst(xs: seq<int>, f: int -> int): int
    requires |xs| > 0
    decreases |xs|
  { if |xs| == 1 then f(xs[0]) else f(xs[0]) - HeadFirst(xs[1..], f) }

  function Twice(xs: seq<int>, f: int -> int): int
    decreases |xs|
  { if |xs| == 0 then f(0) else Twice(xs[1..], f) - Twice(xs[1..], f) }

  // These adjacent forms must keep ordinary suffix values and argument updates.
  function Whole(xs: seq<int>, f: seq<int> -> int): int
    decreases |xs|
  { if |xs| == 0 then 0 else f(xs) - Whole(xs[1..], f) }

  function Changed(xs: seq<int>, offset: int, f: int -> int): int
    decreases |xs|
  { if |xs| == 0 then 0 else f(xs[0] + offset) - Changed(xs[1..], offset + 1, f) }

  function OtherIndex(xs: seq<int>, f: int -> int): int
    decreases |xs|
  {
    if |xs| == 0 then 0
    else f(if |xs| == 1 then xs[0] else xs[1]) - OtherIndex(xs[1..], f)
  }

  function SkipTwo(xs: seq<int>, f: int -> int): int
    decreases |xs|
  { if |xs| < 2 then 0 else f(xs[0]) - SkipTwo(xs[2..], f) }

  function TailEscape(xs: seq<int>, f: seq<int> -> int): int
    decreases |xs|
  { if |xs| == 0 then 0 else f(xs[1..]) - TailEscape(xs[1..], f) }

  function DeferredSelf(xs: seq<int>, f: int -> int): int
    decreases |xs|
  {
    if |xs| == 0 then 0
    else ((n: int) => f(n) - DeferredSelf(xs[1..], f))(xs[0])
  }

  function AlternateGuard(xs: seq<int>, f: int -> int): int
    decreases |xs|
  { if |xs| > 0 then f(xs[0]) - AlternateGuard(xs[1..], f) else 0 }
}

module ScalarClients {
  import K = ScalarKernels

  function Generic(xs: seq<bool>): int {
    K.LastArgument((x: bool) => if x then 7 else -3, 19, xs)
  }

  function LengthValues(xs: seq<int>): int {
    K.LastArgument((x: int) => x * 2, 19, xs)
  }

  function DivideValues(xs: seq<int>): int {
    K.Divide(xs, (x: int) => x)
  }

  function AllPositive(xs: seq<int>): bool {
    K.All(xs, (x: int) => x > 0)
  }

  function AnyNegative(xs: seq<int>): bool {
    K.Any(xs, (x: int) => x < 0)
  }
}
