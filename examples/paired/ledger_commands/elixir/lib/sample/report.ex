defmodule Sample.Report do
  def observe({entries, {balance, frozen}}) do
    %{
      "status" => "ok",
      "balance" => balance,
      "frozen" => frozen,
      "accepted" => Enum.map(entries, fn {_state, accepted, _reason} -> accepted end),
      "reasons" => Enum.map(entries, fn {_state, _accepted, reason} -> reason end),
      "snapshots" =>
        Enum.map(entries, fn {{next_balance, next_frozen}, _accepted, _reason} ->
          [next_balance, next_frozen]
        end)
    }
  end
end
