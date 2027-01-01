module WorkflowPolicy {
  datatype State = Queued | Running | Succeeded | Failed | Cancelled
  datatype Event = Start | Succeed | Fail | Retry | Cancel
  datatype Reason = Ok | Terminal | AttemptsExhausted | InvalidTransition
  datatype Result = Result(accepted: bool, state: State, attempt: nat, reason: Reason)

  function IsTerminal(state: State): bool {
    state == Succeeded || state == Cancelled
  }

  function Reject(state: State, attempt: nat, reason: Reason): Result {
    Result(false, state, attempt, reason)
  }

  // The positive admission condition is independent of the executable match.
  function CanTransition(state: State, event: Event, attempt: nat, maxAttempts: nat): bool {
    (state == Queued && event == Start && attempt < maxAttempts) ||
    (state == Running && (event == Succeed || event == Fail)) ||
    (state == Failed && event == Retry && attempt < maxAttempts) ||
    (!IsTerminal(state) && event == Cancel)
  }

  function Transition(state: State, event: Event, attempt: nat, maxAttempts: nat): Result
    requires attempt <= maxAttempts
    ensures Transition(state, event, attempt, maxAttempts).accepted <==>
      CanTransition(state, event, attempt, maxAttempts)
    ensures !Transition(state, event, attempt, maxAttempts).accepted ==>
      Transition(state, event, attempt, maxAttempts).state == state &&
      Transition(state, event, attempt, maxAttempts).attempt == attempt
    ensures attempt <= Transition(state, event, attempt, maxAttempts).attempt <= maxAttempts
    ensures Transition(state, event, attempt, maxAttempts).attempt <= attempt + 1
    ensures IsTerminal(state) ==>
      !Transition(state, event, attempt, maxAttempts).accepted &&
      Transition(state, event, attempt, maxAttempts).reason == Terminal
    ensures Transition(state, event, attempt, maxAttempts).accepted <==>
      Transition(state, event, attempt, maxAttempts).reason == Ok
  {
    match state
    case Queued =>
      if event == Start then
        if attempt < maxAttempts then Result(true, Running, attempt + 1, Ok)
        else Reject(state, attempt, AttemptsExhausted)
      else if event == Cancel then Result(true, Cancelled, attempt, Ok)
      else Reject(state, attempt, InvalidTransition)
    case Running =>
      if event == Succeed then Result(true, Succeeded, attempt, Ok)
      else if event == Fail then Result(true, Failed, attempt, Ok)
      else if event == Cancel then Result(true, Cancelled, attempt, Ok)
      else Reject(state, attempt, InvalidTransition)
    case Succeeded => Reject(state, attempt, Terminal)
    case Failed =>
      if event == Retry then
        if attempt < maxAttempts then Result(true, Queued, attempt, Ok)
        else Reject(state, attempt, AttemptsExhausted)
      else if event == Cancel then Result(true, Cancelled, attempt, Ok)
      else Reject(state, attempt, InvalidTransition)
    case Cancelled => Reject(state, attempt, Terminal)
  }
}
