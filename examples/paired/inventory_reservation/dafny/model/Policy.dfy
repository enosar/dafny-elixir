module InventoryPolicy {
  datatype Stock = Stock(available: nat, reserved: nat, shipped: nat)
  datatype Command = Reserve(quantity: nat) | Release(quantity: nat) | Ship(quantity: nat)
  datatype Result = Result(accepted: bool, stock: Stock)

  function Total(stock: Stock): nat {
    stock.available + stock.reserved + stock.shipped
  }

  function Allowed(stock: Stock, command: Command): bool {
    match command
    case Reserve(quantity) => quantity <= stock.available
    case Release(quantity) => quantity <= stock.reserved
    case Ship(quantity) => quantity <= stock.reserved
  }

  // Both successful transfers and rejected commands conserve all inventory.
  function Apply(stock: Stock, command: Command): Result
    ensures Apply(stock, command).accepted == Allowed(stock, command)
    ensures Total(Apply(stock, command).stock) == Total(stock)
    ensures !Apply(stock, command).accepted ==> Apply(stock, command).stock == stock
  {
    match command
    case Reserve(quantity) =>
      if quantity <= stock.available then
        Result(true, Stock(stock.available - quantity, stock.reserved + quantity, stock.shipped))
      else Result(false, stock)
    case Release(quantity) =>
      if quantity <= stock.reserved then
        Result(true, Stock(stock.available + quantity, stock.reserved - quantity, stock.shipped))
      else Result(false, stock)
    case Ship(quantity) =>
      if quantity <= stock.reserved then
        Result(true, Stock(stock.available, stock.reserved - quantity, stock.shipped + quantity))
      else Result(false, stock)
  }
}
