defmodule DafnyElixir.Runtime.Collections do
  @moduledoc """
  Finite immutable Dafny collections. Sets/isets use MapSet, maps/imaps use plain
  maps, and multisets use {:\"$dafny.multiset\", positive_counts}. All foreign
  boundary operations check their collection domain; missing map keys raise.
  Keys are already canonical Dafny values (including normalized real numbers).
  """

  defp set!(%MapSet{map: storage} = value) when is_map(storage), do: value
  defp set!(_), do: raise(ArgumentError, "Dafny set must be a MapSet")

  defp map!(value) when is_map(value) and not is_struct(value), do: value
  defp map!(_), do: raise(ArgumentError, "Dafny map must be a plain map")

  defp counts!({:"$dafny.multiset", counts}) when is_map(counts) and not is_struct(counts) do
    if Enum.all?(counts, fn {_, count} -> is_integer(count) and count > 0 end),
      do: counts,
      else: raise(ArgumentError, "Dafny multiset counts must be positive integers")
  end

  defp counts!(_), do: raise(ArgumentError, "Dafny multiset must have the tagged counts ABI")

  def set_from_list(values) when is_list(values), do: MapSet.new(values)
  def set_from_list(_), do: raise(ArgumentError, "Dafny set constructor requires a list")
  def set_cardinality(set), do: MapSet.size(set!(set))
  def set_contains(set, value), do: MapSet.member?(set!(set), value)
  def set_equal(left, right), do: MapSet.equal?(set!(left), set!(right))
  def set_subset(left, right), do: MapSet.subset?(set!(left), set!(right))

  def set_proper_subset(left, right) do
    left = set!(left)
    right = set!(right)
    MapSet.size(left) < MapSet.size(right) and MapSet.subset?(left, right)
  end

  def set_disjoint(left, right), do: MapSet.disjoint?(set!(left), set!(right))
  def set_union(left, right), do: MapSet.union(set!(left), set!(right))
  def set_intersection(left, right), do: MapSet.intersection(set!(left), set!(right))
  def set_difference(left, right), do: MapSet.difference(set!(left), set!(right))

  def multiset_from_list(values) when is_list(values),
    do: {:"$dafny.multiset", Enum.frequencies(values)}

  def multiset_from_list(_), do: raise(ArgumentError, "Dafny multiset constructor requires a list")

  def multiset_from_seq(values) when is_tuple(values),
    do: multiset_from_list(Tuple.to_list(values))

  def multiset_from_seq(_), do: raise(ArgumentError, "Dafny multiset conversion requires a sequence tuple")

  def multiset_from_set(values) do
    {:"$dafny.multiset", Map.new(set!(values), fn value -> {value, 1} end)}
  end

  def multiset_count(multiset, value), do: Map.get(counts!(multiset), value, 0)
  def multiset_contains(multiset, value), do: Map.has_key?(counts!(multiset), value)
  def multiset_cardinality(multiset), do: Enum.reduce(counts!(multiset), 0, fn {_, n}, sum -> sum + n end)
  def multiset_equal(left, right), do: counts!(left) === counts!(right)

  def multiset_update(multiset, value, count) when is_integer(count) and count >= 0 do
    counts = counts!(multiset)
    {:"$dafny.multiset", if(count == 0, do: Map.delete(counts, value), else: Map.put(counts, value, count))}
  end

  def multiset_update(_, _, _), do: raise(ArgumentError, "Dafny multiplicity must be a nonnegative integer")

  defp counts_subset?(left, right),
    do: Enum.all?(left, fn {key, count} -> count <= Map.get(right, key, 0) end)

  def multiset_subset(left, right), do: counts_subset?(counts!(left), counts!(right))

  def multiset_proper_subset(left, right) do
    left = counts!(left)
    right = counts!(right)
    left !== right and counts_subset?(left, right)
  end

  def multiset_disjoint(left, right) do
    left = counts!(left)
    right = counts!(right)
    Enum.all?(left, fn {key, _} -> not Map.has_key?(right, key) end)
  end

  def multiset_union(left, right),
    do: {:"$dafny.multiset", Map.merge(counts!(left), counts!(right), fn _, a, b -> a + b end)}

  def multiset_intersection(left, right) do
    left = counts!(left)
    right = counts!(right)
    {:"$dafny.multiset", Enum.reduce(left, %{}, fn {key, count}, result ->
      keep_positive(result, key, min(count, Map.get(right, key, 0)))
    end)}
  end

  def multiset_difference(left, right) do
    left = counts!(left)
    right = counts!(right)
    {:"$dafny.multiset", Enum.reduce(left, %{}, fn {key, count}, result ->
      keep_positive(result, key, count - Map.get(right, key, 0))
    end)}
  end

  defp keep_positive(result, key, count) when count > 0, do: Map.put(result, key, count)
  defp keep_positive(result, _, _), do: result

  def map_from_pairs(pairs) when is_list(pairs) do
    Enum.reduce(pairs, %{}, fn
      {key, value}, result -> Map.put(result, key, value)
      _, _ -> raise ArgumentError, "Dafny map entries must be key/value pairs"
    end)
  end

  def map_from_pairs(_), do: raise(ArgumentError, "Dafny map constructor requires a list of pairs")
  def map_cardinality(map), do: map_size(map!(map))
  def map_contains(map, key), do: Map.has_key?(map!(map), key)

  def map_get(map, key) do
    case Map.fetch(map!(map), key) do
      {:ok, value} -> value
      :error -> raise ArgumentError, "Dafny map lookup requires a key in the domain"
    end
  end

  def map_update(map, key, value), do: Map.put(map!(map), key, value)
  def map_equal(left, right), do: map!(left) === map!(right)
  def map_merge(left, right), do: Map.merge(map!(left), map!(right))
  def map_subtract(map, keys), do: Map.drop(map!(map), MapSet.to_list(set!(keys)))
  def map_keys(map), do: map |> map!() |> Map.keys() |> MapSet.new()
  def map_values(map), do: map |> map!() |> Map.values() |> MapSet.new()

  def map_items(map),
    do: map |> map!() |> MapSet.new(fn {key, value} -> {:"$dafny.tuple", key, value} end)
end
