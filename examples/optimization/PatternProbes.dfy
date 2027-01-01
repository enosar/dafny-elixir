module PatternProbes {
  datatype Choice = C0 | C1 | C2 | C3 | C4 | C5 | C6 | C7
  datatype Wide = Wide(a: int, b: int, c: int, d: int,
                       e: int, f: int, g: int, h: int)
  datatype Shape = Empty | Leaf(value: int) | Pair(left: Shape, right: Shape)

  function Dispatch(choice: Choice): int {
    match choice
    case C0 => 17
    case C1 => -3
    case C2 => 41
    case C3 => 0
    case C4 => 99
    case C5 => -27
    case C6 => 8
    case C7 => 63
  }

  function Checksum(r: Wide): int {
    r.a + 2 * r.b + 3 * r.c + 4 * r.d +
    5 * r.e + 6 * r.f + 7 * r.g + 8 * r.h + r.a - r.h
  }

  function Nested(shape: Shape): int {
    match shape
    case Empty => 0
    case Leaf(x) => x * 3 - 1
    case Pair(Leaf(x), Leaf(y)) => x * 101 + y * 7 + 11
    case Pair(Leaf(x), _) => x * 13 + 17
    case Pair(_, Leaf(y)) => y * 19 + 23
    case Pair(Empty, Empty) => 29
    case Pair(Empty, _) => 31
    case Pair(_, Empty) => 37
    case Pair(_, _) => 41
  }

  function SmallLet(x: int, y: int): int {
    var sum := x + y;
    var f := (z: int) => sum * 3 + z;
    f(sum) - y
  }

  function Make(x: int, y: int): Wide {
    Wide(x, y, x + 1, y + 1, x - 1, y - 1, x + y, x - y)
  }

  function ReadFirst(r: Wide): int { r.a }
  function ConstructRead(x: int, y: int): int { ReadFirst(Make(x, y)) }

  // Foreign callbacks used by semantics/0 must still run, including unused fields.
  function ReadFromCallbacks(first: int -> int, unused: int -> int, x: int): int {
    ReadFirst(Wide(first(x), unused(x), 0, 0, 0, 0, 0, 0))
  }

  function UnusedLet(first: int -> int, unused: int -> int, x: int): int {
    var keep := first(x);
    var ignored := unused(x);
    keep
  }
}
