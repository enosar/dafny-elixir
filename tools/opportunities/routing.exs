defmodule Opportunity.Routing do
  @moduledoc false
  alias DafnyElixir.M_RoundRobinRouting, as: Routing
  alias DafnyElixir.M_RoundRobinLoads, as: Loads
  alias DafnyElixir.Runtime
  @assignment :"RoundRobinRouting.Assignment.Assignment"
  @route :"RoundRobinRouting.RouteResult.RouteResult"

  defp indices(0), do: []
  defp indices(size), do: 0..(size - 1)

  def cases do
    route_cases = for size <- [0, 1, 128, 512, 2048] do
      workers = 16
      start = 3
      jobs = List.to_tuple(for index <- indices(size), do: 3 * index - size)
      expected = {@route, List.to_tuple(for index <- indices(size),
        do: {@assignment, 3 * index - size, rem(start + index, workers)}), workers, start}
      %{id: "routing_record_#{size}", family: "record_wrapped_sequence_builder",
        size: size, measure: size >= 128,
        baseline: fn -> Routing.df_Route(jobs, workers, start) end,
        candidate: fn -> route(jobs, workers, start) end,
        expected: expected,
        note: "Actual Route domain: 16 workers, start 3, signed job IDs; full record/assignment tuple ABI retained."}
    end
    count_cases = for workers <- [1, 16], size <- [0, 1, 128, 512, 2048] do
      start = if workers == 1, do: 0, else: 3
      assignments = List.to_tuple(for index <- indices(size),
        do: {@assignment, 3 * index - size, rem(start + index, workers)})
      # Complete cycles plus a final cyclic interval, independent of either fold.
      expected = List.to_tuple(for worker <- 0..(workers - 1),
        do: div(size, workers) + if(rem(worker - start + workers, workers) < rem(size, workers), do: 1, else: 0))
      %{id: "routing_histogram_#{workers}_#{size}", family: "histogram_reduction",
        size: size, measure: size >= 128,
        baseline: fn -> Loads.df_Counts(assignments, workers) end,
        candidate: fn -> counts(assignments, workers) end,
        expected: expected,
        note: "Actual bounded assignments, #{workers} workers (within Measure's 1..16 domain); index creation/output construction timed."}
    end
    zero = %{id: "routing_histogram_zero_workers_empty", family: "histogram_reduction",
      size: 0, measure: false, baseline: fn -> Loads.df_Counts({}, 0) end,
      candidate: fn -> counts({}, 0) end, expected: {},
      note: "Valid broad Counts helper boundary: zero workers permits only an empty bounded assignment sequence."}
    route_cases ++ count_cases ++ [zero]
  end

  defp route(jobs, workers, start) do
    Runtime.seq_length(jobs)
    {assignments, _final_worker} = Enum.map_reduce(Tuple.to_list(jobs), start,
      fn job, worker -> {{@assignment, job, worker}, Routing.df_Advance(worker, workers)} end)
    {@route, List.to_tuple(assignments), workers, start}
  end

  defp counts(assignments, workers) do
    Runtime.seq_length(assignments)
    frequencies = Enum.reduce(Tuple.to_list(assignments), %{},
      fn {@assignment, _job, worker}, counts -> Map.update(counts, worker, 1, &(&1 + 1)) end)
    if workers == 0, do: {}, else:
      List.to_tuple(for worker <- 0..(workers - 1), do: Map.get(frequencies, worker, 0))
  end
end
