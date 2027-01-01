[selection_file] = System.argv()
selection = JSON.decode!(File.read!(selection_file))

defmodule Opportunity.Measure do
  @trials 7
  @warmups 2
  @timeout 60_000

  def equal!(actual, expected, id) do
    unless actual === expected do
      raise "#{id}: exact result mismatch; expected #{inspect(expected, limit: 20)}, got #{inspect(actual, limit: 20)}"
    end
  end

  def monitored(fun) do
    owner = self()
    token = make_ref()
    {pid, monitor} = spawn_monitor(fn -> send(owner, {token, fun.()}) end)
    receive do
      {^token, result} ->
        receive do
          {:DOWN, ^monitor, :process, ^pid, :normal} -> result
          {:DOWN, ^monitor, :process, ^pid, reason} -> raise inspect(reason)
        end
      {:DOWN, ^monitor, :process, ^pid, reason} -> raise inspect(reason)
    after
      @timeout ->
        Process.exit(pid, :kill)
        raise "bounded opportunity trial timed out"
    end
  end

  def repeat(operation, 1), do: operation.()
  def repeat(operation, count) do
    operation.()
    repeat(operation, count - 1)
  end

  def variant(operation, expected, id) do
    calibration = monitored(fn ->
      start = System.monotonic_time(:nanosecond)
      value = operation.()
      elapsed = System.monotonic_time(:nanosecond) - start
      equal!(value, expected, id)
      max(elapsed, 1)
    end)
    repetitions = max(1, min(16_384, div(3_000_000, calibration)))
    samples = for _ <- 1..@trials do
      monitored(fn ->
        for _ <- 1..@warmups, do: equal!(operation.(), expected, id)
        :erlang.garbage_collect()
        {:reductions, before_reductions} = Process.info(self(), :reductions)
        start = System.monotonic_time(:nanosecond)
        value = repeat(operation, repetitions)
        elapsed = System.monotonic_time(:nanosecond) - start
        {:reductions, after_reductions} = Process.info(self(), :reductions)
        equal!(value, expected, id)
        %{us: elapsed / (1000 * repetitions),
          reductions: (after_reductions - before_reductions) / repetitions}
      end)
    end
    median = fn values -> values |> Enum.sort() |> Enum.at(div(@trials, 2)) end
    %{us: median.(Enum.map(samples, & &1.us)),
      reductions: median.(Enum.map(samples, & &1.reductions)), repetitions: repetitions}
  end

  def run(entry, check_only) do
    IO.puts(:stderr, "Checking #{entry.id} (#{entry.family}, n=#{entry.size})")
    for operation <- [entry.baseline, entry.candidate] do
      monitored(fn -> equal!(operation.(), entry.expected, entry.id) end)
    end
    common = %{id: entry.id, family: entry.family, size: entry.size,
      note: entry.note, exact: true, measured: entry.measure and not check_only}
    if entry.measure and not check_only do
      baseline = variant(entry.baseline, entry.expected, entry.id <> ":generated")
      candidate = variant(entry.candidate, entry.expected, entry.id <> ":prototype")
      Map.merge(common, %{baseline_us: baseline.us, candidate_us: candidate.us,
        speedup: baseline.us / candidate.us,
        baseline_reductions: baseline.reductions, candidate_reductions: candidate.reductions,
        baseline_repetitions: baseline.repetitions, candidate_repetitions: candidate.repetitions,
        trials: @trials})
    else
      common
    end
  end
end

providers = for name <- selection["modules"] do
  module = String.to_atom("Elixir." <> name)
  {:module, ^module} = Code.ensure_loaded(module)
  module
end
semantics = Enum.flat_map(providers, fn module ->
  if function_exported?(module, :semantics, 0) do
    Opportunity.Measure.monitored(fn -> apply(module, :semantics, []) end)
  else
    []
  end
end)
cases = Enum.flat_map(providers, &apply(&1, :cases, []))
requested = MapSet.new(selection["families"])
cases = Enum.filter(cases, &MapSet.member?(requested, &1.family))
ids = Enum.map(cases, & &1.id)
if MapSet.size(MapSet.new(ids)) != length(ids), do: raise("duplicate opportunity case IDs")
rows = Enum.map(cases, &Opportunity.Measure.run(&1, selection["check_only"]))
{beam, hot_code} = if selection["inspect_beam"] do
  targets = Enum.flat_map(providers, fn module ->
    if function_exported?(module, :beam_targets, 0), do: apply(module, :beam_targets, []), else: []
  end)
  {apply(Opportunity.BeamEvidence, :inspect_targets, [targets]),
   apply(Opportunity.BeamEvidence, :hot_code_observation, [selection["hot_code_versions"]])}
else
  {[], nil}
end
IO.puts(JSON.encode!(%{benchmark: "generated_optimization_opportunities",
  environment: %{elixir: System.version(), otp: System.otp_release(),
    schedulers: System.schedulers_online(), word_size: :erlang.system_info(:wordsize)},
  method: %{trials: 7, warmup_calls: 2, process: "fresh monitored process per trial",
    repetition_policy: "separately calibrated to about 3ms, bounded to 1..16384 calls",
    timing: "kernel loop only; candidate-specific preparation INCLUDED; startup/inputs/checks excluded",
    correctness: "strict independent expected-value checks before and after timed loops",
    trust: "native prototypes are not verified compiler implementations"},
  checked_cases: length(rows), timed_cases: Enum.count(rows, & &1.measured), rows: rows,
  semantic_checks: semantics, beam: beam, hot_code: hot_code}))
