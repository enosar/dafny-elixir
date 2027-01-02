defmodule ValueCollectionsChecks do
  alias DafnyElixir.Runtime.Collections, as: C
  alias DafnyElixir.M_ValueCollections, as: V

  @entries ~w(Sets SetSizes Multis MultiRelations Maps MapRelations Nested FiniteInfinite FunctionMaps RealKeys)
  defp encode(value) when is_integer(value) or is_boolean(value), do: value
  defp encode(value) when is_tuple(value), do: value |> Tuple.to_list() |> Enum.map(&encode/1)

  def values do
    Enum.each(IO.stream(:stdio, :line), fn line ->
      request = JSON.decode!(line)
      unless request["function"] in @entries, do: raise("unexpected collection test function")
      name = String.to_existing_atom("df_" <> request["function"])
      value = apply(V, name, request["args"])
      IO.puts(JSON.encode!(%{id: request["id"], value: encode(value)}))
    end)
  end

  defp equal(actual, expected) do
    unless actual === expected, do: raise("collection mismatch: #{inspect(actual)} != #{inspect(expected)}")
  end

  defp invalid(fun) do
    try do
      fun.()
      raise "invalid collection domain was accepted"
    rescue
      ArgumentError -> :ok
    end
  end

  def native do
    s = C.set_from_list([2, 1, 2])
    equal(C.set_equal(s, C.set_from_list([1, 2])), true)
    equal(C.set_cardinality(s), 2)
    equal(C.set_contains(s, 2), true)
    equal(C.set_subset(C.set_from_list([1]), s), true)
    equal(C.set_proper_subset(C.set_from_list([1]), s), true)
    equal(C.set_proper_subset(s, s), false)
    equal(C.set_disjoint(s, C.set_from_list([3])), true)
    equal(C.set_union(s, C.set_from_list([3])), C.set_from_list([1, 2, 3]))
    equal(C.set_intersection(s, C.set_from_list([3])), C.set_from_list([]))
    equal(C.set_difference(s, C.set_from_list([2])), C.set_from_list([1]))

    bag = C.multiset_from_list([1, 2, 1])
    equal(bag, {:"$dafny.multiset", %{1 => 2, 2 => 1}})
    equal(C.multiset_from_seq({1, 2, 1}), bag)
    equal(C.multiset_from_set(s), {:"$dafny.multiset", %{1 => 1, 2 => 1}})
    equal(C.multiset_count(bag, 3), 0)
    equal(C.multiset_contains(bag, 3), false)
    equal(C.multiset_cardinality(bag), 3)
    equal(C.multiset_update(bag, 1, 0), {:"$dafny.multiset", %{2 => 1}})
    equal(C.multiset_update(bag, 3, 0), bag)
    equal(C.multiset_difference(bag, bag), {:"$dafny.multiset", %{}})
    equal(C.multiset_intersection(bag, C.multiset_from_list([1, 1, 1])), {:"$dafny.multiset", %{1 => 2}})
    equal(C.multiset_union(bag, bag), {:"$dafny.multiset", %{1 => 4, 2 => 2}})
    equal(C.multiset_subset(C.multiset_from_list([1]), bag), true)
    equal(C.multiset_proper_subset(bag, bag), false)
    equal(C.multiset_disjoint(bag, C.multiset_from_list([3])), true)
    equal(V.df_Count(bag, 1), 2)
    equal(V.df_UpdateMulti(bag, 1, 0), {:"$dafny.multiset", %{2 => 1}})
    equal(bag, {:"$dafny.multiset", %{1 => 2, 2 => 1}})

    m = C.map_from_pairs([{1, 10}, {2, 20}, {1, 30}])
    equal(m, %{1 => 30, 2 => 20})
    equal(C.map_get(C.map_from_pairs([{1, nil}]), 1), nil)
    equal(C.map_contains(m, 3), false)
    equal(C.map_cardinality(m), 2)
    equal(C.map_keys(m), s)
    equal(C.map_values(%{1 => 7, 2 => 7}), C.set_from_list([7]))
    equal(C.map_items(m), C.set_from_list([{:"$dafny.tuple", 1, 30}, {:"$dafny.tuple", 2, 20}]))
    equal(C.map_merge(m, %{1 => 9}), %{1 => 9, 2 => 20})
    equal(C.map_subtract(m, s), %{})
    equal(C.map_update(m, 3, 9), %{1 => 30, 2 => 20, 3 => 9})
    equal(C.map_equal(m, C.map_from_pairs([{2, 20}, {1, 30}])), true)
    equal(V.df_Lookup(m, 1), 30)
    equal(V.df_UpdateMap(m, 1, 99), %{1 => 99, 2 => 20})
    equal(m, %{1 => 30, 2 => 20})

    parent = self()
    callback = fn value -> send(parent, {:called, value}); value + 3 end
    equal(V.df_CallStored(callback, 7), 10)
    receive do
      {:called, 7} -> :ok
    after
      0 -> raise "stored callback did not run"
    end
    receive do
      {:called, _} -> raise "stored callback ran more than once"
    after
      0 -> :ok
    end
    functions = C.map_from_pairs([{0, callback}])
    equal(C.map_get(C.map_merge(functions, %{1 => callback}), 0), callback)
    receive do
      {:called, _} -> raise "map construction/merge invoked a function value"
    after
      0 -> :ok
    end
    try do
      V.df_CallStored(fn _ -> throw(:collection_callback_exception) end, 7)
      raise "stored callback swallowed exception"
    catch
      :throw, :collection_callback_exception -> :ok
    end

    ordered = fn value -> send(parent, {:operand, value}); value end
    equal(V.df_OperandOrder(ordered), false)
    equal(V.df_DisplayOrder(ordered), %{1 => 3})
    Enum.each([1, 2, 1, 2, 1, 3], fn expected ->
      receive do
        {:operand, actual} -> equal(actual, expected)
      after
        0 -> raise "collection operand evaluation was missing"
      end
    end)
    receive do
      {:operand, _} -> raise "collection operand evaluated more than once"
    after
      0 -> :ok
    end

    invalids = [
      fn -> C.set_from_list({1, 2}) end,
      fn -> C.set_cardinality(%{}) end,
      fn -> C.set_contains([], 1) end,
      fn -> C.set_equal(s, %{}) end,
      fn -> C.set_subset(s, %{}) end,
      fn -> C.set_proper_subset(s, %{}) end,
      fn -> C.set_disjoint(s, %{}) end,
      fn -> C.set_union(s, %{}) end,
      fn -> C.set_intersection(s, %{}) end,
      fn -> C.set_difference(s, %{}) end,
      fn -> C.multiset_from_list({1}) end,
      fn -> C.multiset_from_seq([1]) end,
      fn -> C.multiset_from_set(%{}) end,
      fn -> C.multiset_count(%{}, 1) end,
      fn -> C.multiset_count({:"$dafny.multiset", %{1 => 0}}, 1) end,
      fn -> C.multiset_contains({:"$dafny.multiset", %{1 => -1}}, 1) end,
      fn -> C.multiset_cardinality({:"$dafny.multiset", %{1 => 1.0}}) end,
      fn -> C.multiset_equal(bag, %{}) end,
      fn -> C.multiset_update(bag, 1, -1) end,
      fn -> C.multiset_update(bag, 1, 1.5) end,
      fn -> C.multiset_subset(bag, %{}) end,
      fn -> C.multiset_proper_subset(bag, %{}) end,
      fn -> C.multiset_disjoint(bag, %{}) end,
      fn -> C.multiset_union(bag, %{}) end,
      fn -> C.multiset_intersection(bag, %{}) end,
      fn -> C.multiset_difference(bag, %{}) end,
      fn -> C.map_from_pairs({{1, 2}}) end,
      fn -> C.map_from_pairs([{1, 2}, {3}]) end,
      fn -> C.map_get(m, 3) end,
      fn -> C.map_get(s, 1) end,
      fn -> C.map_cardinality(s) end,
      fn -> C.map_contains(s, 1) end,
      fn -> C.map_update(s, 1, 2) end,
      fn -> C.map_equal(m, s) end,
      fn -> C.map_merge(m, s) end,
      fn -> C.map_subtract(m, %{}) end,
      fn -> C.map_keys(s) end,
      fn -> C.map_values(s) end,
      fn -> C.map_items(s) end,
      fn -> V.df_Lookup(m, 3) end,
      fn -> V.df_Lookup(s, 1) end,
      fn -> V.df_UpdateMap(s, 1, 2) end,
      fn -> V.df_Count(%{}, 1) end,
      fn -> V.df_UpdateMulti(bag, 1, -1) end
    ]
    Enum.each(invalids, &invalid/1)
    IO.puts(JSON.encode!(%{invalid_domains: length(invalids), set_size: C.set_cardinality(s),
      multiset_size: C.multiset_cardinality(bag), original_map_value: C.map_get(m, 1),
      tuple_items: C.set_contains(C.map_items(m), {:"$dafny.tuple", 1, 30}), callback_calls: 1}))
  end
end

if System.argv() == ["values"],
  do: ValueCollectionsChecks.values(),
  else: ValueCollectionsChecks.native()
