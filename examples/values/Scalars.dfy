module Scalars {
  function RealArithmetic(a: int, b: int): seq<int>
    requires b != 0
  {
    var x := a as real / b as real;
    [x.Floor, (x + 1.25).Floor, (x - 0.125).Floor,
     (x * -2.5).Floor, (x / 0.5).Floor,
     if x < 0.0 then 1 else 0, if x <= 0.0 then 1 else 0,
     if x > 0.0 then 1 else 0, if x >= 0.0 then 1 else 0,
     if x == a as real / b as real then 1 else 0]
  }

  function Precision(): seq<bool> {
    [0.1 + 0.2 == 0.3,
     123456789012345678901234567890.12345678901234567890 ==
       12345678901234567890123456789012345678901234567890.0 / 100000000000000000000.0,
     1.234567890123456789e50 == 1234567890123456789.0 * 1e32,
     1.234567890123456789e-50 == 1234567890123456789.0 / 1e68,
     0.0 == 0.000000, -3.0 as int == -3]
  }

  function RealIdentity(): real { 2.0 / 6.0 }
  function RealEffects(f: int -> real): real { f(0) + f(1) * f(2) }
  function IntegralCasts(n: int): seq<int> { [(n as real) as int, ((n as real) / 1.0) as int] }

  function Characters(): seq<int> {
    var text := "A\U{1_F680}e\U{301}\n\0";
    [|text|, text[0] as int, text[1] as int, text[2] as int,
      text[3] as int, text[4] as int, text[5] as int,
      if 'A' < 'B' then 1 else 0, if 'A' <= 'A' then 1 else 0,
      if 'B' > 'A' then 1 else 0, if 'B' >= 'B' then 1 else 0,
      if "a" < "ab" then 1 else 0, if "a" < "b" then 1 else 0,
      if "e\U{301}" == "\U{E9}" then 1 else 0,
      |@"A🚀é"|]
  }
  function CharacterCast(n: int): int
    requires 0 <= n < 0x110000 && !(0xD800 <= n < 0xE000)
  { (n as char) as int }
  function CharacterReal(n: int): int
    requires 0 <= n < 0x110000 && !(0xD800 <= n < 0xE000)
  { (((n as real) as char) as real) as int }
  function StringValue(): string { "A🚀é" }
  function Escapes(): string { "\"'\\\t\r\n\0" + @"a""b" }

  function Bits8(a: bv8, b: bv8, k: nat): seq<int>
    requires b != 0 && k <= 8
  {
    [(a+b) as int, (a-b) as int, (a*b) as int, (a/b) as int, (a%b) as int,
     (a&b) as int, (a|b) as int, (a^b) as int, (!a) as int, (-a) as int,
     (a<<k) as int, (a>>k) as int, a.RotateLeft(k) as int, a.RotateRight(k) as int,
     if a<b then 1 else 0, if a<=b then 1 else 0, if a>b then 1 else 0,
     if a>=b then 1 else 0, if a==b then 1 else 0, if a!=b then 1 else 0]
  }
  function Bits130(a: bv130, b: bv130, k: nat): seq<int>
    requires b != 0 && k <= 130
  {
    [(a+b) as int, (a-b) as int, (a*b) as int, (a/b) as int, (a%b) as int,
     (a&b) as int, (a|b) as int, (a^b) as int, (!a) as int, (-a) as int,
     (a<<k) as int, (a>>k) as int, a.RotateLeft(k) as int, a.RotateRight(k) as int,
     if a<b then 1 else 0, if a<=b then 1 else 0, if a>b then 1 else 0,
     if a>=b then 1 else 0, if a==b then 1 else 0, if a!=b then 1 else 0]
  }
  function Widths(): seq<int> {
    var z: bv0 := 0;
    var one: bv1 := 1;
    var wide: bv65 := 0x1FFFFFFFFFFFFFFFF;
    [(z+z) as int, (z-z) as int, (z*z) as int, (!z) as int,
     (z<<0) as int, (z>>0) as int, z.RotateLeft(0) as int, z.RotateRight(0) as int,
     (one+one) as int, (!one) as int, (wide+1) as int, (!wide) as int,
     wide.RotateLeft(65) as int, (wide as bv130) as int,
     ((255 as bv8) as bv130) as int, ((0 as bv130) as bv0) as int]
  }
  function BitsEffects(f: int -> bv8): bv8 { f(0) + f(1) * f(2) }
  function Rotation(value: bv8): nat --> bv8 {
    (n: nat) requires n <= 8 => value.RotateLeft(n)
  }
  function RotationCapture(f: int -> bv8): nat --> bv8 {
    var value := f(0);
    (n: nat) requires n <= 8 => value.RotateRight(n)
  }
  function RotateViaValue(value: bv8, k: nat): bv8
    requires k <= 8
  {
    var rotate := (n: nat) requires n <= 8 => value.RotateLeft(n);
    rotate(k)
  }
  function RotateLeft(n: int): int { n + 7 }
  function UserRotateName(n: int): int { RotateLeft(n) }

  function Ordinals(n: nat, m: nat): seq<int> {
    var a := n as ORDINAL;
    var b := m as ORDINAL;
    [a.Offset, (a+b).Offset, ((a+b)-b).Offset,
     if a.IsNat then 1 else 0, if a.IsLimit then 1 else 0,
     if a.IsSucc then 1 else 0, if a<b then 1 else 0,
     if a<=b then 1 else 0, if a>b then 1 else 0, if a>=b then 1 else 0,
     ((a as real) as ORDINAL) as int]
  }
  function SmallOrdinal(n: nat): seq<int>
    requires n < 256
  {
    var o := ((n as bv8) as char) as ORDINAL;
    [o as int, (o as char) as int, (o as bv8) as int]
  }

  function ScalarCasts(n: nat): seq<int>
    requires n < 256
  {
    var c := n as char;
    var b := n as bv8;
    var r := n as real;
    var o := n as ORDINAL;
    [(c as bv8) as int, ((c as real) as int), (c as ORDINAL) as int,
     ((b as real) as int), (b as ORDINAL) as int,
     (r as bv8) as int, (r as ORDINAL) as int,
     ((o as real) as int), (o as bv8) as int, (o as char) as int]
  }

  function WideCasts(a: bv130): seq<int> {
    [((a as real) as int), (a as ORDINAL) as int, ((a as real) as bv130) as int]
  }

  function Euclidean(a: int, b: int): seq<int>
    requires b != 0
  { [a/b, a%b] }
}
