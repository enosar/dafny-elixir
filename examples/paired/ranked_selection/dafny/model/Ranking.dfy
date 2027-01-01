include "Items.dfy"

module StableRanking {
  import I = RankedItems

  // Pure insertion preserves every tagged item, including repeated scores.
  function Insert(item: I.Item, items: seq<I.Item>): seq<I.Item>
    requires I.Sorted(items)
    ensures I.Sorted(Insert(item, items))
    ensures |Insert(item, items)| == |items| + 1
    ensures Insert(item, items)[0] == item ||
      (|items| > 0 && Insert(item, items)[0] == items[0])
    ensures forall other: I.Item ::
      I.Count(Insert(item, items), other) ==
        I.Count(items, other) + (if other == item then 1 else 0)
    decreases |items|
  {
    if |items| == 0 then [item]
    else if I.Before(item, items[0]) then [item] + items
    else [items[0]] + Insert(item, items[1..])
  }

  function Rank(items: seq<I.Item>): seq<I.Item>
    ensures I.Sorted(Rank(items))
    ensures |Rank(items)| == |items|
    ensures forall item: I.Item :: I.Count(Rank(items), item) == I.Count(items, item)
    decreases |items|
  {
    if |items| == 0 then []
    else Insert(items[0], Rank(items[1..]))
  }
}
