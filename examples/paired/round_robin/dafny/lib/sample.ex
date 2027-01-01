defmodule Sample do
  def evaluate(%{"workers" => workers, "start" => start, "jobs" => jobs})
      when is_integer(workers) and workers >= 1 and workers <= 16 and
             is_integer(start) and start >= 0 and start < workers and is_list(jobs) do
    if Enum.all?(jobs, &is_integer/1) do
      jobs
      |> List.to_tuple()
      |> DafnyElixir.M_RoundRobinRouting.df_Route(workers, start)
      |> DafnyElixir.M_RoundRobinLoads.df_Measure()
      |> DafnyElixir.M_RoundRobinReport.df_Report()
      |> decode()
    else
      invalid()
    end
  end

  def evaluate(_input), do: invalid()

  defp decode(rows) do
    [loads, {next} | assignments] = Tuple.to_list(rows)

    %{
      "status" => "ok",
      "assignments" => Enum.map(assignments, fn {job, worker} -> [job, worker] end),
      "loads" => Tuple.to_list(loads),
      "next" => next
    }
  end

  defp invalid, do: %{"status" => "error", "reason" => "invalid_round_robin"}
end
