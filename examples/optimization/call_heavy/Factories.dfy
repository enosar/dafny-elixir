// Copyright (c) enosar. MIT License.
module CallHeavyFactories {
  function Affine(factor: int, shift: int): int -> int { (value: int) => factor * value + shift }
  function Shift(shift: int): int -> int { (value: int) => value + shift }
  function Reflect(pivot: int): int -> int { (value: int) => pivot - value }
  function Difference(left: int, right: int): int -> int { (value: int) => value + left - right }
  function Blend(left: int, right: int): int -> int { (value: int) => 2 * value + left - right }
  function Negate(): int -> int { (value: int) => -value }
  function IndexShift(position: int, bias: int): int -> int { (value: int) => value + position - bias }
  function Balance(debit: int, credit: int): int -> int { (value: int) => value - debit + credit }
  function Scale(factor: int): int -> int { (value: int) => factor * value }
  function Twist(left: int, right: int): int -> int { (value: int) => left - value + right }
  function Sandwich(before: int, after: int): int -> int { (value: int) => (value + before) * 2 - after }
  function Choose(positive: bool): int -> int { (value: int) => if positive then value else -value }

  function Compose<T, U, V>(before: T -> U, after: U -> V): T -> V {
    (value: T) => after(before(value))
  }
  function Around(before: int -> int, core: int -> int, after: int -> int): int -> int {
    (value: int) => after(core(before(value)))
  }

  // A conditional factory and an escaping function parameter deliberately retain
  // the ordinary closure/dynamic-call path alongside immediately applied makers.
  function Select(positive: bool, yes: int -> int, no: int -> int): int -> int {
    if positive then yes else no
  }
  function Apply<T, U>(f: T -> U, value: T): U { f(value) }
}
