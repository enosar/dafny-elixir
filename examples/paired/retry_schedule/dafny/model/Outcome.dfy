include "Deadline.dfy"

module RetryOutcome {
  import D = RetryDeadline

  datatype Attempt = Attempt(times: seq<nat>, succeeded: bool)
  datatype Result = Result(plan: D.Plan, attempt: Attempt)

  // This specifies the stop rule independently of the recursive constructor:
  // consume a matching prefix, include the first success, and never pass it.
  ghost predicate FollowsOutcomes(attempt: Attempt, scheduled: seq<nat>, outcomes: seq<bool>)
    decreases |scheduled|
  {
    if |scheduled| == 0 || |outcomes| == 0 then
      attempt.times == [] && !attempt.succeeded
    else if outcomes[0] then
      attempt.times == [scheduled[0]] && attempt.succeeded
    else |attempt.times| > 0 && attempt.times[0] == scheduled[0] &&
      FollowsOutcomes(Attempt(attempt.times[1..], attempt.succeeded), scheduled[1..], outcomes[1..])
  }

  function Consume(scheduled: seq<nat>, outcomes: seq<bool>): Attempt
    ensures |Consume(scheduled, outcomes).times| <= |scheduled|
    ensures |Consume(scheduled, outcomes).times| <= |outcomes|
    ensures Consume(scheduled, outcomes).times == scheduled[..|Consume(scheduled, outcomes).times|]
    ensures FollowsOutcomes(Consume(scheduled, outcomes), scheduled, outcomes)
    ensures Consume(scheduled, outcomes).succeeded ==>
      |Consume(scheduled, outcomes).times| > 0 &&
      outcomes[|Consume(scheduled, outcomes).times| - 1]
    ensures forall i :: 0 <= i < |Consume(scheduled, outcomes).times| - 1 ==> !outcomes[i]
    ensures !Consume(scheduled, outcomes).succeeded ==>
      (forall i :: 0 <= i < |Consume(scheduled, outcomes).times| ==> !outcomes[i])
    ensures !Consume(scheduled, outcomes).succeeded ==>
      |Consume(scheduled, outcomes).times| == |scheduled| ||
      |Consume(scheduled, outcomes).times| == |outcomes|
    decreases |scheduled|
  {
    if |scheduled| == 0 || |outcomes| == 0 then Attempt([], false)
    else if outcomes[0] then Attempt([scheduled[0]], true)
    else
      var rest := Consume(scheduled[1..], outcomes[1..]);
      Attempt([scheduled[0]] + rest.times, rest.succeeded)
  }

  function Run(plan: D.Plan, outcomes: seq<bool>): Result
    ensures Run(plan, outcomes).plan == plan
    ensures |Run(plan, outcomes).attempt.times| <= |plan.scheduled|
    ensures |Run(plan, outcomes).attempt.times| <= |outcomes|
    ensures Run(plan, outcomes).attempt.times == plan.scheduled[..|Run(plan, outcomes).attempt.times|]
    ensures FollowsOutcomes(Run(plan, outcomes).attempt, plan.scheduled, outcomes)
  {
    Result(plan, Consume(plan.scheduled, outcomes))
  }

  function Delays(result: Result): seq<nat> { result.plan.delays }
  function Scheduled(result: Result): seq<nat> { result.plan.scheduled }
  function Attempted(result: Result): seq<nat> { result.attempt.times }
  function Succeeded(result: Result): bool { result.attempt.succeeded }
}
