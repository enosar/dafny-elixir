include "Loads.dfy"

module RoundRobinReport {
  import R = RoundRobinRouting
  import L = RoundRobinLoads

  // The continuation cursor is derived from routing observations, not job IDs.
  function Next(route: R.RouteResult): nat
    requires 1 <= route.workers <= 16 && route.start < route.workers
    requires R.Bounded(route.assignments, route.workers)
    ensures Next(route) < route.workers
    ensures |route.assignments| == 0 ==> Next(route) == route.start
    ensures |route.assignments| > 0 ==>
      Next(route) == R.Advance(route.assignments[|route.assignments| - 1].worker, route.workers)
  {
    if |route.assignments| == 0 then route.start
    else R.Advance(route.assignments[|route.assignments| - 1].worker, route.workers)
  }

  // The ABI has two header rows (loads and cursor), followed by job/worker rows.
  function Report(measured: L.Measured): seq<seq<int>>
    requires 1 <= measured.route.workers <= 16
    requires measured.route.start < measured.route.workers
    requires R.Bounded(measured.route.assignments, measured.route.workers)
    ensures |Report(measured)| == |measured.route.assignments| + 2
    ensures Report(measured)[0] == measured.loads
    ensures Report(measured)[1] == [Next(measured.route)]
    ensures Report(measured)[2..] == R.Rows(measured.route.assignments)
  {
    [measured.loads, [Next(measured.route)]] + R.Rows(measured.route.assignments)
  }
}
