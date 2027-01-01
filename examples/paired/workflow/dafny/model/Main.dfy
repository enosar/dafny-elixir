include "Policy.dfy"

module Workflow {
  import opened P = WorkflowPolicy

  function StateOf(code: int): P.State
    requires 0 <= code < 5
  {
    if code == 0 then P.Queued
    else if code == 1 then P.Running
    else if code == 2 then P.Succeeded
    else if code == 3 then P.Failed
    else P.Cancelled
  }

  function EventOf(code: int): P.Event
    requires 0 <= code < 5
  {
    if code == 0 then P.Start
    else if code == 1 then P.Succeed
    else if code == 2 then P.Fail
    else if code == 3 then P.Retry
    else P.Cancel
  }

  function StateCode(state: P.State): int
    ensures 0 <= StateCode(state) < 5
    ensures StateOf(StateCode(state)) == state
  {
    match state
    case Queued => 0
    case Running => 1
    case Succeeded => 2
    case Failed => 3
    case Cancelled => 4
  }

  function ReasonCode(reason: P.Reason): int
    ensures 0 <= ReasonCode(reason) < 4
  {
    match reason
    case Ok => 0
    case Terminal => 1
    case AttemptsExhausted => 2
    case InvalidTransition => 3
  }

  // The adapter exchanges only finite label codes and integer observations.
  // Every transition decision remains in the imported policy module.
  function Observe(state: int, event: int, attempt: nat, maxAttempts: nat): seq<int>
    requires 0 <= state < 5 && 0 <= event < 5
    requires attempt <= maxAttempts
    ensures |Observe(state, event, attempt, maxAttempts)| == 4
    ensures 0 <= Observe(state, event, attempt, maxAttempts)[0] <= 1
    ensures 0 <= Observe(state, event, attempt, maxAttempts)[1] < 5
    ensures attempt <= Observe(state, event, attempt, maxAttempts)[2] <= maxAttempts
    ensures 0 <= Observe(state, event, attempt, maxAttempts)[3] < 4
    ensures Observe(state, event, attempt, maxAttempts)[0] == 0 ==>
      Observe(state, event, attempt, maxAttempts)[1] == state &&
      Observe(state, event, attempt, maxAttempts)[2] == attempt
    ensures state == 2 || state == 4 ==>
      Observe(state, event, attempt, maxAttempts)[0] == 0 &&
      Observe(state, event, attempt, maxAttempts)[3] == 1
  {
    var result := P.Transition(StateOf(state), EventOf(event), attempt, maxAttempts);
    [if result.accepted then 1 else 0, StateCode(result.state),
     result.attempt, ReasonCode(result.reason)]
  }
}
