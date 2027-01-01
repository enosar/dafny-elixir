include "Policy.dfy"

module InventoryCommands {
  import opened P = InventoryPolicy

  datatype Trace = Done(stock: P.Stock)
                 | Step(command: P.Command, accepted: bool, after: P.Stock, next: Trace)

  function Decode(codes: seq<int>, quantities: seq<nat>): seq<P.Command>
    requires |codes| == |quantities|
    requires forall i :: 0 <= i < |codes| ==> 0 <= codes[i] < 3
    ensures |Decode(codes, quantities)| == |codes|
    decreases |codes|
  {
    if |codes| == 0 then []
    else [if codes[0] == 0 then P.Reserve(quantities[0])
          else if codes[0] == 1 then P.Release(quantities[0])
          else P.Ship(quantities[0])] + Decode(codes[1..], quantities[1..])
  }

  ghost function Commands(trace: Trace): seq<P.Command>
    decreases trace
  {
    match trace
    case Done(_) => []
    case Step(command, _, _, next) => [command] + Commands(next)
  }

  // This recursive specification fixes order and every acceptance decision.
  // Rejection cannot alter the current state or skip subsequent commands.
  ghost predicate Follows(trace: Trace, stock: P.Stock)
    decreases trace
  {
    match trace
    case Done(finalStock) => finalStock == stock
    case Step(command, accepted, after, next) =>
      accepted == P.Allowed(stock, command) &&
      after == P.Apply(stock, command).stock &&
      (!accepted ==> after == stock) && Follows(next, after)
  }

  ghost predicate Conserves(trace: Trace, total: nat)
    decreases trace
  {
    match trace
    case Done(stock) => P.Total(stock) == total
    case Step(_, _, after, next) => P.Total(after) == total && Conserves(next, total)
  }

  function Execute(commands: seq<P.Command>, stock: nat): Trace
    ensures Commands(Execute(commands, stock)) == commands
    ensures Follows(Execute(commands, stock), P.Stock(stock, 0, 0))
    ensures Conserves(Execute(commands, stock), stock)
  {
    Fold(commands, P.Stock(stock, 0, 0))
  }

  function Fold(commands: seq<P.Command>, stock: P.Stock): Trace
    ensures Commands(Fold(commands, stock)) == commands
    ensures Follows(Fold(commands, stock), stock)
    ensures Conserves(Fold(commands, stock), P.Total(stock))
    decreases |commands|
  {
    if |commands| == 0 then Done(stock)
    else
      var result := P.Apply(stock, commands[0]);
      Step(commands[0], result.accepted, result.stock, Fold(commands[1..], result.stock))
  }
}
