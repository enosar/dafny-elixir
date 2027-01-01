# Invoked by benchmark_sequences.py with exactly one generated library loaded:
# elixir -r telemetry.ex tools/benchmark_sequences.exs generated
# elixir -r previous.ex tools/benchmark_sequences.exs baseline
# JSON is part of the pinned Elixir 1.18+ standard library; no Mix dependencies.
defmodule SequenceBenchmark do
  @sizes [128, 512, 2048]
  @trials 7
  @warmup 8
  @elements_per_trial 65_536

  def run(variant) when variant in ["generated", "baseline"] do
    generated = &DafnyElixir.M_TelemetrySequenceOps.df_Map/2

    variants =
      case variant do
        "generated" -> [{"generated", generated}, {"native_tuple_io", &native_map/2}]
        "baseline" -> [{"baseline", generated}]
      end

    rows =
      for {name, kernel} <- variants, size <- @sizes do
        measure(name, kernel, size)
      end

    %{
      environment: %{
        elixir: System.version(),
        otp: to_string(:erlang.system_info(:otp_release)),
        architecture: to_string(:erlang.system_info(:system_architecture)),
        schedulers: :erlang.system_info(:schedulers),
        schedulers_online: :erlang.system_info(:schedulers_online)
      },
      rows: rows
    }
    |> JSON.encode!()
    |> IO.puts()
  end

  defp native_map(input, transform) do
    input |> Tuple.to_list() |> Enum.map(transform) |> List.to_tuple()
  end

  defp measure(name, kernel, size) do
    offset = div(size, 2)
    input = List.to_tuple(for index <- 0..(size - 1), do: index - offset)
    transform = fn value -> value * 3 - 2 end
    # Construct expected values directly from indices, not either map kernel or
    # the callback under measurement. Equality must include tuple shape/types.
    expected = List.to_tuple(for index <- 0..(size - 1), do: 3 * (index - offset) - 2)
    repetitions = max(1, div(@elements_per_trial, size))

    samples =
      for _ <- 1..@trials do
        fresh_trial(kernel, input, transform, expected, repetitions)
      end

    %{
      variant: name,
      size: size,
      repetitions: repetitions,
      trials: @trials,
      median_us_per_call: median(Enum.map(samples, & &1.us_per_call)),
      median_reductions_per_call: median(Enum.map(samples, & &1.reductions_per_call)),
      samples: samples
    }
  end

  defp fresh_trial(kernel, input, transform, expected, repetitions) do
    parent = self()
    reference = make_ref()

    {pid, monitor} =
      spawn_monitor(fn ->
        # Preparation, correctness checks, and warmup are all outside the clock.
        exact!(kernel.({}, transform), {})
        exact!(kernel.(input, transform), expected)
        repeat(kernel, input, transform, @warmup)
        :erlang.garbage_collect()

        before_reductions = reductions()
        start = System.monotonic_time()
        output = repeat(kernel, input, transform, repetitions)
        elapsed = System.monotonic_time() - start
        used_reductions = reductions() - before_reductions

        exact!(output, expected)
        exact!(kernel.(input, transform), expected)
        exact!(kernel.({}, transform), {})

        send(parent, {reference, %{
          us_per_call: System.convert_time_unit(elapsed, :native, :nanosecond) / 1_000 / repetitions,
          reductions_per_call: used_reductions / repetitions
        }})
      end)

    receive do
      {^reference, sample} ->
        receive do
          {:DOWN, ^monitor, :process, ^pid, :normal} -> sample
          {:DOWN, ^monitor, :process, ^pid, reason} -> failed_trial!(reason)
        end

      {:DOWN, ^monitor, :process, ^pid, reason} ->
        failed_trial!(reason)
    end
  end

  defp repeat(kernel, input, transform, 1), do: kernel.(input, transform)

  defp repeat(kernel, input, transform, remaining) do
    kernel.(input, transform)
    repeat(kernel, input, transform, remaining - 1)
  end

  defp reductions do
    {:reductions, count} = Process.info(self(), :reductions)
    count
  end

  defp exact!(actual, expected) do
    unless actual === expected do
      raise "Map output mismatch: expected #{inspect(expected, limit: :infinity)}, got #{inspect(actual, limit: :infinity)}"
    end
  end

  defp failed_trial!(reason), do: raise("Benchmark process failed: #{inspect(reason)}")

  defp median(values), do: values |> Enum.sort() |> Enum.at(div(length(values), 2))
end

case System.argv() do
  [variant] when variant in ["generated", "baseline"] -> SequenceBenchmark.run(variant)
  _ -> raise "Usage: elixir -r GENERATED.ex tools/benchmark_sequences.exs generated|baseline"
end
