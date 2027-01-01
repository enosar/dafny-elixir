include "Items.dfy"

module RankedPrefix {
  import I = RankedItems

  function Take(items: seq<I.Item>, limit: nat): seq<I.Item>
    ensures |Take(items, limit)| == (if limit < |items| then limit else |items|)
    ensures Take(items, limit) == items[..|Take(items, limit)|]
    ensures forall index: int :: 0 <= index < |Take(items, limit)| ==>
      Take(items, limit)[index] == items[index]
  {
    if limit < |items| then items[..limit] else items
  }
}
