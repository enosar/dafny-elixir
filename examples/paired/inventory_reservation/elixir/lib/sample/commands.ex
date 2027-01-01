defmodule Sample.Commands do
  def execute(commands, stock) do
    Enum.map_reduce(commands, {stock, 0, 0}, fn command, previous ->
      {accepted, current} = Sample.Policy.apply(previous, command["op"], command["quantity"])
      {{accepted, current}, current}
    end)
  end
end
