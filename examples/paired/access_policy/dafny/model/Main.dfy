include "Role.dfy"
include "Account.dfy"
include "ResourceLock.dfy"

module AccessPolicy {
  import opened T = AccessTypes
  import R = AccessRole
  import A = AccessAccount
  import L = AccessResourceLock

  // The host uses the same three generated stages directly in an Elixir |> chain.
  // This source composition verifies the end-to-end precedence and attenuation.
  function Evaluate(commands: seq<T.Command>, role: T.Role,
    enabled: bool, locked: bool, owner: bool): seq<T.Decision>
    ensures |Evaluate(commands, role, enabled, locked, owner)| == |commands|
    ensures forall i :: 0 <= i < |commands| ==>
      Evaluate(commands, role, enabled, locked, owner)[i].command == commands[i]
    ensures forall i :: 0 <= i < |commands| ==>
      Evaluate(commands, role, enabled, locked, owner)[i].roleAllowed ==
        R.HasGrant(commands[i], role)
    ensures forall i :: 0 <= i < |commands| ==>
      Evaluate(commands, role, enabled, locked, owner)[i].accountAllowed ==
        (enabled && R.HasGrant(commands[i], role))
    ensures forall i :: 0 <= i < |commands| ==>
      Evaluate(commands, role, enabled, locked, owner)[i].allowed ==
        (enabled && R.HasGrant(commands[i], role) && (!locked || owner || commands[i] == Read))
    ensures forall i :: 0 <= i < |commands| ==>
      (Evaluate(commands, role, enabled, locked, owner)[i].allowed ==>
        Evaluate(commands, role, enabled, locked, owner)[i].accountAllowed) &&
      (Evaluate(commands, role, enabled, locked, owner)[i].accountAllowed ==>
        Evaluate(commands, role, enabled, locked, owner)[i].roleAllowed)
    ensures forall i :: 0 <= i < |commands| ==>
      Evaluate(commands, role, enabled, locked, owner)[i].reason ==
        (if !enabled then Disabled
         else if !R.HasGrant(commands[i], role) then RoleDenied
         else if locked && !owner && commands[i] != Read then Locked
         else Ok)
  {
    L.Restrict(A.Restrict(R.Grant(commands, role), enabled), locked, owner)
  }
}
