include "Items.dfy"

module RankedEligibility {
  import I = RankedItems

  // Starting the index before filtering preserves positions of rejected scores.
  function Eligible(scores: seq<int>, threshold: int, start: nat): seq<I.Item>
    ensures |Eligible(scores, threshold, start)| <= |scores|
    ensures I.IncreasingIndices(Eligible(scores, threshold, start))
    ensures forall item: I.Item :: item in Eligible(scores, threshold, start) ==>
      item.score >= threshold && start <= item.index < start + |scores| &&
      item.score == scores[item.index - start]
    ensures forall offset: int :: 0 <= offset < |scores| ==>
      ((I.Item(start + offset, scores[offset]) in Eligible(scores, threshold, start)) <==>
       scores[offset] >= threshold)
    decreases |scores|
  {
    if |scores| == 0 then []
    else if scores[0] >= threshold then
      [I.Item(start, scores[0])] + Eligible(scores[1..], threshold, start + 1)
    else Eligible(scores[1..], threshold, start + 1)
  }
}
