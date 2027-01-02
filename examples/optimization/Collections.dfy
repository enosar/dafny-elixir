module Collections {
  // Public sequences retain the generated tuple ABI; no map or set types occur.
  function Concat<T>(left: seq<T>, right: seq<T>): seq<T>
    ensures Concat(left, right) == left + right
  { left + right }

  function Prepend<T>(value: T, xs: seq<T>): seq<T>
    ensures Prepend(value, xs) == [value] + xs
  { [value] + xs }

  function Append<T>(xs: seq<T>, value: T): seq<T>
    ensures Append(xs, value) == xs + [value]
  { xs + [value] }

  function Window<T>(xs: seq<T>, first: int, limit: int): seq<T>
    requires 0 <= first <= limit <= |xs|
    ensures Window(xs, first, limit) == xs[first..limit]
  { xs[first..limit] }

  function Tail<T>(xs: seq<T>, first: int): seq<T>
    requires 0 <= first <= |xs|
    ensures Tail(xs, first) == xs[first..]
  { xs[first..] }

  function Contains<T(==)>(xs: seq<T>, value: T): bool
    ensures Contains(xs, value) == (value in xs)
  { value in xs }

  // Intentionally ordinary recursive slice/append, not a host-side baseline.
  function Reverse<T>(xs: seq<T>): seq<T>
    ensures |Reverse(xs)| == |xs|
    decreases |xs|
  { if |xs| == 0 then [] else Reverse(xs[1..]) + [xs[0]] }

  function ContainsEach<T(==)>(xs: seq<T>, queries: seq<T>): seq<bool>
    ensures |ContainsEach(xs, queries)| == |queries|
    decreases |queries|
  {
    if |queries| == 0 then []
    else [queries[0] in xs] + ContainsEach(xs, queries[1..])
  }
}
