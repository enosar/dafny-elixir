[variant, project, generated, repository] = System.argv()
Code.compile_file(generated)
IO.puts(JSON.encode!(%{kind: "environment", elixir: System.version(),
  otp: System.otp_release(), schedulers: System.schedulers_online(),
  word_size: :erlang.system_info(:wordsize)}))
Code.require_file(Path.join([repository, "examples/paired", project, "dafny/lib/sample.ex"]))

defmodule TargetedPerformance do
  def check!(value, expected) do
    if value !== expected, do: raise("performance experiment returned an incorrect value")
  end
  def repeat(operation, 1), do: operation.()
  def repeat(operation, count) do
    operation.()
    repeat(operation, count - 1)
  end
  def measure(variant, kernel, size, repetitions, operation, expected) do
    check!(operation.(), expected)
    samples = for _ <- 1..7 do
      owner = self()
      token = make_ref()
      {pid, monitor} = spawn_monitor(fn ->
        check!(operation.(), expected)
        check!(operation.(), expected)
        :erlang.garbage_collect()
        {:reductions, before_reductions} = Process.info(self(), :reductions)
        before_time = System.monotonic_time(:nanosecond)
        value = repeat(operation, repetitions)
        elapsed = System.monotonic_time(:nanosecond) - before_time
        {:reductions, after_reductions} = Process.info(self(), :reductions)
        check!(value, expected)
        send(owner, {token, %{us: elapsed / (1000 * repetitions),
          reductions: (after_reductions - before_reductions) / repetitions}})
      end)
      receive do
        {^token, sample} ->
          receive do
            {:DOWN, ^monitor, :process, ^pid, :normal} -> sample
            {:DOWN, ^monitor, :process, ^pid, reason} -> raise(inspect(reason))
          end
        {:DOWN, ^monitor, :process, ^pid, reason} -> raise(inspect(reason))
      after
        60_000 ->
          Process.exit(pid, :kill)
          raise("bounded experiment timed out")
      end
    end
    median = fn values -> values |> Enum.sort() |> Enum.at(3) end
    IO.puts(JSON.encode!(%{variant: variant, kernel: kernel, size: size,
      repetitions: repetitions, trials: 7,
      median_us: median.(Enum.map(samples, & &1.us)),
      median_reductions: median.(Enum.map(samples, & &1.reductions))}))
  end
end

case project do
  "telemetry_pipeline" ->
    for size <- [128, 512, 2048] do
      list = for index <- 0..(size - 1), do: index - div(size, 2)
      tuple = List.to_tuple(list)
      bulk_repetitions = max(1, div(65_536, size))
      traversal_repetitions = max(1, div(4096, size))
      TargetedPerformance.measure(variant, "slice_tail", size, bulk_repetitions,
        fn -> DafnyElixir.Runtime.seq_slice(tuple, 1, size) end,
        list |> Enum.drop(1) |> List.to_tuple())
      first = div(size, 2)
      TargetedPerformance.measure(variant, "slice_tiny_middle", size, bulk_repetitions,
        fn -> DafnyElixir.Runtime.seq_slice(tuple, first, first + 4) end,
        list |> Enum.slice(first, 4) |> List.to_tuple())
      for {name, threshold} <- [{"filter_all", 0}, {"filter_half", div(size, 4)}, {"filter_none", size + 1}] do
        TargetedPerformance.measure(variant, name, size, traversal_repetitions,
          fn -> DafnyElixir.M_TelemetryFiltering.df_Keep(tuple, threshold) end,
          list |> Enum.filter(&(abs(&1) >= threshold)) |> List.to_tuple())
      end
      for {name, operation, expected} <- [
        {"sum", fn -> DafnyElixir.M_TelemetrySummary.df_Sum(tuple) end, Enum.sum(list)},
        {"minimum", fn -> DafnyElixir.M_TelemetrySummary.df_Minimum(tuple) end, Enum.min(list)},
        {"maximum", fn -> DafnyElixir.M_TelemetrySummary.df_Maximum(tuple) end, Enum.max(list)}
      ] do
        TargetedPerformance.measure(variant, name, size, traversal_repetitions, operation, expected)
      end
      calibrated = Enum.map(list, &((&1 - 2) * 3))
      kept = Enum.filter(calibrated, &(abs(&1) >= 8))
      expected = %{"status" => "ok", "calibrated" => calibrated, "kept" => kept,
        "summary" => %{"count" => length(kept), "sum" => Enum.sum(kept), "min" => Enum.min(kept), "max" => Enum.max(kept)}}
      input = %{"values" => list, "offset" => -2, "scale" => 3, "threshold" => 8}
      TargetedPerformance.measure(variant, "telemetry_pipeline", size, max(1, div(1024, size)),
        fn -> Sample.evaluate(input) end, expected)
    end
  "ranked_selection" ->
    for size <- [32, 128, 256] do
      scores = Enum.to_list(1..size)
      tagged = Enum.with_index(scores) |> Enum.map(fn {score, index} -> [index, score] end)
      ranked = Enum.sort_by(tagged, fn [index, score] -> {-score, index} end)
      expected = %{"status" => "ok", "eligible" => tagged, "ranked" => ranked, "selected" => ranked}
      input = %{"scores" => scores, "threshold" => 0, "limit" => size}
      TargetedPerformance.measure(variant, "ranking_pipeline", size, max(1, div(256, size)),
        fn -> Sample.evaluate(input) end, expected)
    end
end

if variant == "baseline" and project == "telemetry_pipeline" do
  :cprof.start(DafnyElixir.Runtime)
  Sample.evaluate(%{"values" => Enum.to_list(1..128), "offset" => 0, "scale" => 1, "threshold" => 0})
  :cprof.pause()
  IO.puts(JSON.encode!(%{kind: "profile", variant: variant, value: inspect(:cprof.analyse(DafnyElixir.Runtime))}))
  :cprof.stop()
end
