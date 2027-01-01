defmodule Sample do
  def evaluate(%{"workers" => workers, "start" => start, "jobs" => jobs})
      when is_integer(workers) and workers >= 1 and workers <= 16 and
             is_integer(start) and start >= 0 and start < workers and is_list(jobs) do
    if Enum.all?(jobs, &is_integer/1) do
      jobs
      |> Sample.Routing.assign(workers, start)
      |> Sample.Loads.measure()
      |> Sample.Report.build()
    else
      invalid()
    end
  end

  def evaluate(_input), do: invalid()

  defp invalid, do: %{"status" => "error", "reason" => "invalid_round_robin"}
end
