// Copyright (c) enosar. MIT License.
include "North.dfy"
include "East.dfy"
include "South.dfy"
include "West.dfy"

module CallHeavyRouting {
  import T = CallHeavyTypes
  import F = CallHeavyFactories
  import N = CallHeavyNorth
  import E = CallHeavyEast
  import S = CallHeavySouth
  import W = CallHeavyWest

  function Prepare(value: int, c: T.Context): T.Packet {
    T.Wrap(F.Affine(T.Direction(c.lane), T.LaneCode(c.lane))(value), c)
  }

  function Dispatch(packet: T.Packet): int {
    var c := F.Apply(T.Frame, packet);
    var value := F.Apply(T.Value, packet);
    match c.lane
    case North => N.Run(value, c)
    case East => E.Run(value, c)
    case South => S.Run(value, c)
    case West => W.Run(value, c)
  }

  function Finish(value: int, c: T.Context): int {
    F.Difference(c.bias, T.LaneCode(c.lane))(value)
  }

  function First(value: int, c: T.Context): int {
    Finish(Dispatch(Prepare(value, c)), c)
  }

  function Second(value: int, c: T.Context): int {
    var next := T.Advance(c);
    Finish(Dispatch(Prepare(value, next)), next)
  }
}
