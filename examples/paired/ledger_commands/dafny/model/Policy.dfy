module LedgerPolicy {
  datatype Command = Credit(amount: nat) | Debit(amount: nat) | Freeze | Unfreeze
  datatype Account = Account(balance: nat, frozen: bool)
  datatype Reason = Ok | Frozen | Insufficient
  datatype Outcome = Outcome(state: Account, accepted: bool, reason: Reason)

  function Allowed(account: Account, command: Command): bool {
    match command
    case Credit(_) => !account.frozen
    case Debit(amount) => !account.frozen && amount <= account.balance
    case Freeze => true
    case Unfreeze => true
  }

  function Apply(account: Account, command: Command): Outcome
    ensures Apply(account, command).accepted <==> Allowed(account, command)
    ensures Apply(account, command).accepted <==> Apply(account, command).reason == Ok
    ensures !Apply(account, command).accepted ==> Apply(account, command).state == account
    ensures Apply(account, command).state.balance >= 0
    ensures (command.Credit? || command.Debit?) && account.frozen ==>
      !Apply(account, command).accepted && Apply(account, command).reason == Frozen
    ensures command.Freeze? ==>
      Apply(account, command).state == Account(account.balance, true)
    ensures command.Unfreeze? ==>
      Apply(account, command).state == Account(account.balance, false)
  {
    match command
    case Credit(amount) =>
      if account.frozen then Outcome(account, false, Frozen)
      else Outcome(Account(account.balance + amount, false), true, Ok)
    case Debit(amount) =>
      if account.frozen then Outcome(account, false, Frozen)
      else if amount <= account.balance then
        Outcome(Account(account.balance - amount, false), true, Ok)
      else Outcome(account, false, Insufficient)
    case Freeze => Outcome(Account(account.balance, true), true, Ok)
    case Unfreeze => Outcome(Account(account.balance, false), true, Ok)
  }
}
