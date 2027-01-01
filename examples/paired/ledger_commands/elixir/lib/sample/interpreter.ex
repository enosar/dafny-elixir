defmodule Sample.Interpreter do
  def execute(commands, balance, frozen) do
    Enum.map_reduce(commands, {balance, frozen}, fn command, state ->
      {next_state, accepted, reason} = Sample.Policy.apply_command(state, command)
      {{next_state, accepted, reason}, next_state}
    end)
  end
end
