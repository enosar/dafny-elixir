include "Types.dfy"

module AccessAccount {
  import opened T = AccessTypes

  function RestrictOne(decision: T.Decision, enabled: bool): T.Decision
    ensures RestrictOne(decision, enabled).command == decision.command
    ensures RestrictOne(decision, enabled).roleAllowed == decision.roleAllowed
    ensures RestrictOne(decision, enabled).accountAllowed == (enabled && decision.allowed)
    ensures RestrictOne(decision, enabled).allowed == (enabled && decision.allowed)
    ensures RestrictOne(decision, enabled).allowed ==> decision.allowed
    ensures RestrictOne(decision, enabled).reason ==
      (if enabled then decision.reason else Disabled)
  {
    Decision(decision.command, decision.roleAllowed, enabled && decision.allowed,
      enabled && decision.allowed, if enabled then decision.reason else Disabled)
  }

  function Restrict(decisions: seq<T.Decision>, enabled: bool): seq<T.Decision>
    ensures |Restrict(decisions, enabled)| == |decisions|
    ensures forall i :: 0 <= i < |decisions| ==>
      Restrict(decisions, enabled)[i] == RestrictOne(decisions[i], enabled)
    ensures forall i :: 0 <= i < |decisions| ==>
      (Restrict(decisions, enabled)[i].allowed ==> decisions[i].allowed)
    ensures !enabled ==> forall i :: 0 <= i < |decisions| ==>
      !Restrict(decisions, enabled)[i].allowed &&
      Restrict(decisions, enabled)[i].reason == Disabled
    decreases |decisions|
  {
    if |decisions| == 0 then []
    else [RestrictOne(decisions[0], enabled)] + Restrict(decisions[1..], enabled)
  }
}
