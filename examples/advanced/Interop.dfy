module Policies {
  function Accept(n: int): bool { 0 <= n && n <= 10 }
  function Make(n: int): int -> int { (x: int) => n + x }
  function Consume(f: int -> int, n: int): int { f(n) + 1 }
}

module Foreign {
  datatype Packet = Packet(value: int, valid: bool)
  function {:extern "AdvancedNative.Adapter", "offset"} Offset(x: int): int
  function {:extern "AdvancedNative.Adapter", "twice"} Twice(x: int): int
  function {:extern "AdvancedNative.Adapter", "consume"} Consume(f: int -> int, n: int): int
  function {:extern "AdvancedNative.Adapter", "produce"} Produce(n: int): int -> int
  function {:extern "AdvancedNative.Adapter", "reverse"} Reverse(xs: seq<int>): seq<int>
    ensures |Reverse(xs)| == |xs|
  function {:extern "AdvancedNative.Adapter", "packet"} Wrap(n: int): Packet
  function {:extern "AdvancedNative.Adapter", "with_ghost"} Ghost(x: int, ghost proof: int): int
  function {:extern ":erlang", "abs"} ErlangAbs(x: int): int
  function {:extern "AdvancedNative.Adapter", "explode"} Explode(n: int): int
  function Observe(n: int): seq<int> {
    var p := Wrap(n);
    var f := Produce(n);
    var reverse := Reverse([n, n + 1, n + 2]);
    [Offset(n), Twice(n), Consume((x: int) => x + n, 4),
     f(5), reverse[0], reverse[2], p.value,
     if p.valid then 1 else 0, Ghost(n, 0), ErlangAbs(n)]
  }
  function Capture(n: int): int {
    var f := Offset;
    f(n)
  }
}
