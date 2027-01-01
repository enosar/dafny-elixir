defmodule AdvancedNative.Adapter do
  def offset(n), do: n + 100

  defmacro twice(n) do
    quote do
      unquote(n) * 2
    end
  end

  def consume(callback, n), do: callback.(n) * 3
  def produce(n), do: fn x -> n - x end
  def reverse(tuple), do: tuple |> Tuple.to_list() |> Enum.reverse() |> List.to_tuple()
  def packet(n), do: {:"Foreign.Packet.Packet", n, n >= 0}
  def with_ghost(n), do: n + 7
  def explode(n), do: raise(ArgumentError, "native-rejected-#{n}")
end
