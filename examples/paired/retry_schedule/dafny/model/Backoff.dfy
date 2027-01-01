module RetryBackoff {
  // 32 is the explicit scheduling domain, not a verifier/test shortcut.
  // The uncapped base doubles; capping is applied independently at each index.
  ghost predicate FollowsBackoff(delays: seq<nat>, base: nat, cap: nat, count: nat)
    decreases count
  {
    if count == 0 then |delays| == 0
    else |delays| > 0 &&
      delays[0] == (if base < cap then base else cap) &&
      FollowsBackoff(delays[1..], base * 2, cap, count - 1)
  }

  function Generate(base: nat, cap: nat, count: nat): seq<nat>
    requires count <= 32
    ensures |Generate(base, cap, count)| == count
    ensures FollowsBackoff(Generate(base, cap, count), base, cap, count)
    ensures forall i :: 0 <= i < |Generate(base, cap, count)| ==>
      Generate(base, cap, count)[i] <= cap
    decreases count
  {
    if count == 0 then []
    else [if base < cap then base else cap] + Generate(base * 2, cap, count - 1)
  }
}
