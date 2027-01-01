module RetryDeadline {
  datatype Plan = Plan(delays: seq<nat>, scheduled: seq<nat>)

  // The lower bound is updated to the preceding timestamp, so this recursive
  // invariant includes nondecreasing order, even when delays are zero.
  ghost predicate OrderedWithin(times: seq<nat>, lower: nat, deadline: nat)
    decreases |times|
  {
    |times| == 0 ||
      (lower <= times[0] <= deadline && OrderedWithin(times[1..], times[0], deadline))
  }

  ghost predicate FollowsDelays(times: seq<nat>, delays: seq<nat>, elapsed: nat, deadline: nat)
    decreases |delays|
  {
    if |delays| == 0 || elapsed > deadline then |times| == 0
    else if elapsed + delays[0] > deadline then |times| == 0
    else |times| > 0 && times[0] == elapsed + delays[0] &&
      FollowsDelays(times[1..], delays[1..], times[0], deadline)
  }

  function Schedule(delays: seq<nat>, elapsed: nat, deadline: nat): seq<nat>
    ensures |Schedule(delays, elapsed, deadline)| <= |delays|
    ensures OrderedWithin(Schedule(delays, elapsed, deadline), elapsed, deadline)
    ensures FollowsDelays(Schedule(delays, elapsed, deadline), delays, elapsed, deadline)
    ensures elapsed > deadline ==> Schedule(delays, elapsed, deadline) == []
    decreases |delays|
  {
    if |delays| == 0 || elapsed > deadline then []
    else if elapsed + delays[0] > deadline then []
    else [elapsed + delays[0]] + Schedule(delays[1..], elapsed + delays[0], deadline)
  }

  function Build(delays: seq<nat>, elapsed: nat, deadline: nat): Plan
    ensures Build(delays, elapsed, deadline).delays == delays
    ensures |Build(delays, elapsed, deadline).scheduled| <= |delays|
    ensures OrderedWithin(Build(delays, elapsed, deadline).scheduled, elapsed, deadline)
    ensures FollowsDelays(Build(delays, elapsed, deadline).scheduled, delays, elapsed, deadline)
  {
    Plan(delays, Schedule(delays, elapsed, deadline))
  }
}
