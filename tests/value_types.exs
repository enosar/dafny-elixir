defmodule ValueTypesBridge do
  alias DafnyElixir.M_NamedTypes, as: Types
  alias DafnyElixir.M_NamedTypeClients, as: Clients
  alias DafnyElixir.Runtime.Values

  @entries %{
    "Aliases" => :df_Aliases,
    "Nested" => :df_Nested,
    "Numeric" => :df_Numeric,
    "Tuples" => :df_Tuples,
    "GhostDestructure" => :df_GhostDestructure,
    "Native" => :df_Native,
    "NativePreferences" => :df_NativePreferences,
    "NativeExtremes" => :df_NativeExtremes
  }

  defp require!(true, _label), do: :ok
  defp require!(false, label), do: raise("named-type observation failed: " <> label)

  defp argument_error!(function, label) do
    result =
      try do
        function.()
        :accepted
      rescue
        _error in ArgumentError -> :rejected
      end

    require!(result == :rejected, label)
  end

  def abi do
    tag = :"$dafny.tuple"
    require!(Types.df_Unit() === {tag}, "unit tag")
    require!(Types.df_Tuple(7) === {tag, 7, true, {tag}}, "nested tuple ABI")
    require!(Types.df_UpdateTuple(-7) === {tag, -4, true, {tag}}, "tuple update")
    require!(Types.df_BigTuple(10) === {tag, 10, 11, 12, 13, 14, 15, 16, 17, 18}, "arbitrary arity")
    require!(Types.df_GhostTuple(7) === {tag, 7, true}, "interleaved ghost erasure")
    require!(Types.df_GhostTuple(-7) === {tag, -7, false}, "ghost tuple destructor positions")
    require!(Types.df_UpdateGhostTuple(-7) === {tag, -2, true}, "ghost tuple update")
    require!(Types.df_GhostUnit(123) === {tag}, "all-ghost tuple erasure")
    require!(Types.df_AcceptPair({tag, 5, {7, 9}}) === 12, "generic alias native tuple argument")
    require!(Types.df_AliasValue(1_000_000_000_000_000_000_000) === 1_000_000_000_000_000_000_003,
      "nested identity alias argument")
    require!(Types.df_Generic({31, 37}) === 31, "generic subset sequence argument")
    require!(Types.df_ApplyAlias(fn x -> x * 3 end, 7) === 21, "arrow subset native callable")
    require!(Types.df_MakeAlias(5).(7) === 12, "arrow subset result")
    require!(Types.df_Native(-128) === {0, -128, 0, -128, 0, -128, 0, -128}, "signed native bounds")
    require!(Types.df_Native(127) === {255, 127, 255, 127, 255, 127, 255, 127}, "unsigned native bounds")

    for integer <- [-1_000_000_000_000_000_000_000, -1, 0, 1, 1_000_000_000_000_000_000_000] do
      rational = Values.real(integer * 6, 6)
      require!(Types.df_EchoReal(rational) === {:"$dafny.real", integer, 1}, "real newtype representation")
      require!(Types.df_IntegralReal(rational) === integer, "real/newtype/int conversion")
    end

    require!(Types.df_EchoReal(Values.real(6, -8)) === {:"$dafny.real", -3, 4}, "rational newtype erasure")
    argument_error!(fn -> Types.df_IntegralReal(Values.real(1, 2)) end, "nonintegral newtype cast")
    argument_error!(fn -> Types.df_IntegralReal(Values.real(-3, 2)) end, "negative nonintegral cast")
    IO.puts("value-types-abi-ok")
  end

  defp encode(value) when is_integer(value) or is_boolean(value), do: value
  defp encode(value) when is_tuple(value), do: value |> Tuple.to_list() |> Enum.map(&encode/1)

  def catalog do
    actual = apply(DafnyElixir.M_NativeTypeCatalog, :df_Bounds, [])
    expected = {
      -9_007_199_254_740_991,
      9_007_199_254_740_991,
      340_282_366_920_938_463_463_374_607_431_768_211_455,
      -170_141_183_460_469_231_731_687_303_715_884_105_728,
      170_141_183_460_469_231_731_687_303_715_884_105_727
    }
    require!(actual === expected, "128-bit/JS-number native type bounds")
    IO.puts("value-types-catalog-ok")
  end

  def values do
    IO.stream(:stdio, :line)
    |> Enum.each(fn line ->
      request = JSON.decode!(line)
      function = Map.fetch!(@entries, request["function"])
      value = apply(Clients, function, request["args"])
      IO.puts(JSON.encode!(%{id: request["id"], value: encode(value)}))
    end)
  end
end

case System.argv() do
  ["abi"] -> ValueTypesBridge.abi()
  ["catalog"] -> ValueTypesBridge.catalog()
  ["values"] -> ValueTypesBridge.values()
  arguments -> raise("unexpected value-types arguments: #{inspect(arguments)}")
end
