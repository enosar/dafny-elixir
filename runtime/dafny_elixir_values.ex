defmodule DafnyElixir.Runtime.Values do
  @moduledoc false
  import Bitwise

  # A single canonical representation is essential for equality inside collections.
  def real(numerator, denominator) when is_integer(numerator) and is_integer(denominator) and denominator != 0 do
    sign = if denominator < 0, do: -1, else: 1
    gcd = Integer.gcd(numerator, denominator)
    {:"$dafny.real", div(sign * numerator, gcd), div(sign * denominator, gcd)}
  end
  def real(_, _), do: raise(ArgumentError, "invalid rational numerator or denominator")

  def real_add({:"$dafny.real", a, b}, {:"$dafny.real", c, d}), do: real(a * d + c * b, b * d)
  def real_sub({:"$dafny.real", a, b}, {:"$dafny.real", c, d}), do: real(a * d - c * b, b * d)
  def real_mul({:"$dafny.real", a, b}, {:"$dafny.real", c, d}), do: real(a * c, b * d)
  def real_div({:"$dafny.real", a, b}, {:"$dafny.real", c, d}), do: real(a * d, b * c)
  def real_lt({:"$dafny.real", a, b}, {:"$dafny.real", c, d}), do: a * d < c * b
  def real_le({:"$dafny.real", a, b}, {:"$dafny.real", c, d}), do: a * d <= c * b
  def real_gt({:"$dafny.real", a, b}, {:"$dafny.real", c, d}), do: a * d > c * b
  def real_ge({:"$dafny.real", a, b}, {:"$dafny.real", c, d}), do: a * d >= c * b
  def real_floor({:"$dafny.real", n, d}) when is_integer(n) and is_integer(d) and d > 0 do
    quotient = div(n, d)
    if rem(n, d) < 0, do: quotient - 1, else: quotient
  end
  # Dafny requires a conversion to an integer-based type to have no fractional part.
  def real_to_int({:"$dafny.real", n, 1}) when is_integer(n), do: n
  def real_to_int(_), do: raise(ArgumentError, "real conversion requires an integral value")

  def char(value, true) when is_integer(value) and value >= 0 and value < 0x110000 and
      (value < 0xD800 or value >= 0xE000), do: value
  def char(value, false) when is_integer(value) and value >= 0 and value < 0x10000, do: value
  def char(_, _), do: raise(ArgumentError, "character outside the configured character domain")

  def bv(value, width) when is_integer(value) and is_integer(width) and width >= 0,
    do: band(value, mask(width))
  def bv_cast(value, width) when is_integer(value) and is_integer(width) and width >= 0 and value >= 0 do
    if value <= mask(width), do: value, else: raise(ArgumentError, "bitvector conversion out of range")
  end
  def bv_cast(_, _), do: raise(ArgumentError, "bitvector conversion out of range")
  defp mask(width), do: bsl(1, width) - 1

  def bv_add(a, b, width), do: bv(a + b, width)
  def bv_sub(a, b, width), do: bv(a - b, width)
  def bv_mul(a, b, width), do: bv(a * b, width)
  def bv_div(a, b, width), do: bv(div(a, b), width)
  def bv_mod(a, b, width), do: bv(rem(a, b), width)
  def bv_and(a, b, width), do: bv(band(a, b), width)
  def bv_or(a, b, width), do: bv(bor(a, b), width)
  def bv_xor(a, b, width), do: bv(bxor(a, b), width)
  def bv_not(value, width), do: bv(bnot(value), width)

  defp shift_count(count, width) when is_integer(count) and count >= 0 and count <= width, do: count
  defp shift_count(_, _), do: raise(ArgumentError, "bitvector shift or rotation count out of range")
  def bv_shl(value, count, width), do: bv(bsl(value, shift_count(count, width)), width)
  def bv_shr(value, count, width), do: bv(bsr(value, shift_count(count, width)), width)
  def bv_rotate_left(value, count, width) do
    count = shift_count(count, width)
    bv(bor(bsl(value, count), bsr(value, width - count)), width)
  end
  def bv_rotate_right(value, count, width) do
    count = shift_count(count, width)
    bv(bor(bsr(value, count), bsl(value, width - count)), width)
  end

  # As in Dafny's compilable runtimes, every executable ordinal is a natural.
  # In particular, zero is a limit ordinal; this does not construct omega.
  def ordinal(value) when is_integer(value) and value >= 0, do: value
  def ordinal(_), do: raise(ArgumentError, "compiled ordinal must be a natural number")
  def ordinal_is_nat(value), do: ordinal(value) >= 0
  def ordinal_is_limit(value), do: ordinal(value) == 0
  def ordinal_is_succ(value), do: ordinal(value) > 0
  def ordinal_sub(left, right), do: ordinal(ordinal(left) - ordinal(right))
end
