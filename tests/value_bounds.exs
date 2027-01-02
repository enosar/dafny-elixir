defmodule ValueBoundsChecks do
  alias DafnyElixir.M_ValueBounds, as: B
  alias DafnyElixir.Runtime.Enumeration, as: E

  defp assert_equal(actual, expected, label) do
    if actual !== expected, do: raise("#{label}: expected #{inspect(expected)}, got #{inspect(actual)}")
  end

  defp record(value) do
    Process.put(:bounds_events, [value | Process.get(:bounds_events, [])])
  end

  defp events(), do: Process.get(:bounds_events, []) |> Enum.reverse()
  defp reset(), do: Process.put(:bounds_events, [])

  defp argument_error(action) do
    try do
      action.()
      raise "expected ArgumentError"
    rescue
      ArgumentError -> :ok
    end
  end

  def contracts do
    assert_equal(Enum.to_list(E.integer_range(-2, 2)), [-2, -1, 0, 1], "exclusive integer bounds")
    assert_equal(Enum.to_list(E.integer_range(3, 3)), [], "equal bounds")
    assert_equal(Enum.to_list(E.integer_range(9, -3)), [], "reversed bounds")
    huge = Integer.pow(10, 100)
    assert_equal(Enum.to_list(E.integer_range(huge, huge + 2)), [huge, huge + 1], "unbounded integer precision")
    assert_equal(Enum.take(E.chars(true), 2), [0, 1], "Unicode start")
    assert_equal(E.chars(true) |> Stream.drop(0xD7FF) |> Enum.take(3), [0xD7FF, 0xE000, 0xE001], "Unicode surrogate exclusion")
    assert_equal(E.chars(false) |> Stream.drop(0xD7FF) |> Enum.take(3), [0xD7FF, 0xD800, 0xD801], "UTF16 code units")
    assert_equal(Enum.count(E.chars(false)), 0x10000, "UTF16 domain size")
    assert_equal(Enum.count(E.chars(true)), 0x110000 - 0x800, "Unicode domain size")
    assert_equal(Enum.to_list(E.sequence_domain({1, 1, 2}, true)), [1, 1, 2], "sequence multiplicities")
    assert_equal(Enum.to_list(E.sequence_domain({1, 1, 2}, false)), [1, 2], "quantifier unique sequence domain")
    assert_equal(E.multiset_domain({:"$dafny.multiset", %{1 => 3, 2 => 1}}, true) |> Enum.sort(), [1, 1, 1, 2], "multiset multiplicities")
    assert_equal(E.multiset_domain({:"$dafny.multiset", %{1 => 3, 2 => 1}}, false) |> Enum.sort(), [1, 2], "quantifier unique multiset domain")
    assert_equal(E.map_domain(%{1 => 2, 3 => 4}) |> Enum.sort(), [1, 3], "map key domain")
    subsets = E.subsets(MapSet.new([1, 2])) |> MapSet.new()
    assert_equal(subsets, MapSet.new([MapSet.new(), MapSet.new([1]), MapSet.new([2]), MapSet.new([1, 2])]), "powerset domain")
    assert_equal(Enum.to_list(E.subsets(MapSet.new())), [MapSet.new()], "empty powerset")
    # A large powerset can still short-circuit without materializing its members.
    assert_equal(Enum.take(E.subsets(MapSet.new(0..100)), 1), [MapSet.new()], "lazy powerset")
    for action <- [fn -> E.integer_range(false, 3) end, fn -> E.chars(:unicode) end,
                   fn -> E.sequence_domain([1], true) end, fn -> E.set_domain(%{}) end,
                   fn -> E.map_domain(MapSet.new()) end, fn -> E.multiset_domain({1, 2}, false) end,
                   fn -> E.multiset_domain({:"$dafny.multiset", %{1 => 0}}, false) end,
                   fn -> E.multiset_domain({:"$dafny.multiset", %{1 => -2}}, true) end,
                   fn -> E.subsets({1, 2}) end] do
      argument_error(action)
    end

    reset()
    assert_equal(B.df_All(0, 5, fn i -> record(i); i < 2 end), false, "forall result")
    assert_equal(events(), [0, 1, 2], "forall short circuit")
    reset()
    assert_equal(B.df_Any(0, 5, fn i -> record(i); i == 2 end), true, "exists result")
    assert_equal(events(), [0, 1, 2], "exists short circuit")
    reset()
    assert_equal(B.df_All(3, 1, fn _ -> raise "empty predicate" end), true, "empty forall")
    assert_equal(B.df_Any(3, 1, fn _ -> raise "empty predicate" end), false, "empty exists")
    assert_equal(B.df_EmptyRange(0, fn _ -> raise "hoisted range callback" end), true, "range callback scope")
    assert_equal(events(), [], "no empty domain callbacks")

    reset()
    selected = fn i -> record({:range, i}); rem(i, 2) == 0 end
    term = fn i ->
      if rem(i, 2) != 0, do: raise("unselected comprehension term")
      record({:term, i})
      rem(i, 3)
    end
    assert_equal(B.df_Filter(0, 6, selected, term), MapSet.new([0, 1, 2]), "filtered set")
    expected_events = [{:range, 0}, {:term, 0}, {:range, 1}, {:range, 2}, {:term, 2},
                       {:range, 3}, {:range, 4}, {:term, 4}, {:range, 5}]
    assert_equal(events(), expected_events, "range versus term order")
    reset()
    assert_equal(B.df_FilterMap(0, 6, selected, term), %{0 => 0, 2 => 2, 4 => 1}, "filtered map keys and values")
    assert_equal(events(), expected_events, "map range versus term order")
    assert_equal(B.df_Filter(4, 1, fn _ -> raise "empty range" end, fn _ -> raise "empty term" end), MapSet.new(), "reversed comprehension")

    reset()
    assert_equal(B.df_NestedAny(4, fn x, y -> record({x, y}); x == 2 and y == 0 end), true, "dependent quantifier")
    assert_equal(events(), [{1, 0}, {2, 0}], "dependent bound callback order")
    reset()
    assert_equal(B.df_UniqueAny({1, 1, 2, 2}, fn i -> record(i); false end), false, "duplicate quantifier result")
    assert_equal(events(), [1, 2], "duplicate quantifier calls")
    reset()
    try do
      B.df_All(0, 4, fn i -> record(i); if i == 1, do: throw({:bounded_throw, i}), else: true end)
      raise "missing native throw"
    catch
      {:bounded_throw, 1} -> :ok
    end
    assert_equal(events(), [0, 1], "native throw propagation")
    try do
      B.df_Any(0, 3, fn _ -> raise "bounded-native-exception" end)
      raise "missing native exception"
    rescue
      error in RuntimeError -> assert_equal(error.message, "bounded-native-exception", "native exception propagation")
    end
    closures = B.df_Closures(5)
    assert_equal(for(i <- 0..4, do: Map.fetch!(closures, i).(10)), [10, 11, 12, 13, 14], "per-iteration closure capture")
    assert_equal(B.df_DomainsNative({1, 1, 2}, MapSet.new([1, 2, 3]), %{4 => 7, 5 => 7},
      {:"$dafny.multiset", %{6 => 10, 7 => 1}}), {2, 3, 2, 2}, "typed native collection domains")
    assert_equal(B.df_InfiniteResult(), {true, true}, "bounded iset and imap ABI")
    IO.puts("value-bounds-ok")
  end

  defp encode(value) when is_integer(value) or is_boolean(value), do: value
  defp encode(value) when is_tuple(value), do: value |> Tuple.to_list() |> Enum.map(&encode/1)

  def values do
    IO.stream(:stdio, :line)
    |> Enum.each(fn line ->
      request = JSON.decode!(line)
      function = Map.fetch!(%{"Range" => :df_Range, "Generic" => :df_Generic,
        "Dependent" => :df_Dependent, "Shadow" => :df_Shadow, "Collisions" => :df_Collisions,
        "Typed" => :df_Typed, "Domains" => :df_Domains, "InfiniteResult" => :df_InfiniteResult,
        "Characters" => :df_Characters}, request["function"])
      value = apply(B, function, request["args"])
      IO.puts(JSON.encode!(%{id: request["id"], value: encode(value)}))
    end)
  end
end

case System.argv() do
  ["values"] -> ValueBoundsChecks.values()
  [] -> ValueBoundsChecks.contracts()
end
