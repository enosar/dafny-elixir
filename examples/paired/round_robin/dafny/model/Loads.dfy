include "Routing.dfy"

module RoundRobinLoads {
  import opened R = RoundRobinRouting

  datatype Measured = Measured(route: R.RouteResult, loads: seq<nat>)

  ghost function Sum(values: seq<nat>): nat
    decreases |values|
  {
    if |values| == 0 then 0 else values[0] + Sum(values[1..])
  }

  ghost function Occurrences(assignments: seq<R.Assignment>, worker: nat): nat
    decreases |assignments|
  {
    if |assignments| == 0 then 0
    else (if assignments[0].worker == worker then 1 else 0) +
      Occurrences(assignments[1..], worker)
  }

  function Zeros(workers: nat): seq<nat>
    ensures |Zeros(workers)| == workers
    ensures Sum(Zeros(workers)) == 0
    ensures forall i :: 0 <= i < workers ==> Zeros(workers)[i] == 0
    decreases workers
  {
    if workers == 0 then [] else [0] + Zeros(workers - 1)
  }

  function Increment(values: seq<nat>, worker: nat): seq<nat>
    requires worker < |values|
    ensures |Increment(values, worker)| == |values|
    ensures Sum(Increment(values, worker)) == Sum(values) + 1
    ensures forall i :: 0 <= i < |values| ==>
      Increment(values, worker)[i] == values[i] + (if i == worker then 1 else 0)
    decreases worker
  {
    if worker == 0 then [values[0] + 1] + values[1..]
    else [values[0]] + Increment(values[1..], worker - 1)
  }

  // Count actual routed assignments, rather than deriving a histogram from IDs.
  function Counts(assignments: seq<R.Assignment>, workers: nat): seq<nat>
    requires R.Bounded(assignments, workers)
    ensures |Counts(assignments, workers)| == workers
    ensures Sum(Counts(assignments, workers)) == |assignments|
    ensures forall worker :: 0 <= worker < workers ==>
      Counts(assignments, workers)[worker] == Occurrences(assignments, worker)
    decreases |assignments|
  {
    if |assignments| == 0 then Zeros(workers)
    else Increment(Counts(assignments[1..], workers), assignments[0].worker)
  }

  function Measure(route: R.RouteResult): Measured
    requires 1 <= route.workers <= 16 && route.start < route.workers
    requires R.Bounded(route.assignments, route.workers)
    ensures Measure(route).route == route
    ensures |Measure(route).loads| == route.workers
    ensures Sum(Measure(route).loads) == |route.assignments|
    ensures forall worker :: 0 <= worker < route.workers ==>
      Measure(route).loads[worker] == Occurrences(route.assignments, worker)
  {
    Measured(route, Counts(route.assignments, route.workers))
  }
}
