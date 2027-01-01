defmodule FilterOptimizationChecks do
  alias DafnyElixir.M_FilterKernels, as: K
  alias DafnyElixir.M_FilterClients, as: C

  def equal(actual, expected, label) do
    unless actual === expected, do: raise("#{label}: expected #{inspect(expected)}, got #{inspect(actual)}")
  end

  def record(tag, value) do
    Process.put(:filter_events, [{tag, value} | Process.get(:filter_events, [])])
    value
  end

  def events, do: Process.get(:filter_events, []) |> Enum.reverse()

  def observe(fun) do
    Process.put(:filter_events, [])
    value = fun.()
    {value, events()}
  end

  def raises(fun, exception, message) do
    try do
      fun.()
      raise "expected #{inspect(exception)}: #{message}"
    rescue
      error ->
        equal(error.__struct__, exception, "exception class")
        equal(Exception.message(error), message, "exception message")
    end
  end

  def values_and_captures do
    huge = Integer.pow(10, 100)
    xs = {-huge, -2, 0, 7, huge}
    p = fn x -> x >= 0 end
    f = fn x -> x * 3 - 2 end
    equal(K.df_Select(xs, p), {0, 7, huge}, "generic selection")
    equal(K.df_Choose(p, xs, f), {-2, 19, huge * 3 - 2}, "mapped selection/sequence middle")
    equal(K.df_Inverted(fn x -> x < 0 end, f, xs), {-2, 19, huge * 3 - 2}, "inversion/sequence last")
    equal(K.df_GhostChoose(xs, p, f), {-2, 19, huge * 3 - 2}, "changed ghost arguments erased")
    equal(C.df_GhostMapped(xs, 0), {-2, 19, huge * 3 - 2}, "verified ghost caller")
    equal(K.df_Select(xs, fn _ -> true end), xs, "all selected")
    equal(K.df_Select(xs, fn _ -> false end), {}, "none selected")
    equal(K.df_Choose(fn _ -> false end, xs, nil), {}, "discarded heads never applied")
    equal(C.df_Booleans({false, true, false, true}), {false, false}, "generic strict bool elements")
    equal(C.df_Nested({{}, {1, -2}, {-huge}, {0, huge}}), {{1}, {}, {0, huge}}, "nested tuple ABI")
    equal(K.df_Select({true, false, 1, 1.0}, fn _ -> true end), {true, false, 1, 1.0}, "no element coercion")
    equal(K.df_Strict({1, 1.0, true, 0, false}, 1), {1}, "strict equality predicate")
    equal(K.df_Strict({1, 1.0, true, 0, false}, 0), {0}, "boolean is not numeric zero")
    equal(K.df_Map(xs, f), List.to_tuple(Enum.map(Tuple.to_list(xs), f)), "existing map behavior")

    Process.put(:filter_predicate_closures, [])
    predicate = fn closure ->
      Process.put(:filter_predicate_closures, [closure | Process.get(:filter_predicate_closures)])
      record(:predicate_capture, closure.(0))
      closure.(0) >= 4
    end
    {closures, trace} = observe(fn -> K.df_Closures({4, -2, 7}, predicate, &record(:deferred_head, &1)) end)
    equal(trace, [{:predicate_capture, 7}, {:predicate_capture, 0}, {:predicate_capture, 8}], "predicate closure calls only during traversal")
    equal(tuple_size(closures), 2, "only selected closures returned")
    equal(elem(closures, 1).(10), 27, "last kept head captures original index")
    equal(elem(closures, 0).(20), 54, "first kept head captures original index")
    equal(events(), trace ++ [{:deferred_head, 27}, {:deferred_head, 54}], "head closure bodies remain deferred")
    retained = Process.get(:filter_predicate_closures) |> Enum.reverse()
    equal(Enum.map(retained, & &1.(100)), [107, 100, 108], "predicate closures retain each original cursor")
    equal(C.df_Captures({4, -2, 7}, 1), {70, 36}, "compiled mapped closure invocation")

    whole = K.df_WholeClosure({4, -2, 7}, fn _ -> true end)
    equal(Enum.map(Tuple.to_list(whole), & &1.(0)), [{4, -2, 7}, {-2, 7}, {7}], "whole sequence closure escape uses actual suffixes")
  end

  def effects do
    p = fn x -> record(:predicate, x); x >= 0 end
    f = &record(:head, &1)
    expected = {{4, 7}, [{:predicate, 4}, {:head, 4}, {:predicate, -2}, {:predicate, 7}, {:head, 7}]}
    equal(observe(fn -> K.df_Choose(p, {4, -2, 7}, f) end), expected, "predicate once/head only when kept")
    equal(observe(fn -> K.df_GhostChoose({4, -2, 7}, p, f) end), expected, "ghost filter effect order")
    inverse = fn x -> record(:predicate, x); x < 0 end
    equal(observe(fn -> K.df_Inverted(inverse, f, {4, -2, 7}) end), expected, "inverted branches retain order")
    equal(observe(fn -> K.df_Select({4, -2, 7}, p) end),
      {{4, 7}, [{:predicate, 4}, {:predicate, -2}, {:predicate, 7}]}, "identity selection predicate count")
    equal(observe(fn -> K.df_HeadLength({4, -2, 7}, fn x -> record(:predicate, x); x >= 4 end, f) end),
      {{7, 8}, [{:predicate, 7}, {:head, 4}, {:head, 3}, {:predicate, 0}, {:predicate, 8}, {:head, 7}, {:head, 1}]},
      "predicate before both head expressions; remaining length")

    Process.put(:filter_counter, 0)
    changing = fn x ->
      record(:predicate, x)
      n = Process.get(:filter_counter) + 1
      Process.put(:filter_counter, n)
      rem(n, 2) == 1
    end
    equal(observe(fn -> K.df_Choose(changing, {2, 2, 2}, f) end),
      {{2, 2}, [{:predicate, 2}, {:head, 2}, {:predicate, 2}, {:predicate, 2}, {:head, 2}]}, "equal input does not allow CSE/hoisting")

    # Ordinary source conditionals use Elixir if semantics. Inversion must not
    # introduce not/boolean coercion for deliberately foreign callback returns.
    equal(K.df_Choose(fn _ -> :foreign_truthy end, {4}, f), {4}, "foreign truthy predicate")
    equal(K.df_Inverted(fn _ -> :foreign_truthy end, f, {4}), {}, "inverted foreign truthy predicate")
    equal(K.df_Inverted(fn _ -> nil end, f, {4}), {4}, "inverted nil predicate")
  end

  def nonmatching do
    p = fn x -> record(:predicate, x); x >= 0 end
    f = &record(:head, &1)
    xs = {4, -2, 7}
    equal(observe(fn -> K.df_WholePredicate(xs, fn ys -> record(:suffix, ys); tuple_size(ys) != 2 end, f) end),
      {{4, 7}, [{:suffix, xs}, {:head, 4}, {:suffix, {-2, 7}}, {:suffix, {7}}, {:head, 7}]}, "whole predicate receives suffix")
    equal(observe(fn -> K.df_WholeHead(xs, p, fn ys -> record(:suffix, ys); tuple_size(ys) end) end),
      {{3, 1}, [{:predicate, 4}, {:suffix, xs}, {:predicate, -2}, {:predicate, 7}, {:suffix, {7}}]}, "whole head receives suffix")
    equal(observe(fn -> K.df_Changed(xs, 10, p, f) end),
      {{14, 9, 19}, [{:predicate, 14}, {:head, 14}, {:predicate, 9}, {:head, 9}, {:predicate, 19}, {:head, 19}]}, "changed recursive argument")
    equal(observe(fn -> K.df_MultiHead(xs, p, f) end),
      {{4, -4, 7, -7}, [{:predicate, 4}, {:head, 4}, {:head, -4}, {:predicate, -2}, {:predicate, 7}, {:head, 7}, {:head, -7}]}, "multiple heads")
    equal(observe(fn -> K.df_Reverse(xs, p, f) end),
      {{7, 4}, [{:predicate, 4}, {:predicate, -2}, {:predicate, 7}, {:head, 7}, {:head, 4}]}, "recursive-first concat order")
    equal(observe(fn -> K.df_OtherIndex(xs, p, f) end),
      {{-2, 7}, [{:predicate, -2}, {:predicate, 7}, {:head, -2}, {:predicate, 7}, {:head, 7}]}, "other index predicate")
    equal(observe(fn -> K.df_AlternateGuard(xs, p, f) end),
      {{4, 7}, [{:predicate, 4}, {:head, 4}, {:predicate, -2}, {:predicate, 7}, {:head, 7}]}, "noncanonical guard")
    equal(observe(fn -> K.df_SkipTwo({4, -2, 7, 9, 11}, p, f) end),
      {{4, 7}, [{:predicate, 4}, {:head, 4}, {:predicate, 7}, {:head, 7}]}, "nonunit tail")
    equal(observe(fn -> K.df_UnequalTails({-2, 4, 7}, p, f) end),
      {{7}, [{:predicate, -2}, {:predicate, 7}, {:head, 7}]}, "different branch tails")
  end

  def errors do
    forbidden = fn _ -> raise "forbidden callback" end
    runs = [
      fn xs, p, _f -> K.df_Select(xs, p) end,
      fn xs, p, f -> K.df_Choose(p, xs, f) end,
      fn xs, p, f -> K.df_Inverted(p, f, xs) end,
      fn xs, p, f -> K.df_GhostChoose(xs, p, f) end,
      fn xs, p, f -> K.df_HeadLength(xs, p, f) end,
      fn xs, p, f -> K.df_Closures(xs, p, f) end,
      fn xs, p, f -> K.df_WholePredicate(xs, p, f) end,
      fn xs, p, f -> K.df_WholeHead(xs, p, f) end,
      fn xs, p, f -> K.df_Changed(xs, 0, p, f) end,
      fn xs, p, f -> K.df_MultiHead(xs, p, f) end,
      fn xs, p, f -> K.df_Reverse(xs, p, f) end,
      fn xs, p, f -> K.df_OtherIndex(xs, p, f) end,
      fn xs, p, f -> K.df_AlternateGuard(xs, p, f) end,
      fn xs, p, f -> K.df_SkipTwo(xs, p, f) end,
      fn xs, p, f -> K.df_UnequalTails(xs, p, f) end
    ]
    for run <- runs do
      equal(run.({}, forbidden, forbidden), {}, "empty filter invokes nothing")
      equal(run.({}, nil, nil), {}, "empty filter need not apply callbacks")
      for invalid <- [[], [1], nil, false, 3, %{value: 1}] do
        equal(observe(fn -> raises(fn -> run.(invalid, forbidden, forbidden) end,
          ArgumentError, "Dafny sequence must be a tuple") end), {nil, []}, "invalid sequence fails before callbacks")
      end
    end

    for {label, run} <- [
      {"choose", fn p, f -> K.df_Choose(p, {4, -2, 7}, f) end},
      {"ghost", fn p, f -> K.df_GhostChoose({4, -2, 7}, p, f) end},
      {"inverted", fn p, f -> K.df_Inverted(fn x -> not p.(x) end, f, {4, -2, 7}) end}
    ] do
      predicate = fn x -> record(:predicate, x); if x == -2, do: raise(ArgumentError, "predicate-stop"), else: true end
      observe(fn -> raises(fn -> run.(predicate, &record(:head, &1)) end, ArgumentError, "predicate-stop") end)
      equal(events(), [{:predicate, 4}, {:head, 4}, {:predicate, -2}], "#{label} predicate exception stops before head/next element")
      head = fn x -> record(:head, x); if x == -2, do: raise(ArgumentError, "head-stop"), else: x end
      observe(fn -> raises(fn -> run.(fn x -> record(:predicate, x); true end, head) end, ArgumentError, "head-stop") end)
      equal(events(), [{:predicate, 4}, {:head, 4}, {:predicate, -2}, {:head, -2}], "#{label} head exception stops before next predicate")
    end

    {caught, trace} = observe(fn ->
      try do
        K.df_Choose(fn x -> record(:predicate, x); if x == -2, do: throw({:stop, x}), else: true end,
          {4, -2, 7}, &record(:head, &1))
      catch
        :throw, value -> value
      end
    end)
    equal(caught, {:stop, -2}, "predicate throw propagated")
    equal(trace, [{:predicate, 4}, {:head, 4}, {:predicate, -2}], "throw stops traversal")
    failing_second_head = fn x -> record(:head, x); if x == 3, do: raise(ArgumentError, "second-head-stop"), else: x end
    observe(fn -> raises(fn -> K.df_HeadLength({4, -2, 7}, fn x -> record(:predicate, x); true end, failing_second_head) end,
      ArgumentError, "second-head-stop") end)
    equal(events(), [{:predicate, 7}, {:head, 4}, {:head, 3}], "exception preserves evaluation inside mapped head")
  end

  def repeat(0, _fun, _input, value), do: value
  def repeat(n, fun, input, _value), do: repeat(n - 1, fun, input, fun.(input))

  def reduction_sample(fun, input, expected) do
    owner = self()
    token = make_ref()
    {pid, monitor} = spawn_monitor(fn ->
      equal(fun.(input), expected, "scaling warmup value")
      :erlang.garbage_collect()
      {:reductions, before} = Process.info(self(), :reductions)
      result = repeat(16, fun, input, {})
      {:reductions, after_count} = Process.info(self(), :reductions)
      equal(result, expected, "scaling measured value")
      send(owner, {token, after_count - before})
    end)
    result = receive do
      {^token, count} -> count
      {:DOWN, ^monitor, :process, ^pid, reason} -> raise "scaling worker failed: #{inspect(reason)}"
    end
    receive do
      {:DOWN, ^monitor, :process, ^pid, :normal} -> :ok
      {:DOWN, ^monitor, :process, ^pid, reason} -> raise "scaling worker failed: #{inspect(reason)}"
    end
    result
  end

  def reductions do
    for {label, fun, expected} <- [
      {"select-all", fn xs -> K.df_Select(xs, fn _ -> true end) end, fn values -> values end},
      {"select-none", fn xs -> K.df_Select(xs, fn _ -> false end) end, fn _ -> [] end},
      {"filter-map", fn xs -> K.df_Choose(fn x -> rem(x, 2) == 0 end, xs, &(&1 * 3 - 2)) end,
        fn values -> values |> Enum.filter(&(rem(&1, 2) == 0)) |> Enum.map(&(&1 * 3 - 2)) end},
      {"inverted", fn xs -> K.df_Inverted(fn x -> rem(x, 2) != 0 end, &(&1 * 3 - 2), xs) end,
        fn values -> values |> Enum.filter(&(rem(&1, 2) == 0)) |> Enum.map(&(&1 * 3 - 2)) end},
      {"existing-map", fn xs -> K.df_Map(xs, &(&1 * 3 - 2)) end, fn values -> Enum.map(values, &(&1 * 3 - 2)) end}
    ] do
      counts = for size <- [128, 512] do
        values = Enum.to_list(1..size)
        input = List.to_tuple(values)
        output = List.to_tuple(expected.(values))
        for(_ <- 1..9, do: reduction_sample(fun, input, output)) |> Enum.sort() |> Enum.at(4)
      end
      [small, large] = counts
      unless small > 0 and large <= 8 * small do
        raise "#{label} reductions scale superlinearly: 128=#{small}, 512=#{large}"
      end
      %{kernel: label, small: small, large: large, samples: 9, repetitions: 16}
    end
  end

  def externs do
    module = DafnyElixir.M_FilterInterop
    Process.delete(:filter_extern_failure)
    equal(observe(fn -> apply(module, :df_Choose, [{4, -2, 7}]) end),
      {{10, 19}, [{:extern_predicate, 4}, {:extern_head, 4}, {:extern_predicate, -2}, {:extern_predicate, 7}, {:extern_head, 7}]},
      "direct extern predicate/head order")
    equal(observe(fn -> apply(module, :df_Inverted, [{4, -2, 7}]) end),
      {{-8}, [{:extern_predicate, 4}, {:extern_predicate, -2}, {:extern_head, -2}, {:extern_predicate, 7}]},
      "inverted direct extern branches")
    Process.put(:filter_extern_failure, {:predicate, -2})
    observe(fn -> raises(fn -> apply(module, :df_Choose, [{4, -2, 7}]) end, ArgumentError, "extern-predicate-stop") end)
    equal(events(), [{:extern_predicate, 4}, {:extern_head, 4}, {:extern_predicate, -2}], "extern predicate failure stops traversal")
    Process.put(:filter_extern_failure, {:head, 4})
    observe(fn -> raises(fn -> apply(module, :df_Choose, [{4, -2, 7}]) end, ArgumentError, "extern-head-stop") end)
    equal(events(), [{:extern_predicate, 4}, {:extern_head, 4}], "extern head failure stops traversal")
    Process.delete(:filter_extern_failure)
    equal(observe(fn -> apply(module, :df_Choose, [{}]) end), {{}, []}, "empty extern filter")
    equal(observe(fn -> raises(fn -> apply(module, :df_Choose, [[]]) end, ArgumentError, "Dafny sequence must be a tuple") end),
      {nil, []}, "invalid extern filter checks sequence before predicate")
    IO.puts("filter-extern-ok")
  end

  def overflow do
    p = fn x -> record(:predicate, x); x >= 0 end
    f = &record(:head, &1)
    args = [{4, -2, 7}, p, f] ++ Enum.to_list(1..250)
    equal(observe(fn -> apply(DafnyElixir.M_FilterOverflow, :df_Choose, args) end),
      {{4, 7}, [{:predicate, 4}, {:head, 4}, {:predicate, -2}, {:predicate, 7}, {:head, 7}]}, "253-argument ordinary fallback")
    IO.puts("filter-overflow-ok")
  end

  def decode(value) when is_integer(value) or is_boolean(value), do: value
  def decode(value) when is_list(value), do: value |> Enum.map(&decode/1) |> List.to_tuple()
  def encode(value) when is_integer(value) or is_boolean(value), do: value
  def encode(value) when is_tuple(value), do: value |> Tuple.to_list() |> Enum.map(&encode/1)

  def values do
    entries = MapSet.new(~w(Numbers Mapped Inverted GhostMapped Lengths Captures Adjacent Booleans Nested))
    IO.stream(:stdio, :line) |> Enum.each(fn line ->
      request = JSON.decode!(line)
      unless request["module"] == "FilterClients" and MapSet.member?(entries, request["function"]),
        do: raise("unknown filter value entrypoint")
      result = apply(C, String.to_existing_atom("df_" <> request["function"]), Enum.map(request["args"], &decode/1))
      IO.puts(JSON.encode!(%{id: request["id"], value: encode(result)}))
    end)
  end

  def run do
    values_and_captures()
    effects()
    nonmatching()
    errors()
    IO.puts(JSON.encode!(%{status: "filter-optimization-ok", reductions: reductions()}))
  end
end

case System.argv() do
  [] -> FilterOptimizationChecks.run()
  ["values"] -> FilterOptimizationChecks.values()
  ["overflow"] -> FilterOptimizationChecks.overflow()
  ["extern"] -> FilterOptimizationChecks.externs()
end
