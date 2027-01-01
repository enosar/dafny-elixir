include "SequenceOps.dfy"

module TelemetryCalibration {
  import S = TelemetrySequenceOps

  // The stage packet retains observations without recomputing prior stages.
  // Slot 0 is calibrated; filtering and summary append their own observations.
  function Calibrate(values: seq<int>, offset: int, scale: int): seq<seq<int>>
    ensures |Calibrate(values, offset, scale)| == 1
    ensures |Calibrate(values, offset, scale)[0]| == |values|
    ensures forall i :: 0 <= i < |values| ==>
      Calibrate(values, offset, scale)[0][i] == (values[i] + offset) * scale
  {
    [S.Map(values, (value: int) => (value + offset) * scale)]
  }
}
