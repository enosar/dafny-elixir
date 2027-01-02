// Representative call fixtures: no production compiler changes.
module OpportunityCallDispatchFixtures {
  function Leaf(x: int): int { x + 1 }
  function Wrapper(x: int): int { Leaf(x) }

  function DirectCounter(remaining: nat, value: int): int
    decreases remaining
  {
    if remaining == 0 then value
    else DirectCounter(remaining - 1, Leaf(value))
  }

  function WrapperCounter(remaining: nat, value: int): int
    decreases remaining
  {
    if remaining == 0 then value
    else WrapperCounter(remaining - 1, Wrapper(value))
  }
}

module OpportunityStaticChainFixtures {
  function Step01(x: int): int { x + 1 }
  function Step02(x: int): int { Step01(x) + 1 }
  function Step03(x: int): int { Step02(x) + 1 }
  function Step04(x: int): int { Step03(x) + 1 }
  function Step05(x: int): int { Step04(x) + 1 }
  function Step06(x: int): int { Step05(x) + 1 }
  function Step07(x: int): int { Step06(x) + 1 }
  function Step08(x: int): int { Step07(x) + 1 }
  function Step09(x: int): int { Step08(x) + 1 }
  function Step10(x: int): int { Step09(x) + 1 }
  function Step11(x: int): int { Step10(x) + 1 }
  function Step12(x: int): int { Step11(x) + 1 }
  function Step13(x: int): int { Step12(x) + 1 }
  function Step14(x: int): int { Step13(x) + 1 }
  function Step15(x: int): int { Step14(x) + 1 }
  function Step16(x: int): int { Step15(x) + 1 }
  function Step17(x: int): int { Step16(x) + 1 }
  function Step18(x: int): int { Step17(x) + 1 }
  function Step19(x: int): int { Step18(x) + 1 }
  function Step20(x: int): int { Step19(x) + 1 }
  function Step21(x: int): int { Step20(x) + 1 }
  function Step22(x: int): int { Step21(x) + 1 }
  function Step23(x: int): int { Step22(x) + 1 }
  function Step24(x: int): int { Step23(x) + 1 }
  function Step25(x: int): int { Step24(x) + 1 }
  function Step26(x: int): int { Step25(x) + 1 }
  function Step27(x: int): int { Step26(x) + 1 }
  function Step28(x: int): int { Step27(x) + 1 }
  function Step29(x: int): int { Step28(x) + 1 }
  function Step30(x: int): int { Step29(x) + 1 }
  function Step31(x: int): int { Step30(x) + 1 }
  function Step32(x: int): int { Step31(x) + 1 }
}

module OpportunityHigherOrderCallFixtures {
  function Increment(x: int): int { x + 1 }
  function Apply(f: int -> int, x: int): int { f(x) }
  function KnownApply(x: int): int { Apply(Increment, x) }
  function DirectKnown(x: int): int { Increment(x) }
  function Make(offset: int): int -> int { (x: int) => x + offset }
  function CapturedApply(x: int, offset: int): int { Apply(Make(offset), x) }

  // Compose creates a real environment containing both supplied function values.
  function Compose(f: int -> int, g: int -> int): int -> int {
    (x: int) => g(f(x))
  }

  function MapCompose(xs: seq<int>, f: int -> int, g: int -> int): seq<int>
    decreases |xs|
  {
    if |xs| == 0 then []
    else [Compose(f, g)(xs[0])] + MapCompose(xs[1..], f, g)
  }

  function First(first: int, second: int): int { first }
  function EvaluateIgnored(f: int -> int, g: int -> int): int {
    First(f(1), g(2))
  }
}
