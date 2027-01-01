module BatchAdmission {
  // Retain one ordered decision per cost, even when an item is skipped.
  datatype Decision = Done(remaining: nat)
                    | Item(cost: nat, accepted: bool, next: Decision)

  ghost function Costs(decision: Decision): seq<nat>
    decreases decision
  {
    match decision
    case Done(_) => []
    case Item(cost, _, next) => [cost] + Costs(next)
  }

  ghost function Spent(decision: Decision): nat
    decreases decision
  {
    match decision
    case Done(_) => 0
    case Item(cost, accepted, next) =>
      (if accepted then cost else 0) + Spent(next)
  }

  function Remaining(decision: Decision): nat
    decreases decision
  {
    match decision
    case Done(remaining) => remaining
    case Item(_, _, next) => Remaining(next)
  }

  function Flags(decision: Decision): seq<bool>
    ensures |Flags(decision)| == |Costs(decision)|
    decreases decision
  {
    match decision
    case Done(_) => []
    case Item(_, accepted, next) => [accepted] + Flags(next)
  }

  // The policy specifies every step, not just an upper bound on spending.
  // In particular, equality admits an item, including zero at zero budget.
  ghost predicate FollowsBudget(decision: Decision, budget: nat)
    decreases decision
  {
    match decision
    case Done(remaining) => remaining == budget
    case Item(cost, accepted, next) =>
      accepted == (cost <= budget) &&
      FollowsBudget(next, if cost <= budget then budget - cost else budget)
  }

  function Admit(budget: nat, costs: seq<nat>): Decision
    ensures Costs(Admit(budget, costs)) == costs
    ensures FollowsBudget(Admit(budget, costs), budget)
    ensures Remaining(Admit(budget, costs)) + Spent(Admit(budget, costs)) == budget
    ensures Remaining(Admit(budget, costs)) <= budget
    ensures |Flags(Admit(budget, costs))| == |costs|
    decreases |costs|
  {
    if |costs| == 0 then Done(budget)
    else if costs[0] <= budget then
      Item(costs[0], true, Admit(budget - costs[0], costs[1..]))
    else
      Item(costs[0], false, Admit(budget, costs[1..]))
  }

  // A total higher-order map is useful at the public integer-sequence ABI.
  function Map<T, U>(f: T -> U, values: seq<T>): seq<U>
    ensures |Map(f, values)| == |values|
    decreases |values|
  {
    if |values| == 0 then []
    else [f(values[0])] + Map(f, values[1..])
  }

  function Observe(budget: nat, costs: seq<nat>): seq<int>
    ensures |Observe(budget, costs)| == |costs| + 1
    ensures 0 <= Observe(budget, costs)[0] <= budget
    ensures Observe(budget, costs)[0] + Spent(Admit(budget, costs)) == budget
  {
    var decision := Admit(budget, costs);
    [Remaining(decision)] + Map((accepted: bool) => if accepted then 1 else 0, Flags(decision))
  }
}
