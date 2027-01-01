defmodule SequenceOptimizationChecks do
  alias DafnyElixir.M_SequenceKernels, as: K
  alias DafnyElixir.M_SequenceClients, as: C

  def equal(actual, expected, label) do
    unless actual === expected do
      raise "#{label}: expected #{inspect(expected)}, got #{inspect(actual)}"
    end
  end

  def record(tag, value) do
    Process.put(:sequence_events, [{tag, value} | Process.get(:sequence_events, [])])
    value
  end

  def events, do: Enum.reverse(Process.get(:sequence_events, []))

  def observe(fun) do
    Process.put(:sequence_events, [])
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

  def positive_values do
    huge = Integer.pow(10, 100)
    input = {-huge, -7, 0, 9, huge}
    values = Tuple.to_list(input)
    mapped = List.to_tuple(Enum.map(values, &(&1 * 3 - 2)))
    mapper = fn x -> x * 3 - 2 end

    equal(K.df_Map(input, mapper), mapped, "generic map")
    equal(K.df_MapLater(mapper, input), mapped, "sequence argument second")
    equal(K.df_MapLast(11, mapper, input), List.to_tuple(Enum.map(values, &(&1 * 3 + 9))), "sequence argument last")
    equal(K.df_GhostMap(input, mapper), mapped, "ghost argument erased from ABI")
    equal(C.df_Numbers(input, -2), mapped, "imported generic map")
    equal(C.df_GhostNumbers(input), List.to_tuple(Enum.map(values, &(&1 - 7))), "verified ghost caller")
    equal(K.df_Commuted(input), List.to_tuple(Enum.map(values, &(&1 * 2))), "commuted guard and explicit slice end")
    equal(K.df_QualifiedMap(input), List.to_tuple(Enum.map(values, &(&1 + 17))), "included qualified head call")
    equal(apply(K, :"df_Map'", [input]), List.to_tuple(Enum.map(values, &(&1 + 1))), "apostrophe name")
    equal(K.df_Map_(input), List.to_tuple(Enum.map(values, &(&1 - 1))), "underscore name stays distinct")
    equal(C.df_Booleans({true, false, false, true}), {false, true, true, false}, "strict booleans")
    equal(C.df_Nested({{}, {1, -2}, {huge}}), {{}, {1, -5}, {huge * 2 - 1}}, "nested tuple ABI")
    equal(K.df_Map({{}, {1, 2}, {3}}, &tuple_size/1), {0, 2, 1}, "generic sequence elements")
    equal(K.df_Map({true, false}, & &1), {true, false}, "no boolean coercion")

    # Deliberately foreign numeric representations must not weaken strict equality.
    equal(K.df_StrictEquals({1, 1.0, true, 0, 0.0, false}, 1), {true, false, false, false, false, false}, "strict equality")
    equal(K.df_StrictContains({1, 1.0, true, 0, 0.0, false}, 0), {false, false, false, true, false, false}, "strict membership")

    equal(C.df_LengthValues({8, -3, 5}), {46, 14, 20}, "head and remaining length")
    equal(K.df_ImmediateClosure({8, -3, 5}, &(&1 * 2)), {22, -2, 12}, "immediately invoked capture")

    closures = K.df_Closures({8, -3, 5})
    equal(is_tuple(closures), true, "closure sequence tuple ABI")
    equal(Enum.map(Tuple.to_list(closures), & &1.(7)), [45, 24, 22], "fresh head/length captures")
    equal(Enum.map(Tuple.to_list(closures), & &1.(-7)), [31, 10, 8], "captures survive repeated calls")
    nested = K.df_NestedClosures({8, -3, 5})
    equal(Enum.map(Tuple.to_list(nested), fn f -> f.(2).(7) end), [245, 224, 222], "nested closure capture")
    equal(C.df_ClosureValues({8, -3, 5}, -2, 7), {-155, -176, -178}, "compiled closure caller")

    {deferred, creation_events} = observe(fn -> K.df_Deferred({8, -3, 5}, &record(:deferred, &1)) end)
    equal(creation_events, [], "creating closures must not invoke their bodies")
    equal(elem(deferred, 2).(10), 16, "last deferred capture")
    equal(elem(deferred, 0).(20), 31, "first deferred capture")
    equal(elem(deferred, 1).(30), 29, "middle deferred capture")
    equal(events(), [{:deferred, 16}, {:deferred, 31}, {:deferred, 29}], "deferred call order")
  end

  def callback_order do
    callback = &record(:map, &1)

    for {label, run} <- [
          {"first", fn -> K.df_Map({4, -2, 7}, callback) end},
          {"later", fn -> K.df_MapLater(callback, {4, -2, 7}) end},
          {"last", fn -> K.df_MapLast(0, callback, {4, -2, 7}) end},
          {"ghost", fn -> K.df_GhostMap({4, -2, 7}, callback) end}
        ] do
      equal(observe(run), {{4, -2, 7}, [{:map, 4}, {:map, -2}, {:map, 7}]}, "#{label} callback order/count")
    end

    equal(observe(fn -> K.df_HeadLength({4, -2, 7}, &record(:head, &1), &record(:length, &1)) end),
      {{7, 0, 8}, [{:head, 4}, {:length, 3}, {:head, -2}, {:length, 2}, {:head, 7}, {:length, 1}]},
      "separate opaque callbacks interleave left-to-right")

    Process.put(:sequence_counter, 0)
    counted = fn tag, value ->
      record(tag, value)
      next = Process.get(:sequence_counter) + 1
      Process.put(:sequence_counter, next)
      next
    end

    equal(observe(fn -> K.df_HeadLength({2, 2, 2}, &counted.(:head, &1), &counted.(:length, &1)) end),
      {{3, 7, 11}, [{:head, 2}, {:length, 3}, {:head, 2}, {:length, 2}, {:head, 2}, {:length, 1}]},
      "identical callback arguments do not permit hoisting or CSE")

    equal(observe(fn -> K.df_ImmediateClosure({4, -2, 7}, callback) end),
      {{7, 0, 8}, [{:map, 7}, {:map, 0}, {:map, 8}]}, "immediate closure effect order")
  end

  def adjacent_shapes do
    xs = {4, -2, 7}
    scalar = &record(:scalar, &1)
    suffix = fn ys -> record(:suffix, ys); tuple_size(ys) end

    equal(observe(fn -> K.df_Whole(xs, suffix) end),
      {{3, 2, 1}, [{:suffix, {4, -2, 7}}, {:suffix, {-2, 7}}, {:suffix, {7}}]}, "whole sequence escapes")
    equal(observe(fn -> K.df_Changed(xs, 10, scalar) end),
      {{14, 9, 19}, [{:scalar, 14}, {:scalar, 9}, {:scalar, 19}]}, "changed recursive argument")
    equal(observe(fn -> K.df_Reverse(xs, scalar) end),
      {{7, -2, 4}, [{:scalar, 7}, {:scalar, -2}, {:scalar, 4}]}, "recursive concatenation evaluated first")
    equal(observe(fn -> K.df_MultiHead(xs, scalar) end),
      {{4, -4, -2, 2, 7, -7}, [{:scalar, 4}, {:scalar, -4}, {:scalar, -2}, {:scalar, 2}, {:scalar, 7}, {:scalar, -7}]},
      "multi-element head order")
    equal(observe(fn -> K.df_OtherIndex(xs, scalar) end),
      {{-2, 7, 7}, [{:scalar, -2}, {:scalar, 7}, {:scalar, 7}]}, "nonzero index")
    equal(observe(fn -> K.df_TailEscape(xs, suffix) end),
      {{2, 1, 0}, [{:suffix, {-2, 7}}, {:suffix, {7}}, {:suffix, {}}]}, "head slice escapes")
    equal(observe(fn -> K.df_AlternateGuard(xs, scalar) end),
      {{4, -2, 7}, [{:scalar, 4}, {:scalar, -2}, {:scalar, 7}]}, "different guard")
    equal(observe(fn -> K.df_SkipTwo({4, -2, 7, 9, 11}, scalar) end),
      {{4, 7}, [{:scalar, 4}, {:scalar, 7}]}, "different recursive slice")
  end

  def empty_and_errors do
    forbidden = fn _ -> raise "empty callback invoked" end

    for run <- [
          fn xs, f -> K.df_Map(xs, f) end,
          fn xs, f -> K.df_MapLater(f, xs) end,
          fn xs, f -> K.df_MapLast(9, f, xs) end,
          fn xs, f -> K.df_GhostMap(xs, f) end,
          fn xs, f -> K.df_HeadLength(xs, f, f) end,
          fn xs, f -> K.df_ImmediateClosure(xs, f) end,
          fn xs, f -> K.df_Deferred(xs, f) end,
          fn xs, f -> K.df_Whole(xs, f) end,
          fn xs, f -> K.df_Changed(xs, 3, f) end,
          fn xs, f -> K.df_Reverse(xs, f) end,
          fn xs, f -> K.df_MultiHead(xs, f) end,
          fn xs, f -> K.df_OtherIndex(xs, f) end,
          fn xs, f -> K.df_TailEscape(xs, f) end,
          fn xs, f -> K.df_AlternateGuard(xs, f) end,
          fn xs, f -> K.df_SkipTwo(xs, f) end
        ] do
      equal(run.({}, forbidden), {}, "empty tuple invokes no callback")
      equal(run.({}, nil), {}, "empty tuple need not apply callback")
      for invalid <- [[], [1], nil, false, 3, %{value: 1}] do
        raises(fn -> run.(invalid, forbidden) end, ArgumentError, "Dafny sequence must be a tuple")
      end
    end

    for run <- [&K.df_Commuted/1, &K.df_QualifiedMap/1, &K.df_Closures/1, &K.df_NestedClosures/1] do
      equal(run.({}), {}, "empty callback-free map")
      raises(fn -> run.([]) end, ArgumentError, "Dafny sequence must be a tuple")
    end

    callback = fn value ->
      record(:attempt, value)
      if value == -2, do: raise(ArgumentError, "sequence-callback-stop"), else: value
    end

    for run <- [
          fn -> K.df_Map({4, -2, 7}, callback) end,
          fn -> K.df_MapLater(callback, {4, -2, 7}) end,
          fn -> K.df_MapLast(9, callback, {4, -2, 7}) end,
          fn -> K.df_GhostMap({4, -2, 7}, callback) end,
          fn -> K.df_AlternateGuard({4, -2, 7}, callback) end
        ] do
      observe(fn -> raises(run, ArgumentError, "sequence-callback-stop") end)
      equal(events(), [{:attempt, 4}, {:attempt, -2}], "exception stops before next head")
    end

    observe(fn -> raises(fn -> K.df_Reverse({4, -2, 7}, callback) end, ArgumentError, "sequence-callback-stop") end)
    equal(events(), [{:attempt, 7}, {:attempt, -2}], "reverse exception preserves recursive-first order")

    failing_length = fn n ->
      record(:length, n)
      if n == 2, do: raise(ArgumentError, "length-callback-stop"), else: n
    end
    observe(fn -> raises(fn -> K.df_HeadLength({4, -2, 7}, &record(:head, &1), failing_length) end,
      ArgumentError, "length-callback-stop") end)
    equal(events(), [{:head, 4}, {:length, 3}, {:head, -2}, {:length, 2}], "exception between two callbacks")

    {caught, trace} = observe(fn ->
      try do
        K.df_Map({4, -2, 7}, fn n ->
          record(:throw, n)
          if n == -2, do: throw({:sequence_stop, n}), else: n
        end)
      catch
        :throw, value -> value
      end
    end)
    equal(caught, {:sequence_stop, -2}, "callback throw propagates")
    equal(trace, [{:throw, 4}, {:throw, -2}], "throw stops iteration")
  end

  def repeat(0, _input, _callback, value), do: value
  def repeat(n, input, callback, _value), do: repeat(n - 1, input, callback, K.df_Map(input, callback))

  def reduction_sample(input, expected) do
    owner = self()
    token = make_ref()
    callback = fn x -> x * 3 - 2 end
    {pid, monitor} = spawn_monitor(fn ->
      equal(K.df_Map(input, callback), expected, "reductions warmup output")
      :erlang.garbage_collect()
      {:reductions, before} = Process.info(self(), :reductions)
      value = repeat(16, input, callback, {})
      {:reductions, after_count} = Process.info(self(), :reductions)
      equal(value, expected, "reductions measured output")
      send(owner, {token, after_count - before})
    end)

    result = receive do
      {^token, reductions} -> reductions
      {:DOWN, ^monitor, :process, ^pid, reason} -> raise "reductions worker failed: #{inspect(reason)}"
    end
    receive do
      {:DOWN, ^monitor, :process, ^pid, :normal} -> :ok
      {:DOWN, ^monitor, :process, ^pid, reason} -> raise "reductions worker failed: #{inspect(reason)}"
    end
    result
  end

  def reductions do
    measurements = for size <- [128, 512] do
      input = List.to_tuple(Enum.to_list(1..size))
      expected = List.to_tuple(Enum.map(1..size, &(&1 * 3 - 2)))
      samples = for _ <- 1..9, do: reduction_sample(input, expected)
      {size, samples |> Enum.sort() |> Enum.at(4)}
    end
    [{128, small}, {512, large}] = measurements
    unless small > 0 and large <= 8 * small do
      raise "eligible map reductions scale superlinearly: 128=#{small}, 512=#{large}"
    end
    %{small_reductions: small, large_reductions: large, repetitions: 16, samples: 9}
  end

  def decode(value) when is_integer(value) or is_boolean(value), do: value
  def decode(value) when is_list(value), do: value |> Enum.map(&decode/1) |> List.to_tuple()
  def encode(value) when is_integer(value) or is_boolean(value), do: value
  def encode(value) when is_tuple(value), do: value |> Tuple.to_list() |> Enum.map(&encode/1)

  def values do
    modules = %{"SequenceKernels" => K, "SequenceClients" => C}
    entries = MapSet.new(~w(Numbers GhostNumbers LengthValues ClosureValues Commuted QualifiedMap StrictEquals StrictContains Adjacent Booleans Nested))
    IO.stream(:stdio, :line)
    |> Enum.each(fn line ->
      request = JSON.decode!(line)
      function = request["function"]
      unless MapSet.member?(entries, function), do: raise("unknown sequence value entrypoint")
      module = Map.fetch!(modules, request["module"])
      args = Enum.map(request["args"], &decode/1)
      value = apply(module, String.to_existing_atom("df_" <> function), args)
      IO.puts(JSON.encode!(%{id: request["id"], value: encode(value)}))
    end)
  end

  def run do
    positive_values()
    callback_order()
    adjacent_shapes()
    empty_and_errors()
    report = reductions() |> Map.put(:status, "sequence-optimization-ok")
    IO.puts(JSON.encode!(report))
  end
end

case System.argv() do
  [] -> SequenceOptimizationChecks.run()
  ["values"] -> SequenceOptimizationChecks.values()
end
