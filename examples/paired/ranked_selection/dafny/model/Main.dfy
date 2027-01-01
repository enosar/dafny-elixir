include "Eligibility.dfy"
include "Ranking.dfy"
include "Selection.dfy"

module RankedReport {
  import I = RankedItems

  // The host calls the three domain modules directly, retaining each stage.
  // This conversion only exposes typed items through the integer-sequence ABI.
  function Encode(items: seq<I.Item>): seq<seq<int>>
    ensures |Encode(items)| == |items|
    ensures forall index: int :: 0 <= index < |items| ==>
      Encode(items)[index] == [items[index].index, items[index].score]
    decreases |items|
  {
    if |items| == 0 then []
    else [[items[0].index, items[0].score]] + Encode(items[1..])
  }
}
