include "Types.dfy"

module AccessRole {
  import opened T = AccessTypes

  function HasGrant(command: T.Command, role: T.Role): bool {
    command == Read || role == Admin || (role == Operator && command == Write)
  }

  function GrantOne(command: T.Command, role: T.Role): T.Decision
    ensures GrantOne(command, role).command == command
    ensures GrantOne(command, role).roleAllowed == HasGrant(command, role)
    ensures GrantOne(command, role).accountAllowed == HasGrant(command, role)
    ensures GrantOne(command, role).allowed == HasGrant(command, role)
    ensures GrantOne(command, role).reason ==
      (if HasGrant(command, role) then Ok else RoleDenied)
  {
    var allowed := HasGrant(command, role);
    Decision(command, allowed, allowed, allowed, if allowed then Ok else RoleDenied)
  }

  function Grant(commands: seq<T.Command>, role: T.Role): seq<T.Decision>
    ensures |Grant(commands, role)| == |commands|
    ensures forall i :: 0 <= i < |commands| ==>
      Grant(commands, role)[i] == GrantOne(commands[i], role)
    decreases |commands|
  {
    if |commands| == 0 then []
    else [GrantOne(commands[0], role)] + Grant(commands[1..], role)
  }
}
