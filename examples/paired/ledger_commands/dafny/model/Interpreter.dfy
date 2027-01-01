include "Policy.dfy"

module LedgerInterpreter {
  import opened P = LedgerPolicy

  datatype Trace = Done(finalState: P.Account)
                 | Entry(command: P.Command, before: P.Account, result: P.Outcome, rest: Trace)

  ghost function Commands(trace: Trace): seq<P.Command>
    decreases trace
  {
    match trace
    case Done(_) => []
    case Entry(command, _, _, rest) => [command] + Commands(rest)
  }

  // Every entry records the next command and continues from exactly its outcome.
  // In particular, a rejection does not stop or mutate the remaining execution.
  ghost predicate Follows(trace: Trace, initial: P.Account)
    decreases trace
  {
    match trace
    case Done(finalState) => finalState == initial
    case Entry(command, before, result, rest) =>
      before == initial &&
      result == P.Apply(initial, command) &&
      (result.accepted <==> P.Allowed(initial, command)) &&
      (result.accepted <==> result.reason == P.Ok) &&
      (!result.accepted ==> result.state == initial) &&
      result.state.balance >= 0 &&
      Follows(rest, result.state)
  }

  function Run(initial: P.Account, commands: seq<P.Command>): Trace
    ensures Commands(Run(initial, commands)) == commands
    ensures Follows(Run(initial, commands), initial)
    decreases |commands|
  {
    if |commands| == 0 then Done(initial)
    else
      var result := P.Apply(initial, commands[0]);
      Entry(commands[0], initial, result, Run(result.state, commands[1..]))
  }

  ghost predicate ValidCommand(encoded: seq<int>) {
    |encoded| == 2 && 0 <= encoded[0] < 4 && encoded[1] >= 0 &&
    (encoded[0] >= 2 ==> encoded[1] == 0)
  }

  ghost predicate ValidCommands(encoded: seq<seq<int>>) {
    forall i :: 0 <= i < |encoded| ==> ValidCommand(encoded[i])
  }

  function DecodeCommand(encoded: seq<int>): P.Command
    requires ValidCommand(encoded)
  {
    if encoded[0] == 0 then P.Credit(encoded[1])
    else if encoded[0] == 1 then P.Debit(encoded[1])
    else if encoded[0] == 2 then P.Freeze
    else P.Unfreeze
  }

  function DecodeCommands(encoded: seq<seq<int>>): seq<P.Command>
    requires ValidCommands(encoded)
    ensures |DecodeCommands(encoded)| == |encoded|
    decreases |encoded|
  {
    if |encoded| == 0 then []
    else [DecodeCommand(encoded[0])] + DecodeCommands(encoded[1..])
  }

  function Execute(encoded: seq<seq<int>>, balance: nat, frozen: bool): Trace
    requires ValidCommands(encoded)
    ensures Commands(Execute(encoded, balance, frozen)) == DecodeCommands(encoded)
    ensures |Commands(Execute(encoded, balance, frozen))| == |encoded|
    ensures Follows(Execute(encoded, balance, frozen), P.Account(balance, frozen))
  {
    Run(P.Account(balance, frozen), DecodeCommands(encoded))
  }
}
