include "Interpreter.dfy"

module LedgerReport {
  import opened I = LedgerInterpreter
  import opened P = LedgerPolicy

  function BoolCode(value: bool): int
    ensures 0 <= BoolCode(value) <= 1
    ensures (BoolCode(value) == 1) == value
  {
    if value then 1 else 0
  }

  function ReasonCode(reason: P.Reason): int
    ensures 0 <= ReasonCode(reason) < 3
    ensures (ReasonCode(reason) == 0) <==> reason == P.Ok
  {
    match reason
    case Ok => 0
    case Frozen => 1
    case Insufficient => 2
  }

  function Final(trace: I.Trace): P.Account
    decreases trace
  {
    match trace
    case Done(finalState) => finalState
    case Entry(_, _, _, rest) => Final(rest)
  }

  // The report traverses every outcome, retaining all decisions and snapshots.
  function Rows(trace: I.Trace): seq<seq<int>>
    ensures |Rows(trace)| == |I.Commands(trace)|
    ensures forall i :: 0 <= i < |Rows(trace)| ==>
      |Rows(trace)[i]| == 4 &&
      0 <= Rows(trace)[i][0] <= 1 &&
      0 <= Rows(trace)[i][1] < 3 &&
      Rows(trace)[i][2] >= 0 &&
      0 <= Rows(trace)[i][3] <= 1
    decreases trace
  {
    match trace
    case Done(_) => []
    case Entry(_, _, result, rest) =>
      [[BoolCode(result.accepted), ReasonCode(result.reason),
        result.state.balance, BoolCode(result.state.frozen)]] + Rows(rest)
  }

  // Header: final balance/frozen. Subsequent rows: accepted/reason/balance/frozen.
  function Observe(trace: I.Trace): seq<seq<int>>
    ensures |Observe(trace)| == |I.Commands(trace)| + 1
    ensures Observe(trace)[0] == [Final(trace).balance, BoolCode(Final(trace).frozen)]
    ensures Observe(trace)[1..] == Rows(trace)
    ensures Observe(trace)[0][0] >= 0
  {
    var finalState := Final(trace);
    [[finalState.balance, BoolCode(finalState.frozen)]] + Rows(trace)
  }
}
