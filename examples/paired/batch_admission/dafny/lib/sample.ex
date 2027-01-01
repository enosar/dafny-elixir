defmodule Sample do
  @moduledoc false

  def evaluate(%{"budget" => budget, "costs" => costs})
      when is_integer(budget) and budget >= 0 and is_list(costs) do
    if Enum.all?(costs, &(is_integer(&1) and &1 >= 0)) do
      # Native validation establishes the model's nat/seq<nat> boundary.
      [remaining | flags] =
        budget
        |> DafnyElixir.M_BatchAdmission.df_Observe(List.to_tuple(costs))
        |> Tuple.to_list()

      %{
        "status" => "ok",
        "remaining" => remaining,
        "accepted" =>
          Enum.map(flags, fn
            0 -> false
            1 -> true
          end)
      }
    else
      invalid()
    end
  end

  def evaluate(_input), do: invalid()

  defp invalid, do: %{"status" => "error", "reason" => "invalid_batch"}
end
