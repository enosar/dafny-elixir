include "Types.dfy"

module AccessResourceLock {
  import opened T = AccessTypes

  function RestrictOne(decision: T.Decision, locked: bool, owner: bool): T.Decision
    ensures RestrictOne(decision, locked, owner).command == decision.command
    ensures RestrictOne(decision, locked, owner).roleAllowed == decision.roleAllowed
    ensures RestrictOne(decision, locked, owner).accountAllowed == decision.accountAllowed
    ensures RestrictOne(decision, locked, owner).allowed ==
      (decision.allowed && (!locked || owner || decision.command == Read))
    ensures RestrictOne(decision, locked, owner).allowed ==> decision.allowed
    ensures !decision.allowed || !locked || owner || decision.command == Read ==>
      RestrictOne(decision, locked, owner) == decision
    ensures RestrictOne(decision, locked, owner).reason ==
      (if decision.allowed && locked && !owner && decision.command != Read
       then Locked else decision.reason)
  {
    if decision.allowed && locked && !owner && decision.command != Read then
      Decision(decision.command, decision.roleAllowed, decision.accountAllowed, false, Locked)
    else decision
  }

  function Restrict(decisions: seq<T.Decision>, locked: bool, owner: bool): seq<T.Decision>
    ensures |Restrict(decisions, locked, owner)| == |decisions|
    ensures forall i :: 0 <= i < |decisions| ==>
      Restrict(decisions, locked, owner)[i] == RestrictOne(decisions[i], locked, owner)
    ensures forall i :: 0 <= i < |decisions| ==>
      (Restrict(decisions, locked, owner)[i].allowed ==> decisions[i].allowed)
    ensures forall i :: (0 <= i < |decisions| &&
      (!decisions[i].allowed || !locked || owner || decisions[i].command == Read)) ==>
      Restrict(decisions, locked, owner)[i] == decisions[i]
    decreases |decisions|
  {
    if |decisions| == 0 then []
    else [RestrictOne(decisions[0], locked, owner)] +
      Restrict(decisions[1..], locked, owner)
  }
}
