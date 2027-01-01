include "Backoff.dfy"
include "Outcome.dfy"

module RetrySchedule {
  import B = RetryBackoff
  import D = RetryDeadline
  import O = RetryOutcome

  // Source-level composition of the same three meaningful generated stages
  // that the Elixir adapter invokes through |>; intermediate data is retained.
  function Evaluate(base: nat, cap: nat, maximum: nat, elapsed: nat,
                    deadline: nat, outcomes: seq<bool>): O.Result
    requires maximum <= 32
    ensures |O.Delays(Evaluate(base, cap, maximum, elapsed, deadline, outcomes))| == maximum
    ensures D.OrderedWithin(O.Scheduled(Evaluate(base, cap, maximum, elapsed, deadline, outcomes)), elapsed, deadline)
    ensures |O.Attempted(Evaluate(base, cap, maximum, elapsed, deadline, outcomes))| <= maximum
  {
    O.Run(D.Build(B.Generate(base, cap, maximum), elapsed, deadline), outcomes)
  }
}
