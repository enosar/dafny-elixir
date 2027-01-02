defmodule ValueScalarChecks do
  alias DafnyElixir.M_Scalars, as: S
  alias DafnyElixir.Runtime.Values, as: V

  def equal(actual, expected, label) do
    unless actual === expected, do: raise("#{label}: expected #{inspect(expected)}, got #{inspect(actual)}")
  end

  def raises(fun, exception) do
    caught = try do
      fun.()
      nil
    rescue
      error -> error.__struct__
    end
    equal(caught, exception, "invalid scalar domain")
  end

  def event(tag, value) do
    Process.put(:scalar_events, [tag | Process.get(:scalar_events, [])])
    value
  end
  def events, do: Enum.reverse(Process.get(:scalar_events, []))
  def reset, do: Process.put(:scalar_events, [])

  def abi do
    huge = Integer.pow(10, 150)
    equal(S.df_RealIdentity(), {:"$dafny.real", 1, 3}, "canonical generated rational")
    equal(V.real(0, -huge), {:"$dafny.real", 0, 1}, "canonical zero")
    equal(V.real(-6, -18), V.real(1, 3), "canonical signs and gcd")
    equal(MapSet.size(MapSet.new([V.real(1, 3), V.real(2, 6), S.df_RealIdentity()])), 1, "rational equal set keys")
    equal(map_size(Map.new([{V.real(1, 3), 1}, {V.real(2, 6), 2}])), 1, "rational equal map keys")
    equal(V.real_floor(V.real(-huge - 1, huge)), -2, "negative exact floor")
    equal(V.real_to_int(V.real(-huge * 3, 3)), -huge, "negative integral cast")
    equal(S.df_StringValue(), {65, 0x1F680, 101, 0x301}, "Unicode sequence is not grapheme normalized")
    equal(S.df_Escapes(), {34, 39, 92, 9, 13, 10, 0, 97, 34, 98}, "Dafny escape decoding")
    for value <- [0, 0xD7FF, 0xE000, 0x10FFFF] do
      equal(S.df_CharacterCast(value), value, "Unicode character boundary")
    end
    for value <- [-1, 0xD800, 0xDFFF, 0x110000] do
      raises(fn -> S.df_CharacterCast(value) end, ArgumentError)
    end
    equal(V.char(0xD800, false), 0xD800, "legacy surrogate code unit")
    raises(fn -> V.char(0x10000, false) end, ArgumentError)
    raises(fn -> V.real(1, 0) end, ArgumentError)
    raises(fn -> V.real_to_int(V.real(-3, 2)) end, ArgumentError)
    raises(fn -> V.real_div(V.real(1, 2), V.real(0, 1)) end, ArgumentError)
    raises(fn -> V.bv_cast(-1, 8) end, ArgumentError)
    raises(fn -> V.bv_cast(256, 8) end, ArgumentError)
    raises(fn -> V.bv_cast(1, 0) end, ArgumentError)
    for helper <- [:bv_shl, :bv_shr, :bv_rotate_left, :bv_rotate_right], count <- [-1, 9] do
      raises(fn -> apply(V, helper, [1, count, 8]) end, ArgumentError)
    end
    raises(fn -> V.bv_div(1, 0, 8) end, ArithmeticError)
    raises(fn -> V.ordinal(-1) end, ArgumentError)
    raises(fn -> V.ordinal_sub(0, 1) end, ArgumentError)
    equal(V.ordinal_is_limit(0), true, "ordinal zero is limit")
    equal(V.ordinal_is_nat(huge), true, "all compilable ordinals are natural")

    reset()
    result = S.df_RealEffects(fn n -> event(n, V.real(n + 1, n + 2)) end)
    equal(result, V.real(1, 1), "rational callback arithmetic")
    equal(events(), [0, 1, 2], "rational operands execute once in order")
    reset()
    equal(S.df_BitsEffects(fn n -> event(n, 200 + n) end), 98, "modular callback arithmetic")
    equal(events(), [0, 1, 2], "bitvector operands execute once in order")
    reset()
    rotate = S.df_RotationCapture(fn n -> event(n, 129) end)
    equal(events(), [0], "rotation receiver evaluated at capture")
    equal(rotate.(1), 192, "first-class rotate right")
    equal(rotate.(8), 129, "rotation by full width")
    equal(events(), [0], "captured receiver is not reevaluated")
    equal(S.df_Rotation(129).(1), 3, "first-class rotate left")
    equal(S.df_RotateViaValue(129, 1), 3, "compiled first-class rotation application")
    equal(S.df_UserRotateName(5), 12, "user RotateLeft is not a builtin")
    IO.puts("value-scalars-abi-ok")
  end

  def legacy do
    alias DafnyElixir.M_LegacyScalars, as: L
    equal(L.df_Units(), {4, 65, 0xD83D, 0xDE80, 0xD800}, "legacy UTF16 units including isolated surrogate")
    equal(L.df_Cast(0xDFFF), 0xDFFF, "legacy character cast")
    raises(fn -> L.df_Cast(0x10000) end, ArgumentError)
    IO.puts("value-scalars-legacy-ok")
  end

  def decode(value) when is_list(value), do: value |> Enum.map(&decode/1) |> List.to_tuple()
  def decode(value), do: value
  def encode(value) when is_tuple(value), do: value |> Tuple.to_list() |> Enum.map(&encode/1)
  def encode(value), do: value
  def values do
    for line <- IO.stream(:stdio, :line) do
      row = :json.decode(line)
      function = String.to_existing_atom("df_" <> row["function"])
      value = apply(S, function, Enum.map(row["args"], &decode/1))
      IO.puts(:json.encode(%{"id" => row["id"], "value" => encode(value)}))
    end
  end
end

case System.argv() do
  ["values"] -> ValueScalarChecks.values()
  ["legacy"] -> ValueScalarChecks.legacy()
  [] -> ValueScalarChecks.abi()
end
