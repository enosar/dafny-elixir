defmodule DafnyElixir.Runtime do
  @moduledoc """
  Runtime for the supported Dafny integer and immutable-sequence subset.

  Dafny integers are unbounded. Division is Euclidean even for negative divisors:
  a = b*q + r, with 0 <= r < abs(b). Sequences are immutable Elixir tuples.
  Preconditions at this foreign-call boundary fail explicitly, never return a
  fabricated value. Generated pure functions still require their Dafny contracts.
  """

  def int_div(a, b) when is_integer(a) and is_integer(b) and b != 0 do
    remainder = Integer.mod(a, abs(b))
    div(a - remainder, b)
  end

  def int_div(_, _),
    do: raise(ArgumentError, "Dafny division requires integers and a nonzero divisor")

  def int_mod(a, b) when is_integer(a) and is_integer(b) and b != 0 do
    Integer.mod(a, abs(b))
  end

  def int_mod(_, _),
    do: raise(ArgumentError, "Dafny modulus requires integers and a nonzero divisor")

  def seq_length(xs) when is_tuple(xs), do: tuple_size(xs)
  def seq_length(_), do: raise(ArgumentError, "Dafny sequence must be a tuple")

  def seq_index(xs, index)
      when is_tuple(xs) and is_integer(index) and index >= 0 and index < tuple_size(xs),
      do: elem(xs, index)

  def seq_index(_, _), do: raise(ArgumentError, "Dafny sequence index must be in bounds")

  def seq_slice(xs, first, limit)
      when is_tuple(xs) and is_integer(first) and is_integer(limit) and first >= 0 and
             first <= limit and limit <= tuple_size(xs) do
    cond do
      first == limit -> {}
      first == 0 and limit == tuple_size(xs) -> xs
      true -> slice_window(xs, first, limit, tuple_size(xs))
    end
  end

  def seq_slice(_, _, _),
    do: raise(ArgumentError, "Dafny sequence slice must satisfy 0 <= lo <= hi <= length")

  defp slice_window(xs, first, limit, size) do
    count = limit - first

    # Bulk conversion pays for the whole tuple, so reserve it for wide windows.
    # Tiny or sparse windows only read the elements they actually return.
    if count >= 64 and count >= size - count do
      suffix = :lists.nthtail(first, Tuple.to_list(xs))
      values = if limit == size, do: suffix, else: :lists.sublist(suffix, count)
      List.to_tuple(values)
    else
      List.to_tuple(for index <- first..(limit - 1), do: elem(xs, index))
    end
  end

  def seq_concat({}, ys) when is_tuple(ys), do: ys
  def seq_concat(xs, {}) when is_tuple(xs), do: xs

  def seq_concat(xs, ys) when is_tuple(xs) and is_tuple(ys),
    do: List.to_tuple(Tuple.to_list(xs) ++ Tuple.to_list(ys))

  def seq_concat(_, _), do: raise(ArgumentError, "Dafny concatenation requires two sequences")

  def seq_update(xs, index, value)
      when is_tuple(xs) and is_integer(index) and index >= 0 and index < tuple_size(xs),
      do: put_elem(xs, index, value)

  def seq_update(_, _, _),
    do: raise(ArgumentError, "Dafny sequence update index must be in bounds")

  def seq_contains(xs, value) when is_tuple(xs), do: contains_at(xs, value, 0, tuple_size(xs))
  def seq_contains(_, _), do: raise(ArgumentError, "Dafny membership requires a sequence")

  defp contains_at(_xs, _value, size, size), do: false

  defp contains_at(xs, value, index, size),
    do: elem(xs, index) === value or contains_at(xs, value, index + 1, size)

  def seq_create(size, initializer) when is_integer(size) and size >= 0,
    do: create_at(0, size, initializer, [])

  def seq_create(_, _),
    do: raise(ArgumentError, "Dafny sequence construction requires a nonnegative integer length")

  defp create_at(size, size, _initializer, values),
    do: values |> :lists.reverse() |> List.to_tuple()

  defp create_at(index, size, initializer, values),
    do: create_at(index + 1, size, initializer, [initializer.(index) | values])

  def seq_prefix(left, right, proper)
      when is_tuple(left) and is_tuple(right) and is_boolean(proper) do
    left_size = tuple_size(left)
    right_size = tuple_size(right)
    (left_size < right_size or (not proper and left_size == right_size)) and
      prefix_at(left, right, 0, left_size)
  end

  def seq_prefix(_, _, _),
    do: raise(ArgumentError, "Dafny prefix comparison requires sequences and a boolean mode")

  defp prefix_at(_left, _right, size, size), do: true

  defp prefix_at(left, right, index, size),
    do: elem(left, index) === elem(right, index) and prefix_at(left, right, index + 1, size)
end
