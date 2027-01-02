// Copyright (c) enosar. MIT License.
include "Types.dfy"
include "Factories.dfy"

module CallHeavyWest {
  import T = CallHeavyTypes
  import F = CallHeavyFactories

  function Normalize(value: int, c: T.Context): int {
    F.Reflect(c.bias)(value)
  }

  function Center(value: int, c: T.Context): int {
    F.Scale(2)(value)
  }

  function Reweight(value: int, c: T.Context): int {
    F.Balance(c.position, c.bias)(value)
  }

  function Compensate(value: int, c: T.Context): int {
    F.Sandwich(c.bias, c.position)(value)
  }

  function Reverse(value: int, c: T.Context): int {
    F.IndexShift(-c.position, c.bias)(value)
  }

  function Position(value: int, c: T.Context): int {
    F.Negate()(value)
  }

  function Blend(value: int, c: T.Context): int {
    F.Difference(c.position, c.bias)(value)
  }

  function Balance(value: int, c: T.Context): int {
    F.Blend(c.bias, c.position)(value)
  }

  function Fold(value: int, c: T.Context): int {
    F.Twist(-c.bias, c.position)(value)
  }

  function Sandwich(value: int, c: T.Context): int {
    F.Affine(-1, c.bias + c.position)(value)
  }

  function Compose(value: int, c: T.Context): int {
    F.Around(F.Negate(), F.Shift(c.position), F.Affine(1, c.bias))(value)
  }

  function Settle(value: int, c: T.Context): int {
    var f := F.Select(c.position % 2 == 0, F.Affine(1, c.bias), F.Reflect(-c.position));
    F.Apply(f, F.Choose(c.position % 3 == 0)(value))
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
