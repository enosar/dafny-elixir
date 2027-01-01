include "Calibration.dfy"
include "Filtering.dfy"

module TelemetrySummary {
  function Sum(values: seq<int>): int
    decreases |values|
  {
    if |values| == 0 then 0 else values[0] + Sum(values[1..])
  }

  function Minimum(values: seq<int>): int
    requires |values| > 0
    ensures Minimum(values) in values
    ensures forall i :: 0 <= i < |values| ==> Minimum(values) <= values[i]
    decreases |values|
  {
    if |values| == 1 then values[0]
    else
      var tail := Minimum(values[1..]);
      if values[0] <= tail then values[0] else tail
  }

  function Maximum(values: seq<int>): int
    requires |values| > 0
    ensures Maximum(values) in values
    ensures forall i :: 0 <= i < |values| ==> values[i] <= Maximum(values)
    decreases |values|
  {
    if |values| == 1 then values[0]
    else
      var tail := Maximum(values[1..]);
      if values[0] >= tail then values[0] else tail
  }

  // Summary is [count, sum, min, max], with zero extrema for an empty stream.
  function Summarize(stages: seq<seq<int>>): seq<seq<int>>
    requires |stages| == 2
    ensures |Summarize(stages)| == 3
    ensures Summarize(stages)[0] == stages[0]
    ensures Summarize(stages)[1] == stages[1]
    ensures |Summarize(stages)[2]| == 4
    ensures Summarize(stages)[2][0] == |stages[1]|
    ensures Summarize(stages)[2][1] == Sum(stages[1])
    ensures |stages[1]| == 0 ==> Summarize(stages)[2] == [0, 0, 0, 0]
    ensures |stages[1]| > 0 ==>
      Summarize(stages)[2][2] in stages[1] &&
      Summarize(stages)[2][3] in stages[1]
    ensures forall i :: 0 <= i < |stages[1]| ==>
      Summarize(stages)[2][2] <= stages[1][i] <= Summarize(stages)[2][3]
  {
    var values := stages[1];
    [stages[0], values,
     [|values|, Sum(values),
      if |values| == 0 then 0 else Minimum(values),
      if |values| == 0 then 0 else Maximum(values)]]
  }
}
