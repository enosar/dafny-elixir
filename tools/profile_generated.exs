[mode, workload, payload, harness, beams] = System.argv()

defmodule GeneratedProfile do
  @timeout 300_000
  def check!(actual, expected) do
    if actual !== expected, do: raise("generated workload returned an incorrect full result")
  end

  def repeat(operation, 1), do: operation.()
  def repeat(operation, n) when n > 1 do
    operation.()
    repeat(operation, n - 1)
  end

  def await(pid, monitor, token, kind) do
    receive do
      {^token, ^kind, value} -> value
      {:DOWN, ^monitor, :process, ^pid, reason} -> raise("worker failed: #{inspect(reason)}")
    after
      @timeout ->
        Process.exit(pid, :kill)
        receive do
          {:DOWN, ^monitor, :process, ^pid, _} -> :ok
        end
        raise("generated workload timed out")
    end
  end

  def finish(pid, monitor, token) do
    send(pid, {token, :release})
    receive do
      {:DOWN, ^monitor, :process, ^pid, :normal} -> :ok
      {:DOWN, ^monitor, :process, ^pid, reason} -> raise(inspect(reason))
    after
      @timeout -> Process.exit(pid, :kill); raise("worker release timed out")
    end
  end

  def worker(operation, expected, body) do
    owner = self()
    token = make_ref()
    {pid, monitor} = spawn_monitor(fn ->
      check!(operation.(), expected)
      check!(operation.(), expected)
      :erlang.garbage_collect()
      send(owner, {token, :ready, :ok})
      receive do
        {^token, :start} -> :ok
      after
        @timeout -> raise("worker start timed out")
      end
      result = body.()
      send(owner, {token, :result, result})
      receive do
        {^token, :release} -> :ok
      after
        @timeout -> raise("worker release timed out")
      end
    end)
    try do
      await(pid, monitor, token, :ready)
      {pid, monitor, token}
    rescue
      error -> Process.exit(pid, :kill); reraise(error, __STACKTRACE__)
    end
  end

  def measured_loop(operation, repetitions) do
    {:reductions, before_reductions} = Process.info(self(), :reductions)
    before_time = System.monotonic_time(:nanosecond)
    value = repeat(operation, repetitions)
    elapsed = System.monotonic_time(:nanosecond) - before_time
    {:reductions, after_reductions} = Process.info(self(), :reductions)
    {value, %{elapsed_us: elapsed / (1000 * repetitions),
      reductions: (after_reductions - before_reductions) / repetitions,
      total_elapsed_us: elapsed / 1000}}
  end

  def trial(operation, expected, repetitions) do
    {pid, monitor, token} = worker(operation, expected, fn -> measured_loop(operation, repetitions) end)
    try do
      send(pid, {token, :start})
      {value, sample} = await(pid, monitor, token, :result)
      check!(value, expected)
      finish(pid, monitor, token)
      sample
    after
      if Process.alive?(pid), do: Process.exit(pid, :kill)
      Process.demonitor(monitor, [:flush])
    end
  end

  def measure(operation, expected) do
    calibration = trial(operation, expected, 1)
    repetitions = min(100_000, max(1, ceil(100_000 / max(1, calibration.total_elapsed_us))))
    samples = for _ <- 1..7, do: trial(operation, expected, repetitions)
    median = fn key -> samples |> Enum.map(&Map.fetch!(&1, key)) |> Enum.sort() |> Enum.at(3) end
    %{mode: "measure", repetitions: repetitions, trials: 7, warmups_per_worker: 2,
      calibration: calibration, samples: samples,
      median_elapsed_us: median.(:elapsed_us), median_reductions: median.(:reductions)}
  end

  def profile(operation, expected, repetitions) do
    {:ok, _} = :eprof.start()
    {pid, monitor, token} =
      try do
        worker(operation, expected, fn -> repeat(operation, repetitions) end)
      rescue
        error -> :eprof.stop(); reraise(error, __STACKTRACE__)
      end
    try do
      :profiling = :eprof.start_profiling([pid])
      send(pid, {token, :start})
      value = await(pid, monitor, token, :result)
      :profiling_stopped = :eprof.stop_profiling()
      check!(value, expected)
      finish(pid, monitor, token)
      {:bpd, calls, microseconds, _per_pid, rows} = :eprof.dump_data()
      entries = Enum.map(rows, fn {{module, function, arity}, {count, self_us}} ->
        %{module: Atom.to_string(module), function: Atom.to_string(function), arity: arity,
          calls: count, self_us: self_us,
          self_percent: if(microseconds == 0, do: 0.0, else: 100.0 * self_us / microseconds)}
      end) |> Enum.sort_by(& &1.self_us, :desc)
      %{mode: "profile", repetitions: repetitions, total_calls: calls,
        total_self_us: microseconds, rows: entries, row_limit: nil,
        attribution: "instrumented worker call-time, including generated/runtime functions and BIFs"}
    after
      :eprof.stop_profiling()
      :eprof.stop()
      if Process.alive?(pid), do: Process.exit(pid, :kill)
      Process.demonitor(monitor, [:flush])
    end
  end

  def execute(mode, operation, expected, repetitions) do
    check!(operation.(), expected)
    result = case mode do
      "profile" -> profile(operation, expected, repetitions)
      "measure" -> measure(operation, expected)
    end
    check!(operation.(), expected)
    result
  end

  def eligible_expected(scores, threshold, start) do
    scores |> Enum.with_index(start) |> Enum.filter(fn {score, _} -> score >= threshold end)
    |> Enum.map(fn {score, index} -> {:"RankedItems.Item.Item", index, score} end)
    |> List.to_tuple()
  end
end

defmodule GeneratedCollectionsProfile do
  def indices(0), do: []
  def indices(size), do: 0..(size - 1)

  def expected(row) do
    if is_list(row["expected"]), do: List.to_tuple(row["expected"]), else: row["expected"]
  end

  def generated(row) do
    target = String.to_existing_atom("Elixir.DafnyElixir.M_Collections")
    values = List.to_tuple(row["values"])
    right = List.to_tuple(row["right"])
    queries = List.to_tuple(row["queries"])
    first = row["first"]
    limit = row["limit"]
    value = row["value"]
    {operation, export} = case row["operation"] do
      "concat" -> {fn -> target.df_Concat(values, right) end, "Concat/2"}
      "prepend" -> {fn -> target.df_Prepend(value, values) end, "Prepend/2"}
      "append" -> {fn -> target.df_Append(values, value) end, "Append/2"}
      "window" -> {fn -> target.df_Window(values, first, limit) end, "Window/3"}
      "tail" -> {fn -> target.df_Tail(values, first) end, "Tail/2"}
      "reverse" -> {fn -> target.df_Reverse(values) end, "Reverse/1"}
      "contains" -> {fn -> target.df_Contains(values, value) end, "Contains/2"}
      "membership" -> {fn -> target.df_ContainsEach(values, queries) end, "ContainsEach/2"}
      "flags" ->
        # Constructor tag and field order are the actual public generated ADT ABI.
        # Preparation is outside workers, profiling and timing; never call Admit.
        chain = Enum.zip(row["values"], row["queries"]) |> Enum.reverse()
          |> Enum.reduce({:"BatchAdmission.Decision.Done", 17}, fn {cost, accepted}, next ->
            {:"BatchAdmission.Decision.Item", cost, accepted, next}
          end)
        {fn -> DafnyElixir.M_BatchAdmission.df_Flags(chain) end, "Flags/1"}
    end
    module = if row["operation"] == "flags",
      do: DafnyElixir.M_BatchAdmission, else: target
    [%{operation: operation, target: "#{inspect(module)}.df_#{export}",
       variant: "actual_generated", category: "actual_generated_export",
       input_preparation: "tuple inputs or complete Decision chain constructed outside clock",
       expected: expected(row), spec: row}]
  end

  def native(row) do
    values = List.to_tuple(row["values"])
    size = tuple_size(values)
    positions = row["queries"]
    queries = List.to_tuple(positions)
    variants = case row["operation"] do
      "read" ->
        list = Tuple.to_list(values)
        map = Map.new(indices(size), fn index -> {index, elem(values, index)} end)
        [
          {"tuple_index", fn ->
            positions |> Enum.map(&elem(values, &1)) |> List.to_tuple()
          end},
          {"list_enum_at", fn ->
            positions |> Enum.map(&Enum.at(list, &1)) |> List.to_tuple()
          end},
          {"map_fetch", fn ->
            positions |> Enum.map(&Map.fetch!(map, &1)) |> List.to_tuple()
          end}
        ]
      "build" ->
        [
          {"list_cons_reverse_materialize", fn ->
            indices(size) |> Enum.reduce([], fn index, acc -> [elem(values, index) | acc] end)
            |> Enum.reverse() |> List.to_tuple()
          end},
          {"incremental_tuple_growth", fn ->
            Enum.reduce(indices(size), {}, fn index, acc -> :erlang.append_element(acc, elem(values, index)) end)
          end},
          {"map_put_ordered_materialize", fn ->
            map = Enum.reduce(indices(size), %{}, fn index, acc ->
              Map.put(acc, index, elem(values, index))
            end)
            indices(size) |> Enum.map(&Map.fetch!(map, &1)) |> List.to_tuple()
          end}
        ]
      "membership" ->
        target = String.to_existing_atom("Elixir.DafnyElixir.M_Collections")
        [
          {"generated_seq_contains_each", fn -> target.df_ContainsEach(values, queries) end},
          {"fresh_mapset_index_and_ordered_queries", fn ->
            index = values |> Tuple.to_list() |> MapSet.new()
            positions |> Enum.map(&MapSet.member?(index, &1)) |> List.to_tuple()
          end}
        ]
    end
    preparation = case row["operation"] do
      "read" -> "REPRESENTATION-ONLY READ: tuple/list/map already built outside clock; five known-position reads and output tuple inside clock (edge positions may differ)"
      "build" -> "same source tuple outside clock; ALL accumulator construction and ordered full tuple materialization inside each operation"
      "membership" -> "source tuple and ordered queries outside clock; fresh MapSet construction including Tuple.to_list inside EVERY indexed operation"
    end
    for {variant, operation} <- variants do
      %{operation: operation, target: "representation_study:#{variant}",
        variant: variant, category: "native_representation_only_not_compiler_win",
        input_preparation: preparation, expected: expected(row), spec: row}
    end
  end

  def rows(mode, corpus, modules) do
    prepare = if corpus["native_only"], do: &native/1, else: &generated/1
    cases = Enum.flat_map(corpus["cases"], prepare)
    untimed = Enum.flat_map(corpus["untimed_cases"], prepare)
    Enum.each(cases ++ untimed, fn row ->
      GeneratedProfile.check!(row.operation.(), row.expected)
    end)
    selected = if mode == "profile", do: Enum.filter(cases, & &1.spec["profile"]), else: cases
    relevant_modules = Enum.filter(modules, fn module ->
      module in [DafnyElixir.M_Collections, DafnyElixir.M_BatchAdmission]
    end)
    functions = Enum.reduce(relevant_modules, 0, fn module, count ->
      count + Enum.count(module.module_info(:exports), fn {name, _} ->
        String.starts_with?(Atom.to_string(name), "df_")
      end)
    end)
    for row <- selected do
      spec = row.spec
      repetitions = case spec["operation"] do
        "reverse" -> 8
        "flags" -> 32
        "read" -> 512
        _ -> 64
      end
      result = GeneratedProfile.execute(mode, row.operation, row.expected, repetitions)
      timed_operations = result.repetitions * Map.get(result, :trials, 1)
      Map.merge(result, %{case_key: spec["key"], operation: spec["operation"],
        variant: row.variant, category: row.category, target: row.target,
        input_preparation: row.input_preparation, oracle: corpus["oracle"],
        fairness: corpus["fairness"],
        abi: if(spec["operation"] == "flags", do: corpus["flags_abi"], else: corpus["abi"]),
        input_formula: Map.get(spec, "input_formula", corpus["input_formula"]),
        query_formula: case spec["operation"] do
          "read" -> "positions=[0,floor(n/2),n-1,floor(n/2),0]"
          "flags" -> "accepted[i]=((7*i+3) mod 11 < 6); expected tuple has all n flags in chain order"
          "membership" -> corpus["query_formula"]
          _ -> nil
        end,
        size: length(spec["values"]), right_size: length(spec["right"]),
        first: spec["first"], limit: spec["limit"], singleton_value: spec["value"],
        window_count: spec["limit"] - spec["first"], queries_per_operation: length(spec["queries"]),
        known_positions: if(spec["operation"] == "read", do: spec["queries"], else: nil),
        expected_sha256: spec["expected_sha256"],
        expected_length: if(is_tuple(row.expected), do: tuple_size(row.expected), else: nil),
        expected_kind: if(is_tuple(row.expected), do: "full ordered tuple", else: "boolean"),
        invocations_per_operation: 1, timed_invocations: timed_operations,
        generated_module_names: Enum.map(relevant_modules, &Atom.to_string/1),
        generated_exported_df_functions: functions,
        untimed_oracle_keys: Enum.map(corpus["untimed_cases"], & &1["key"])})
    end
  end
end

modules = Path.wildcard(Path.join(beams, "*.beam")) |> Enum.map(fn path ->
  module = path |> Path.basename(".beam") |> String.to_atom()
  {:module, ^module} = Code.ensure_loaded(module)
  module
end)
metadata = %{modules: length(modules), exported_df_functions: Enum.reduce(modules, 0, fn module, n ->
  n + Enum.count(module.module_info(:exports), fn {name, _} -> String.starts_with?(Atom.to_string(name), "df_") end)
end), module_names: Enum.map(modules, &Atom.to_string/1)}

rows = if workload in ["collections", "collections_native"] do
  corpus = payload |> File.read!() |> JSON.decode!() |> Map.fetch!(workload)
  GeneratedCollectionsProfile.rows(mode, corpus, modules)
else
if workload == "call_heavy" do
  corpus = payload |> File.read!() |> JSON.decode!() |> Map.fetch!("call_heavy")
  target = String.to_existing_atom("Elixir.DafnyElixir.M_CallHeavy")
  prepare = fn row ->
    input = row["input"]
    %{spec: row, values: List.to_tuple(input["values"]), seed: input["seed"], start: input["start"],
      expected: row["expected"] |> Enum.map(&List.to_tuple/1) |> List.to_tuple()}
  end
  cases = Enum.map(corpus["cases"], prepare)
  untimed = Enum.map(corpus["untimed_cases"], prepare)
  # All conversions, inputs and expected full intermediate/final outputs are
  # prepared outside the generated operation and outside instrumented workers.
  Enum.each(cases ++ untimed, fn row ->
    GeneratedProfile.check!(target.df_Run(row.values, row.seed, row.start), row.expected)
  end)
  selected = if mode == "profile", do: Enum.filter(cases, &(tuple_size(&1.values) == 2048)), else: cases
  call_modules = Enum.filter(modules, &String.starts_with?(Atom.to_string(&1), "Elixir.DafnyElixir.M_CallHeavy"))
  call_exports = Enum.reduce(call_modules, 0, fn module, count ->
    count + Enum.count(module.module_info(:exports), fn {name, _} ->
      String.starts_with?(Atom.to_string(name), "df_")
    end)
  end)
  for row <- selected do
    size = tuple_size(row.values)
    values = row.values
    seed = row.seed
    start = row.start
    operation = fn -> target.df_Run(values, seed, start) end
    result = GeneratedProfile.execute(mode, operation, row.expected, 8)
    timed_operations = result.repetitions * Map.get(result, :trials, 1)
    Map.merge(result, %{workload: "call_heavy", target: corpus["target"], abi: corpus["abi"],
      case_key: row.spec["key"], input: row.spec["input"], expected_output: row.spec["expected"],
      input_formula: row.spec["input_formula"], stages: corpus["stages"], routing: corpus["routing"],
      bias: corpus["bias"], summary: corpus["summary"], oracle: corpus["oracle"],
      size: size, passes: 2, stages_per_lane: 12, invocations_per_operation: 1,
      elements_per_operation: size, processed_pass_elements_per_operation: 2 * size,
      source_module_count: 8, source_exported_functions: 89,
      generated_module_count: length(call_modules), generated_exported_df_functions: call_exports,
      generated_module_names: Enum.map(call_modules, &Atom.to_string/1),
      logical_call_volume_per_operation: %{lane_runs: 2 * size, stage_exports: 24 * size,
        immediately_applied_literal_factory_calls: 27 * size},
      timed_invocations: timed_operations, timed_elements: size * timed_operations,
      timed_stage_export_calls: 24 * size * timed_operations,
      timed_immediately_applied_literal_factory_calls: 27 * size * timed_operations,
      untimed_oracle_keys: Enum.map(cases ++ untimed, & &1.spec["key"])})
  end
else
if workload == "eligibility" do
  # Independent untimed domain edges, including arbitrary-precision signed scores.
  huge = Integer.pow(10, 80)
  for {scores, threshold, start} <- [{[], 0, 0}, {[-huge, -1, 0, huge], -1, huge}] do
    GeneratedProfile.check!(DafnyElixir.M_RankedEligibility.df_Eligible(List.to_tuple(scores), threshold, start),
      GeneratedProfile.eligible_expected(scores, threshold, start))
  end
  sizes = if mode == "profile", do: [4096], else: [128, 512, 2048, 4096]
  for size <- sizes, {keep, threshold} <- [{"all", -size}, {"half", -11}, {"none", size}] do
    scores = for index <- 0..(size - 1), do: index - div(size, 2) - 11
    tuple = List.to_tuple(scores)
    expected = GeneratedProfile.eligible_expected(scores, threshold, 17)
    operation = fn -> DafnyElixir.M_RankedEligibility.df_Eligible(tuple, threshold, 17) end
    result = GeneratedProfile.execute(mode, operation, expected, 32)
    Map.merge(result, %{workload: "eligibility", target: "DafnyElixir.M_RankedEligibility.df_Eligible/3",
      keep: keep, size: size, threshold: threshold, start: 17, invocations_per_operation: 1,
      scores_formula: "score[index] = index - floor(size / 2) - 11",
      elements_per_operation: size, timed_invocations: result.repetitions * Map.get(result, :trials, 1),
      timed_elements: size * result.repetitions * Map.get(result, :trials, 1)})
  end
else
  Code.require_file(Path.join([harness, "examples/paired", workload, "dafny/lib/sample.ex"]))
  corpus = payload |> File.read!() |> JSON.decode!() |> Map.fetch!(workload)
  cases = corpus["cases"]
  expected = Enum.map(cases, & &1["expected"])
  inputs = Enum.map(cases, & &1["input"])
  operation = fn -> Enum.map(inputs, &Sample.evaluate/1) end
  result = GeneratedProfile.execute(mode, operation, expected, 64)
  [Map.merge(result, %{workload: workload, target: "Sample.evaluate/1", cases: cases,
    invocations_per_operation: length(cases), elements_per_operation: corpus["elements_per_operation"],
    timed_invocations: length(cases) * result.repetitions * Map.get(result, :trials, 1),
    timed_elements: corpus["elements_per_operation"] * result.repetitions * Map.get(result, :trials, 1)})]
end
end
end

IO.puts(JSON.encode!(%{environment: %{elixir: System.version(), otp: System.otp_release(),
  schedulers: System.schedulers_online(), word_size: :erlang.system_info(:wordsize)},
  generated: metadata, workload: workload, mode: mode, rows: rows}))
