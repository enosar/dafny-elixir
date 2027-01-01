module RankedItems {
  datatype Item = Item(index: nat, score: int)

  // Original indices make the tie rule explicit, not an accident of sorting.
  function Before(left: Item, right: Item): bool {
    left.score > right.score ||
      (left.score == right.score && left.index <= right.index)
  }

  ghost predicate Sorted(items: seq<Item>)
    decreases |items|
  {
    |items| <= 1 ||
      (Before(items[0], items[1]) && Sorted(items[1..]))
  }

  ghost predicate IncreasingIndices(items: seq<Item>)
    decreases |items|
  {
    |items| <= 1 ||
      (items[0].index < items[1].index && IncreasingIndices(items[1..]))
  }

  ghost function Count(items: seq<Item>, item: Item): nat
    decreases |items|
  {
    if |items| == 0 then 0
    else (if items[0] == item then 1 else 0) + Count(items[1..], item)
  }
}
