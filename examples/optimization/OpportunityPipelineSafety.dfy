module OpportunityPipelineSafety {
  function Map(xs: seq<int>, f: int -> int): seq<int>
    decreases |xs|
  { if |xs| == 0 then [] else [f(xs[0])] + Map(xs[1..], f) }

  function TwoStages(xs: seq<int>, f: int -> int, g: int -> int): seq<int> {
    Map(Map(xs, f), g)
  }
}
