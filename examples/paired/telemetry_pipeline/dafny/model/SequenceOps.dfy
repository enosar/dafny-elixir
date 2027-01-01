module TelemetrySequenceOps {
  // A total generic map; calibration supplies a closure from another module.
  function Map<T, U>(values: seq<T>, transform: T -> U): seq<U>
    ensures |Map(values, transform)| == |values|
    ensures forall i :: 0 <= i < |values| ==>
      Map(values, transform)[i] == transform(values[i])
    decreases |values|
  {
    if |values| == 0 then []
    else [transform(values[0])] + Map(values[1..], transform)
  }
}
