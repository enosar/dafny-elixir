defmodule DafnyElixir.Runtime.Enumeration do
  @moduledoc false
  import Bitwise, only: [<<<: 2, >>>: 2, &&&: 2]

  # The upper endpoint is exclusive. Elixir's descending ranges are not empty,
  # so a stream with an explicit stop condition is required for reversed bounds.
  def integer_range(first, limit) when is_integer(first) and is_integer(limit) do
    Stream.unfold(first, fn current ->
      if current < limit, do: {current, current + 1}, else: nil
    end)
  end

  def integer_range(_, _),
    do: raise(ArgumentError, "Dafny bounded integer endpoints must be integers")

  def chars(true) do
    Stream.concat(integer_range(0, 0xD800), integer_range(0xE000, 0x110000))
  end

  def chars(false), do: integer_range(0, 0x10000)
  def chars(_), do: raise(ArgumentError, "Dafny character mode must be boolean")

  # Domain selection is supplied by the resolved bounded-pool class, never by
  # inspecting a tuple and guessing whether it is a sequence or a multiset.
  def sequence_domain(sequence, include_duplicates)
      when is_tuple(sequence) and is_boolean(include_duplicates) do
    domain = Stream.unfold(0, fn index ->
      if index < tuple_size(sequence), do: {elem(sequence, index), index + 1}, else: nil
    end)

    if include_duplicates, do: domain, else: Stream.uniq(domain)
  end

  def sequence_domain(_, _),
    do: raise(ArgumentError, "Dafny sequence domain requires a sequence and duplicate mode")

  def set_domain(%MapSet{} = set), do: set
  def set_domain(_), do: raise(ArgumentError, "Dafny set domain requires a set")

  def map_domain(map) when is_map(map) and not is_struct(map), do: Map.keys(map)
  def map_domain(_), do: raise(ArgumentError, "Dafny map domain requires a map")

  def multiset_domain({:"$dafny.multiset", counts}, include_duplicates)
      when is_map(counts) and not is_struct(counts) and is_boolean(include_duplicates) do
    unless Enum.all?(counts, fn {_value, count} -> is_integer(count) and count > 0 end) do
      raise ArgumentError, "Dafny multiset domain requires positive integer multiplicities"
    end

    if include_duplicates do
      Stream.flat_map(counts, fn {value, count} ->
        Stream.map(integer_range(0, count), fn _ -> value end)
      end)
    else
      Map.keys(counts)
    end
  end

  def multiset_domain(_, _),
    do: raise(ArgumentError, "Dafny multiset domain requires a multiset and duplicate mode")

  # Only one subset is constructed at a time, including the empty subset. The
  # arbitrary-precision mask imposes no artificial cardinality/word-size limit.
  def subsets(%MapSet{} = set) do
    elements = set |> MapSet.to_list() |> List.to_tuple()
    limit = 1 <<< tuple_size(elements)

    Stream.unfold(0, fn mask ->
      if mask < limit do
        {subset(elements, mask, 0, MapSet.new()), mask + 1}
      else
        nil
      end
    end)
  end

  def subsets(_), do: raise(ArgumentError, "Dafny subset domain requires a finite set")

  defp subset(_elements, 0, _index, result), do: result

  defp subset(elements, mask, index, result) do
    result = if (mask &&& 1) == 0, do: result, else: MapSet.put(result, elem(elements, index))
    subset(elements, mask >>> 1, index + 1, result)
  end
end
