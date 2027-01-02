defmodule StatefulTraversalChecks do
  alias DafnyElixir.M_StatefulKernels, as: K
  alias DafnyElixir.M_StatefulClients, as: C

  def equal(actual, expected, label) do
    unless actual === expected, do: raise("#{label}: expected #{inspect(expected)}, got #{inspect(actual)}")
  end

  def record(tag, value) do
    Process.put(:stateful_events, [{tag, value} | Process.get(:stateful_events, [])])
    value
  end

  def events, do: Process.get(:stateful_events, []) |> Enum.reverse()

  def observe(fun) do
    Process.put(:stateful_events, [])
    {fun.(), events()}
  end

  def raises(fun, exception, message) do
    try do
      fun.()
      raise "expected #{inspect(exception)}: #{message}"
    rescue
      error ->
        equal(error.__struct__, exception, "exception class")
        if message != nil, do: equal(Exception.message(error), message, "callback exception payload")
    end
  end

  def callbacks do
    h = &record(:head, &1)
    u = &record(:first, &1)
    v = &record(:last, &1)
    equal(observe(fn -> K.df_Map(10, {4, -2, 7}, 2, h, u, v) end),
      {{1006, 1906, 2718}, [{:head, 1006}, {:first, 19}, {:last, 8},
        {:head, 1906}, {:first, 27}, {:last, 11}, {:head, 2718}, {:first, 46}, {:last, 16}]},
      "map head before updates; sequence middle; simultaneous OLD state updates")

    p = fn n -> record(:predicate, n); rem(n, 2) == 0 end
    expected = {{1006, 1134}, [{:predicate, 14}, {:head, 1006}, {:first, 19}, {:last, 8},
      {:predicate, 17}, {:first, 11}, {:last, 27},
      {:predicate, 18}, {:head, 1134}, {:first, 46}, {:last, -16}]}
    equal(observe(fn -> K.df_Select({4, -2, 7}, 10, 2, p, h, u, v) end), expected,
      "filter evaluates only selected branch updates, including skipped updates")
    inverse = fn n -> record(:predicate, n); rem(n, 2) != 0 end
    equal(observe(fn -> K.df_Inverted(10, inverse, {4, -2, 7}, 2, h, u, v) end), expected,
      "inverted filter with primary argument third retains order")

    # Foreign callback truthiness follows the source conditional, without not/coercion.
    equal(K.df_Select({4}, 10, 2, fn _ -> :truthy end, h, u, v), {1006}, "truthy callback")
    equal(K.df_Inverted(10, fn _ -> :truthy end, {4}, 2, h, u, v), {}, "inverted truthy callback")
    equal(K.df_Inverted(10, fn _ -> nil end, {4}, 2, h, u, v), {1006}, "inverted nil callback")

    Process.put(:stateful_counter, 0)
    opaque = fn tag, n ->
      record(tag, n)
      count = Process.get(:stateful_counter) + 1
      Process.put(:stateful_counter, count)
      count
    end
    equal(observe(fn -> K.df_Map(0, {0, 0}, 0, &opaque.(:head, &1), &opaque.(:first, &1), &opaque.(:last, &1)) end),
      {{1, 4}, [{:head, 0}, {:first, 2}, {:last, 0}, {:head, 203}, {:first, 6}, {:last, -1}]},
      "opaque callbacks are not pure, cached, duplicated or reordered")
  end

  def captures do
    huge = Integer.pow(10, 100)
    equal(K.df_Positions(-huge, {huge, 0, -huge}), {0, 1 - huge, 2 - 2 * huge}, "arbitrary signed state")
    equal(K.df_GhostMap({4, -2, 7}, 10), {14, 9, 19}, "map ghost parameter erased")
    equal(K.df_GhostSelect({4, -2, 7}, 0), {0, 0}, "distinct ghost branch updates erased")
    equal(K.df_Eligible({4, -2, 7}, 0, 17), {17, 19}, "actual-style advancing eligible positions")
    equal(K.df_GenericMap(1, {{1}, {}, {2, 3}}, 2, &tuple_size/1, & &1, & &1), {1, 0, 2}, "generic tuple elements")

    for {label, run, expected} <- [
      {"map", &K.df_Carry/3, [49, 51, 45]},
      {"filter", &K.df_FilterCarry/3, [49, 46]}
    ] do
      {closures, trace} = observe(fn -> run.({4, -2, 7}, 10, &record(:deferred, &1)) end)
      equal(trace, [], "#{label} closure creation is deferred")
      equal(Enum.map(Tuple.to_list(closures), & &1.(5)), expected, "#{label} captures old state/cursor and prior closure")
      equal(events(), [{:deferred, 5}], "only the original prior closure invokes callback")
      equal(Enum.map(Tuple.to_list(closures) |> Enum.reverse(), & &1.(-5)),
        Enum.reverse(Enum.map(expected, &(&1 - 10))), "#{label} closures survive repeated/reverse invocation")
    end
  end

  def fallback do
    f = fn xs -> record(:suffix, xs); tuple_size(xs) end
    equal(observe(fn -> K.df_Escape({4, -2, 7}, {}, f) end),
      {{0, 3, 2}, [{:suffix, {}}, {:suffix, {4, -2, 7}}, {:suffix, {-2, 7}}]},
      "updated argument escaping primary gets real suffix tuples")
    equal(observe(fn -> K.df_FilterEscape({4, -2, 7}, {}, f) end),
      {{0, 1}, [{:suffix, {}}, {:suffix, {7}}]}, "skip update suffix escapes unchanged")
    equal(K.df_SkipTwo({4, -2, 7, 9, 11}, 10), {14, 18, 23}, "nonunit map tail remains ordinary")
    equal(K.df_FilterTails({-2, 4, 7}, 10), {16}, "nonunit skipped tail remains ordinary")
    equal(K.df_SelfArgument({4, -2, 7}, 10), {14, 0, 8}, "direct self call in updated state remains ordinary")
    equal(K.df_FilterSelf({4, -2, 7}, 10), {14, 7}, "filter updated state direct self call")
    equal(observe(fn -> K.df_DeferredSelf({4, -2, 7}, &record(:initial, &1)) end),
      {{4, -2, 7}, [{:initial, 4}]}, "deferred self call in changed closure is not cursor-rewritten")
    equal(observe(fn -> K.df_FilterDeferredSelf({4, -2, 7}, &record(:initial, &1)) end),
      {{4, 7}, [{:initial, 4}]}, "filter changed closure self-reference remains ordinary")
  end

  def errors do
    forbidden = fn _ -> raise "unexpected callback" end
    runs = [
      fn xs, h, u, v -> K.df_Map(10, xs, 2, h, u, v) end,
      fn xs, h, u, v -> K.df_GenericMap(10, xs, 2, h, u, v) end,
      fn xs, h, u, v -> K.df_Select(xs, 10, 2, fn n -> record(:predicate, n); true end, h, u, v) end,
      fn xs, h, u, v -> K.df_Inverted(10, fn n -> record(:predicate, n); false end, xs, 2, h, u, v) end
    ]
    for run <- runs do
      equal(observe(fn -> run.({}, forbidden, forbidden, forbidden) end), {{}, []}, "empty traversal has no effects")
      equal(run.({}, nil, nil, nil), {}, "empty traversal does not need callable values")
      for invalid <- [[], [1], nil, false, 3, %{value: 1}] do
        equal(observe(fn -> raises(fn -> run.(invalid, forbidden, forbidden, forbidden) end,
          ArgumentError, nil) end), {nil, []}, "checked tuple length before callbacks")
      end
    end

    # Head failure precedes every updater, even the argument before the sequence.
    for run <- runs do
      observe(fn -> raises(fn -> run.({4, -2}, fn n -> record(:head, n); raise ArgumentError, "head-stop" end,
        &record(:first, &1), &record(:last, &1)) end, ArgumentError, "head-stop") end)
      unless Enum.map(events(), &elem(&1, 0)) in [[:head], [:predicate, :head]],
        do: raise("head failure ran an updater: #{inspect(events())}")

      observe(fn -> raises(fn -> run.({4, -2}, &record(:head, &1),
        fn n -> record(:first, n); raise ArgumentError, "update-stop" end, &record(:last, &1)) end,
        ArgumentError, "update-stop") end)
      unless Enum.map(events(), &elem(&1, 0)) in [[:head, :first], [:predicate, :head, :first]],
        do: raise("first updater failure ran later args/iterations: #{inspect(events())}")

      {caught, trace} = observe(fn ->
        try do
          run.({4, -2}, &record(:head, &1), &record(:first, &1), fn n -> record(:last, n); throw(:last_stop) end)
        catch
          :throw, value -> value
        end
      end)
      equal(caught, :last_stop, "updater throw propagates")
      unless Enum.map(trace, &elem(&1, 0)) in [[:head, :first, :last], [:predicate, :head, :first, :last]],
        do: raise("last updater throw ran next iteration: #{inspect(trace)}")
    end

    for inverse <- [false, true] do
      predicate = fn n -> record(:predicate, n); inverse end
      call = fn u, v ->
        if inverse, do: K.df_Inverted(10, predicate, {4, -2}, 2, forbidden, u, v),
          else: K.df_Select({4, -2}, 10, 2, predicate, forbidden, u, v)
      end
      observe(fn -> raises(fn -> call.(fn n -> record(:skip_first, n); raise ArgumentError, "skip-stop" end,
        &record(:skip_last, &1)) end, ArgumentError, "skip-stop") end)
      equal(events(), [{:predicate, 14}, {:skip_first, 2}], "skipped branch failure stops before later arg/head/iteration")
      {caught, trace} = observe(fn ->
        try do
          call.(&record(:skip_first, &1), fn n -> record(:skip_last, n); throw(:skip_stop) end)
        catch
          :throw, value -> value
        end
      end)
      equal(caught, :skip_stop, "skipped updater throw")
      equal(trace, [{:predicate, 14}, {:skip_first, 2}, {:skip_last, 12}], "skipped updates preserve source order")
    end

    p = fn n -> record(:predicate, n); raise ArgumentError, "predicate-stop" end
    observe(fn -> raises(fn -> K.df_Select({4}, 10, 2, p, forbidden, forbidden, forbidden) end,
      ArgumentError, "predicate-stop") end)
    equal(events(), [{:predicate, 14}], "predicate failure precedes head and updates")
  end

  def repeat(0, _fun, _input, value), do: value
  def repeat(n, fun, input, _value), do: repeat(n - 1, fun, input, fun.(input))

  def sample(fun, input, expected) do
    owner = self()
    token = make_ref()
    {pid, monitor} = spawn_monitor(fn ->
      equal(fun.(input), expected, "scaling warmup value")
      :erlang.garbage_collect()
      {:reductions, before} = Process.info(self(), :reductions)
      value = repeat(16, fun, input, {})
      {:reductions, after_count} = Process.info(self(), :reductions)
      equal(value, expected, "scaling measured value")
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
      {"stateful-map", fn xs -> K.df_Positions(17, xs) end, fn values -> Enum.with_index(values, fn x, i -> x + 17 + i end) end},
      {"stateful-filter", fn xs -> K.df_Eligible(xs, 0, 17) end, fn values ->
        values |> Enum.with_index() |> Enum.filter(fn {x, _} -> x >= 0 end) |> Enum.map(fn {_, i} -> 17 + i end)
      end}
    ] do
      [small, large] = for size <- [128, 512] do
        values = Enum.to_list(-div(size, 2)..(div(size, 2) - 1))
        input = List.to_tuple(values)
        output = List.to_tuple(expected.(values))
        for(_ <- 1..9, do: sample(fun, input, output)) |> Enum.sort() |> Enum.at(4)
      end
      unless small > 0 and large <= 8 * small,
        do: raise("#{label} reductions scale superlinearly: 128=#{small}, 512=#{large}")
      %{kernel: label, small: small, large: large, samples: 9, repetitions: 16}
    end
  end

  def decode(value) when is_integer(value) or is_boolean(value), do: value
  def decode(value) when is_list(value), do: value |> Enum.map(&decode/1) |> List.to_tuple()
  def encode(value) when is_integer(value) or is_boolean(value), do: value
  def encode(value) when is_tuple(value), do: value |> Tuple.to_list() |> Enum.map(&encode/1)

  def arity do
    for size <- [252, 253], selecting <- [false, true] do
      p = fn n -> record(:predicate, n); n >= 0 end
      base = if selecting, do: 5, else: 4
      arguments = [{4, -2, 7}, 10] ++ (if selecting, do: [p], else: []) ++
        [&record(:head, &1), &record(:update, &1)] ++ Enum.to_list(1..(size - base))
      name = String.to_existing_atom("df_" <> (if selecting, do: "Filter", else: "Map") <> Integer.to_string(size))
      expected = if selecting do
        {{14, 19}, [{:predicate, 4}, {:head, 14}, {:update, 11},
          {:predicate, -2}, {:update, 12}, {:predicate, 7}, {:head, 19}, {:update, 13}]}
      else
        {{14, 9, 19}, [{:head, 14}, {:update, 11}, {:head, 9}, {:update, 12}, {:head, 19}, {:update, 13}]}
      end
      equal(observe(fn -> apply(DafnyElixir.M_StatefulArity, name, arguments) end), expected,
        "stateful #{size}-argument public ABI with erased ghost")
    end
    IO.puts("stateful-arity-ok")
  end

  def values do
    entries = MapSet.new(~w(Positions Eligible Mapped StatefulMapped Selected Inverted GhostMapped GhostSelected Captures FilterCaptures Fallback))
    IO.stream(:stdio, :line) |> Enum.each(fn line ->
      request = JSON.decode!(line)
      unless request["module"] == "StatefulClients" and MapSet.member?(entries, request["function"]),
        do: raise("unknown stateful value entrypoint")
      result = apply(C, String.to_existing_atom("df_" <> request["function"]), Enum.map(request["args"], &decode/1))
      IO.puts(JSON.encode!(%{id: request["id"], value: encode(result)}))
    end)
  end

  def run do
    callbacks()
    captures()
    fallback()
    errors()
    IO.puts(JSON.encode!(%{status: "stateful-traversal-ok", reductions: reductions()}))
  end
end

case System.argv() do
  [] -> StatefulTraversalChecks.run()
  ["values"] -> StatefulTraversalChecks.values()
  ["arity"] -> StatefulTraversalChecks.arity()
end
