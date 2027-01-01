include "Commands.dfy"

module InventoryReport {
  import opened C = InventoryCommands
  import P = InventoryPolicy

  function FinalCounters(trace: C.Trace, total: nat): seq<int>
    requires C.Conserves(trace, total)
    ensures |FinalCounters(trace, total)| == 3
    ensures forall i :: 0 <= i < 3 ==> 0 <= FinalCounters(trace, total)[i]
    ensures FinalCounters(trace, total)[0] + FinalCounters(trace, total)[1] +
      FinalCounters(trace, total)[2] == total
    decreases trace
  {
    match trace
    case Done(stock) => [stock.available, stock.reserved, stock.shipped]
    case Step(_, _, _, next) => FinalCounters(next, total)
  }

  // Each row contains the decision followed by its post-command snapshot.
  function Rows(trace: C.Trace, total: nat): seq<seq<int>>
    requires C.Conserves(trace, total)
    ensures |Rows(trace, total)| == |C.Commands(trace)|
    ensures forall i :: 0 <= i < |Rows(trace, total)| ==>
      |Rows(trace, total)[i]| == 4 &&
      0 <= Rows(trace, total)[i][0] <= 1 &&
      0 <= Rows(trace, total)[i][1] && 0 <= Rows(trace, total)[i][2] &&
      0 <= Rows(trace, total)[i][3] &&
      Rows(trace, total)[i][1] + Rows(trace, total)[i][2] + Rows(trace, total)[i][3] == total
    decreases trace
  {
    match trace
    case Done(_) => []
    case Step(_, accepted, after, next) =>
      [[if accepted then 1 else 0, after.available, after.reserved, after.shipped]] + Rows(next, total)
  }

  function Observe(trace: C.Trace, total: nat): seq<seq<int>>
    requires C.Conserves(trace, total)
    ensures |Observe(trace, total)| == |C.Commands(trace)| + 1
    ensures |Observe(trace, total)[0]| == 3
    ensures Observe(trace, total)[0][0] + Observe(trace, total)[0][1] +
      Observe(trace, total)[0][2] == total
    ensures Observe(trace, total)[1..] == Rows(trace, total)
  {
    [FinalCounters(trace, total)] + Rows(trace, total)
  }
}
