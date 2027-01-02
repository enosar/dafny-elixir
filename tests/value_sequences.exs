defmodule ValueSequenceChecks do
  alias DafnyElixir.M_ValueSequences, as: S
  alias DafnyElixir.Runtime, as: R

  def equal(actual, expected) do
    unless actual === expected, do: raise("expected #{inspect(expected)}, got #{inspect(actual)}")
  end

  def raises(fun, expected) do
    try do
      fun.()
      raise "expected #{inspect(expected)}"
    rescue
      error -> equal(error.__struct__, expected)
    end
  end

  def record(value) do
    Process.put(:value_sequence_events, [value | Process.get(:value_sequence_events, [])])
    value
  end

  def events, do: Process.get(:value_sequence_events, []) |> Enum.reverse()
  def reset, do: Process.put(:value_sequence_events, [])

  def checks do
    reset()
    initializer = fn index -> record(index); index * 3 end
    equal(S.df_Construct(4, initializer), {0, 3, 6, 9})
    equal(events(), [0, 1, 2, 3])
    reset()
    equal(S.df_Construct(0, fn _ -> raise "unvisited initializer" end), {})
    equal(S.df_Construct(0, nil), {})
    equal(events(), [])

    Process.put(:value_sequence_makers, 0)
    maker = fn ->
      token = Process.get(:value_sequence_makers) + 1
      Process.put(:value_sequence_makers, token)
      record({:maker, token})
      fn index -> record({:index, token, index}); token * 10 + index end
    end
    equal(S.df_Factory(3, maker), {10, 11, 12})
    equal(S.df_Factory(2, maker), {20, 21})
    equal(events(), [{:maker, 1}, {:index, 1, 0}, {:index, 1, 1}, {:index, 1, 2},
      {:maker, 2}, {:index, 2, 0}, {:index, 2, 1}])
    reset()
    equal(S.df_Factory(0, fn -> record(:empty_maker); nil end), {})
    equal(events(), [:empty_maker])

    reset()
    raises(fn -> S.df_Construct(5, fn index ->
      record(index)
      if index == 2, do: raise(ArgumentError, "initializer stopped")
      index
    end) end, ArgumentError)
    equal(events(), [0, 1, 2])
    reset()
    caught = try do
      S.df_Construct(5, fn index -> record(index); if index == 2, do: throw(:stopped); index end)
    catch
      :throw, value -> value
    end
    equal(caught, :stopped)
    equal(events(), [0, 1, 2])
    reset()
    raises(fn -> S.df_Factory(3, fn -> record(:maker_failure); raise ArgumentError end) end, ArgumentError)
    equal(events(), [:maker_failure])
    raises(fn -> S.df_Construct(1, nil) end, BadFunctionError)

    closures = S.df_Saved(5, 100) |> Tuple.to_list()
    equal(Enum.map(closures, & &1.(7)), [107, 108, 109, 110, 111])
    equal(Enum.map(Enum.reverse(closures), & &1.(-3)), [101, 100, 99, 98, 97])
    equal(S.df_Saved(0, 0), {})

    equal(S.df_Prefix({}, {}), true)
    equal(S.df_ProperPrefix({}, {}), false)
    equal(S.df_ProperPrefix({}, {false}), true)
    equal(S.df_Prefix({1}, {1.0}), false)
    equal(S.df_Prefix({false}, {0}), false)
    equal(S.df_Prefix({{1, 2}}, {{1, 2}, {3}}), true)
    equal(S.df_ProperPrefix({1, 2}, {1, 2}), false)
    equal(S.df_Prefix({1, 2, 3}, {1, 2}), false)
    equal(S.df_Prefix({1, 9}, {1, 2, 9}), false)

    for {operation, expected} <- [{&S.df_Membership/2, true}, {&S.df_Nonmembership/2, false}] do
      reset()
      equal(operation.(fn -> record(:element); 2 end, fn -> record(:source); {1, 2} end), expected)
      equal(events(), [:element, :source])
      reset()
      raises(fn -> operation.(fn -> record(:element); raise ArgumentError end,
        fn -> record(:source); {} end) end, ArgumentError)
      equal(events(), [:element])
      reset()
      raises(fn -> operation.(fn -> record(:element); 2 end,
        fn -> record(:source); raise ArgumentError end) end, ArgumentError)
      equal(events(), [:element, :source])
    end

    for bad <- [-1, 1.0, true, nil, {}] do
      reset()
      raises(fn -> R.seq_create(bad, initializer) end, ArgumentError)
      equal(events(), [])
    end
    for {left, right, mode} <- [{[], {}, false}, {{}, [], false}, {{}, {}, nil}, {nil, {}, true}] do
      raises(fn -> R.seq_prefix(left, right, mode) end, ArgumentError)
    end

    values = [7, -3, 0, Integer.pow(10, 100)]
    input = List.to_tuple(values)
    equal(S.df_SetHeads(input), values |> Enum.map(&MapSet.new([&1])) |> List.to_tuple())
    equal(S.df_FilterSetHeads(input), values |> Enum.filter(&(&1 >= 0)) |> Enum.map(&MapSet.new([&1])) |> List.to_tuple())
    equal(S.df_SetHeads({}), {})
    equal(S.df_FilterSetHeads({-9, -1}), {})
    equal(S.df_TotalSetSizes({MapSet.new([1, 2]), MapSet.new(), MapSet.new([3, 4, 5, 6])}), 6)
    equal(S.df_TotalSetSizes({}), 0)
    %{constructed: Tuple.to_list(S.df_Construct(4, initializer)), captured: Enum.map(closures, & &1.(7)),
      strict_prefix: S.df_Prefix({1}, {1.0}), filtered_heads: tuple_size(S.df_FilterSetHeads(input))}
  end

  def decode(value) when is_integer(value) or is_boolean(value), do: value
  def decode(value) when is_list(value), do: value |> Enum.map(&decode/1) |> List.to_tuple()
  def encode(value) when is_integer(value) or is_boolean(value), do: value
  def encode(value) when is_tuple(value), do: value |> Tuple.to_list() |> Enum.map(&encode/1)

  def values do
    allowed = MapSet.new(~w(Build Nested Prefix ProperPrefix Split HeadFacts CountHeadSizes))
    IO.stream(:stdio, :line) |> Enum.each(fn line ->
      request = JSON.decode!(line)
      unless request["module"] == "ValueSequences" and MapSet.member?(allowed, request["function"]),
        do: raise("unknown value sequence entrypoint")
      result = apply(S, String.to_existing_atom("df_" <> request["function"]), Enum.map(request["args"], &decode/1))
      IO.puts(JSON.encode!(%{id: request["id"], value: encode(result)}))
    end)
  end
end

case System.argv() do
  ["values"] -> ValueSequenceChecks.values()
  [] -> IO.puts(JSON.encode!(ValueSequenceChecks.checks()))
end
