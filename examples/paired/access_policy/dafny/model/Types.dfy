module AccessTypes {
  datatype Role = Viewer | Operator | Admin
  datatype Command = Read | Write | Delete
  datatype Reason = Ok | RoleDenied | Disabled | Locked
  // Intermediate permissions remain available after subsequent restrictions.
  datatype Decision = Decision(command: Command, roleAllowed: bool,
    accountAllowed: bool, allowed: bool, reason: Reason)
}
