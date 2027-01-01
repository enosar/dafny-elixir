module FilterInterop {
  // These declarations use the existing explicit trusted-FFI opt-in only.
  function {:extern "FilterNative", "predicate"} Predicate(x: int): bool
  function {:extern "FilterNative", "head"} Head(x: int): int

  function Choose(xs: seq<int>): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else if Predicate(xs[0]) then [Head(xs[0])] + Choose(xs[1..]) else Choose(xs[1..]) }

  function Inverted(xs: seq<int>): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else if Predicate(xs[0]) then Inverted(xs[1..]) else [Head(xs[0])] + Inverted(xs[1..]) }
}
