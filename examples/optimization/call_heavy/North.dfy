// Copyright (c) enosar. MIT License.
include "Types.dfy"
include "Factories.dfy"

module CallHeavyNorth {
  import T = CallHeavyTypes
  import F = CallHeavyFactories

  function Normalize(value: int, c: T.Context): int {
    F.Compose((frame: T.Context) => frame.bias, F.Shift(value))(c)
  }

  function Center(value: int, c: T.Context): int {
    F.Reflect(c.position)(value)
  }

  function Reweight(value: int, c: T.Context): int {
    F.Scale(2)(value)
  }

  function Compensate(value: int, c: T.Context): int {
    F.Difference(c.bias, c.position)(value)
  }

  function Reverse(value: int, c: T.Context): int {
    F.Negate()(value)
  }

  function Position(value: int, c: T.Context): int {
    F.IndexShift(c.position, c.bias)(value)
  }

  function Blend(value: int, c: T.Context): int {
    F.Blend(c.bias, 3)(value)
  }

  function Balance(value: int, c: T.Context): int {
    F.Balance(c.position, c.bias)(value)
  }

  function Fold(value: int, c: T.Context): int {
    F.Twist(c.bias, c.position)(value)
  }

  function Sandwich(value: int, c: T.Context): int {
    F.Sandwich(c.bias, c.position)(value)
  }

  function Compose(value: int, c: T.Context): int {
    F.Compose(F.Shift(c.position), F.Affine(-1, c.bias))(value)
  }

  function Settle(value: int, c: T.Context): int {
    var f := F.Select(c.position % 2 == 0, F.Shift(c.bias), F.Reflect(c.position));
    F.Apply(f, value)
  }

  function Run(value: int, c: T.Context): int {
    var stage1 := Normalize(value, c);
    var stage2 := Center(stage1, c);
    var stage3 := Reweight(stage2, c);
    var stage4 := Compensate(stage3, c);
    var stage5 := Reverse(stage4, c);
    var stage6 := Position(stage5, c);
    var stage7 := Blend(stage6, c);
    var stage8 := Balance(stage7, c);
    var stage9 := Fold(stage8, c);
    var stage10 := Sandwich(stage9, c);
    var stage11 := Compose(stage10, c);
    Settle(stage11, c)
  }
}
