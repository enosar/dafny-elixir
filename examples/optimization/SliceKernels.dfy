module SliceKernels {
  function Window<T>(xs: seq<T>, first: int, limit: int): seq<T>
    requires 0 <= first <= limit <= |xs|
    ensures Window(xs, first, limit) == xs[first..limit]
  {
    xs[first..limit]
  }

  function Tail<T>(xs: seq<T>, first: int): seq<T>
    requires 0 <= first <= |xs|
    ensures Tail(xs, first) == xs[first..]
  {
    xs[first..]
  }
}
