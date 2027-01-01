defmodule AdvancedBridge do
  @entries %{
    {"Advanced", "Observe"} => {DafnyElixir.M_Advanced, :df_Observe},
    {"Advanced", "Generic"} => {DafnyElixir.M_Advanced, :df_Generic},
    {"Advanced", "Recursion"} => {DafnyElixir.M_Advanced, :df_Recursion},
    {"Additional", "Linked"} => {DafnyElixir.M_Additional, :df_Linked},
    {"$default", "DefaultAdvanced"} => {DafnyElixir.Default, :df_DefaultAdvanced}
  }
  def encode(value) when is_integer(value) or is_boolean(value), do: value
  def encode(value) when is_tuple(value), do: value |> Tuple.to_list() |> Enum.map(&encode/1)

  def run do
    IO.stream(:stdio, :line)
    |> Enum.each(fn line ->
      request = JSON.decode!(line)
      {module, function} = Map.fetch!(@entries, {request["module"], request["function"]})
      value = apply(module, function, request["args"])
      IO.puts(JSON.encode!(%{id: request["id"], value: encode(value)}))
    end)
  end
end

AdvancedBridge.run()
