module RoundRobinRouting {
  datatype Assignment = Assignment(job: int, worker: nat)
  datatype RouteResult = RouteResult(assignments: seq<Assignment>, workers: nat, start: nat)

  function Advance(current: nat, workers: nat): nat
    requires 0 < workers && current < workers
    ensures Advance(current, workers) < workers
  {
    if current + 1 == workers then 0 else current + 1
  }

  ghost function JobIds(assignments: seq<Assignment>): seq<int>
    decreases |assignments|
  {
    if |assignments| == 0 then []
    else [assignments[0].job] + JobIds(assignments[1..])
  }

  ghost predicate Bounded(assignments: seq<Assignment>, workers: nat) {
    forall i :: 0 <= i < |assignments| ==> assignments[i].worker < workers
  }

  ghost predicate Follows(assignments: seq<Assignment>, workers: nat, current: nat)
    requires 0 < workers && current < workers
    decreases |assignments|
  {
    if |assignments| == 0 then true
    else assignments[0].worker == current &&
      Follows(assignments[1..], workers, Advance(current, workers))
  }

  function Route(jobs: seq<int>, workers: nat, start: nat): RouteResult
    requires 1 <= workers <= 16 && start < workers
    ensures Route(jobs, workers, start).workers == workers
    ensures Route(jobs, workers, start).start == start
    ensures |Route(jobs, workers, start).assignments| == |jobs|
    ensures JobIds(Route(jobs, workers, start).assignments) == jobs
    ensures Bounded(Route(jobs, workers, start).assignments, workers)
    ensures Follows(Route(jobs, workers, start).assignments, workers, start)
    decreases |jobs|
  {
    if |jobs| == 0 then RouteResult([], workers, start)
    else
      var tail := Route(jobs[1..], workers, Advance(start, workers));
      RouteResult([Assignment(jobs[0], start)] + tail.assignments, workers, start)
  }

  function Rows(assignments: seq<Assignment>): seq<seq<int>>
    ensures |Rows(assignments)| == |assignments|
    ensures forall i :: 0 <= i < |assignments| ==>
      Rows(assignments)[i] == [assignments[i].job, assignments[i].worker]
    decreases |assignments|
  {
    if |assignments| == 0 then []
    else [[assignments[0].job, assignments[0].worker]] + Rows(assignments[1..])
  }
}
