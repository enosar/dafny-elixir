module TelemetryFiltering {
  function Magnitude(value: int): nat {
    if value < 0 then -value else value
  }

  // This specifies both order and completeness: every qualifying value is
  // retained exactly at its original position relative to the other survivors.
  ghost predicate OrderedSelection(values: seq<int>, kept: seq<int>, threshold: nat)
    decreases |values|
  {
    if |values| == 0 then kept == []
    else if Magnitude(values[0]) >= threshold then
      |kept| > 0 && kept[0] == values[0] &&
      OrderedSelection(values[1..], kept[1..], threshold)
    else OrderedSelection(values[1..], kept, threshold)
  }

  function Keep(values: seq<int>, threshold: nat): seq<int>
    ensures |Keep(values, threshold)| <= |values|
    ensures OrderedSelection(values, Keep(values, threshold), threshold)
    ensures forall i :: 0 <= i < |Keep(values, threshold)| ==>
      Magnitude(Keep(values, threshold)[i]) >= threshold
    decreases |values|
  {
    if |values| == 0 then []
    else if Magnitude(values[0]) >= threshold then
      [values[0]] + Keep(values[1..], threshold)
    else Keep(values[1..], threshold)
  }

  function Filter(stages: seq<seq<int>>, threshold: nat): seq<seq<int>>
    requires |stages| == 1
    ensures |Filter(stages, threshold)| == 2
    ensures Filter(stages, threshold)[0] == stages[0]
    ensures |Filter(stages, threshold)[1]| <= |stages[0]|
    ensures OrderedSelection(stages[0], Filter(stages, threshold)[1], threshold)
    ensures forall i :: 0 <= i < |Filter(stages, threshold)[1]| ==>
      Magnitude(Filter(stages, threshold)[1][i]) >= threshold
  {
    [stages[0], Keep(stages[0], threshold)]
  }
}
