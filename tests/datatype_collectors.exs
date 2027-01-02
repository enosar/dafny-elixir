defmodule DatatypeCollectorChecks do
  alias DafnyElixir.M_DatatypeCollectors, as: K
  alias DafnyElixir.M_DatatypeCollectorClients, as: C

  def equal(actual, expected, label) do
    unless actual === expected, do: raise("#{label}: expected #{inspect(expected)}, got #{inspect(actual)}")
  end

  def ending, do: {:"DatatypeCollectors.Chain.End"}
  def link(value, next), do: {:"DatatypeCollectors.Chain.Link", value, next}
  def alt(next, value, unused \\ 99), do: {:"DatatypeCollectors.Chain.Alt", next, value, unused}
  def stop(ignored), do: {:"DatatypeCollectors.Chain.Stop", ignored}
  def input, do: link(4, alt(link(7, ending()), -2))

  def record(tag, value) do
    Process.put(:collector_events, [{tag, value} | Process.get(:collector_events, [])])
    value
  end

  def events, do: Process.get(:collector_events, []) |> Enum.reverse()

  def observe(fun) do
    Process.put(:collector_events, [])
    {fun.(), events()}
  end

  def raises(fun, exception, message \\ nil) do
    try do
      fun.()
      raise "expected #{inspect(exception)}"
    rescue
      error ->
        equal(error.__struct__, exception, "exception class")
        if message != nil, do: equal(Exception.message(error), message, "callback exception payload")
    end
    :ok
  end

  def head(value, a, b) do
    record(:head, {value, a, b})
    value * 100 + a * 10 + b
  end

  def first(n, node) do
    record(:first, {n, node})
    n
  end

  def last(n, node) do
    record(:last, {n, node})
    n
  end

  def collect(node, h \\ &head/3, u \\ &first/2, v \\ &last/2),
    do: K.df_Collect(10, node, 2, h, u, v)

  def callbacks do
    one = input()
    two = elem(one, 2)
    three = elem(two, 1)
    equal(observe(fn -> collect(one) end),
      {{502, -108, 760}, [{:head, {4, 10, 2}}, {:first, {12, one}}, {:last, {8, one}},
        {:head, {-2, 8, 12}}, {:first, {4, two}}, {:last, {20, two}},
        {:head, {7, 4, 20}}, {:first, {24, three}}, {:last, {-16, three}}]},
      "head before ordered updates; primary argument in middle; old state; selected constructor")

    Process.put(:collector_serial, 0)
    serial = fn tag, value ->
      record(tag, value)
      count = Process.get(:collector_serial) + 1
      Process.put(:collector_serial, count)
      count
    end
    equal(observe(fn -> K.df_Collect(0, one, 0,
      fn value, a, b -> serial.(:head, {value, a, b}) end,
      fn n, node -> serial.(:first, {n, node}) end,
      fn n, node -> serial.(:last, {n, node}) end) end),
      {{1, 4, 7}, [{:head, {4, 0, 0}}, {:first, {0, one}}, {:last, {0, one}},
        {:head, {-2, 3, 2}}, {:first, {-1, two}}, {:last, {5, two}},
        {:head, {7, 5, 6}}, {:first, {11, three}}, {:last, {-1, three}}]},
      "opaque globally stateful callback outputs are neither cached nor reordered")

    generic = link({1, 2}, alt(link({true}, ending()), {}, :unused))
    equal(K.df_Collect(0, generic, 0, fn value, _, _ -> value end,
      fn n, _ -> n end, fn n, _ -> n end), {{1, 2}, {}, {true}}, "generic native tuple payloads")
    captured = fn n -> n + 7 end
    equal(K.df_Values(link(captured, ending())), {captured}, "generic function payload identity")
    huge = Integer.pow(10, 100)
    equal(K.df_Values(link(huge, alt(ending(), -huge))), {huge, -huge}, "arbitrary signed integers")
    equal(K.df_Nodes(one), {one, two, three}, "returned actual current nodes preserve tagged ABI and ghost erasure")
  end

  def captures do
    {closures, trace} = observe(fn -> K.df_Carry(10, input(), &record(:prior, &1)) end)
    equal(trace, [], "returning closures does not invoke deferred callback")
    fs = Tuple.to_list(closures)
    equal(Enum.map(fs, & &1.(5)), [19, 28, 33], "old state and prior closures captured per step")
    equal(events(), [{:prior, 5}], "only original prior callback called")
    equal(Enum.map(Enum.reverse(fs), & &1.(-5)), [23, 18, 9], "reverse repeated invocation retains old bindings")
    equal(events(), [{:prior, 5}, {:prior, -5}], "deferred effects occur on every invocation")

    one = input()
    nodes = [one, elem(one, 2), elem(elem(one, 2), 1)]
    inspect_node = fn node ->
      record(:inspect, node)
      Enum.find_index(nodes, &(&1 === node)) * 100
    end
    {saved, trace} = observe(fn -> K.df_CapturedNodes(one, inspect_node) end)
    equal(trace, [], "current-node capture is deferred")
    equal(Enum.map(Tuple.to_list(saved) |> Enum.reverse(), & &1.(7)), [207, 107, 7],
      "closures retain stable actual constructor nodes")
    equal(events(), Enum.map(Enum.reverse(nodes), &{:inspect, &1}), "reverse deferred node identity")
    {values, trace} = observe(fn -> Enum.map(Tuple.to_list(saved), & &1.(-3)) end)
    equal(values, [-3, 97, 197], "saved node closures reusable in original order")
    equal(trace, Enum.map(nodes, &{:inspect, &1}), "repeated deferred node callback order")
  end

  def errors do
    forbidden = fn _ -> raise "unexpected callback" end
    forbidden_head = fn _, _, _ -> raise "unexpected head" end
    forbidden_update = fn _, _ -> raise "unexpected update" end
    for node <- [ending(), stop(:invalid_tail)] do
      equal(observe(fn -> collect(node, forbidden_head, forbidden_update, forbidden_update) end),
        {{}, []}, "base and early termination ignore unvisited data and callbacks")
      equal(collect(node, nil, nil, nil), {}, "unused callback values need not be callable")
      equal(K.df_Carry(0, node, forbidden), {}, "empty captures do not call prior")
    end
    equal(K.df_Values(link(4, stop(:invalid_tail))), {4}, "early termination after a head")
    equal(K.df_Values(alt(ending(), 7, forbidden)), {7}, "unused constructor data not evaluated or called")
    equal(K.df_Collect(0, link(:unused, ending()), 0, fn _, _, _ -> 17 end,
      fn n, _ -> n end, fn n, _ -> n end), {17}, "unused generic payload is not coerced")

    invalid = [:unknown, nil, false, [], 7, %{}, {:"DatatypeCollectors.Chain.Unknown"},
      {:"DatatypeCollectors.Chain.End", 0}, {:"DatatypeCollectors.Chain.Link", 4},
      {:"DatatypeCollectors.Chain.Link", 4, ending(), :extra},
      {:"DatatypeCollectors.Chain.Alt", ending(), 4}, {:"DatatypeCollectors.Chain.Stop"}]
    for node <- invalid do
      equal(observe(fn -> raises(fn -> collect(node, forbidden_head, forbidden_update, forbidden_update) end,
        CaseClauseError) end), {:ok, []}, "invalid tag/arity rejected before callbacks")
      equal(observe(fn -> raises(fn -> K.df_Values(node) end, CaseClauseError) end),
        {:ok, []}, "direct collector preserves match exception class")
    end
    for tail <- invalid do
      node = link(4, tail)
      equal(observe(fn -> raises(fn -> collect(node) end, CaseClauseError) end),
        {:ok, [{:head, {4, 10, 2}}, {:first, {12, node}}, {:last, {8, node}}]},
        "malformed next node fails after precisely the current callback prefix")
    end

    one = input()
    equal(observe(fn -> raises(fn -> collect(one,
      fn value, a, b -> record(:head, {value, a, b}); raise ArgumentError, "head-stop" end) end,
      ArgumentError, "head-stop") end), {:ok, [{:head, {4, 10, 2}}]}, "head failure stops every recursive argument")
    equal(observe(fn -> raises(fn -> collect(one, &head/3,
      fn n, node -> record(:first, {n, node}); raise ArgumentError, "first-stop" end) end,
      ArgumentError, "first-stop") end), {:ok, [{:head, {4, 10, 2}}, {:first, {12, one}}]},
      "earlier argument failure stops later args and nodes")
    {caught, trace} = observe(fn ->
      try do
        collect(one, &head/3, &first/2, fn n, node -> record(:last, {n, node}); throw(:last_stop) end)
      catch
        :throw, value -> value
      end
    end)
    equal(caught, :last_stop, "callback throw propagates")
    equal(trace, [{:head, {4, 10, 2}}, {:first, {12, one}}, {:last, {8, one}}],
      "last argument throw prevents next node effects")
    {caught, trace} = observe(fn ->
      try do
        collect(one, fn value, a, b -> record(:head, {value, a, b}); throw(:head_stop) end)
      catch
        :throw, value -> value
      end
    end)
    equal({caught, trace}, {:head_stop, [{:head, {4, 10, 2}}]}, "head throw precedes argument effects")

    two = elem(one, 2)
    equal(observe(fn -> raises(fn -> collect(two, &head/3,
      fn n, node -> record(:first, {n, node}); raise ArgumentError, "alternate-stop" end) end,
      ArgumentError, "alternate-stop") end), {:ok, [{:head, {-2, 2, 10}}, {:first, {8, two}}]},
      "alternate constructor evaluates only its selected update expressions")
  end

  def fallback do
    f = fn value -> record(:f, value); value * 2 end
    equal(observe(fn -> K.df_Double(input(), f) end),
      {{8, -8, -4, 4, 14, -14}, Enum.map([4, -4, -2, 2, 7, -7], &{:f, &1})},
      "multiple output heads retain left-to-right effects")
    equal(observe(fn -> K.df_Reverse(input(), f) end),
      {{14, -4, 8}, Enum.map([7, -2, 4], &{:f, &1})}, "reverse concatenation calls callbacks on unwind")
    equal(observe(fn -> K.df_Indirect(input(), f) end),
      {{8, -4, 14}, Enum.map([4, -2, 7], &{:f, &1})}, "indirect next expression retains behavior")
    equal(observe(fn -> K.df_Separate(input(), f) end),
      {{8, -4, 14, 14, -4, 14, 14}, Enum.map([4, -2, 7, 7, -2, 7, 7], &{:f, &1})},
      "separate recursive calls independently traverse the same tails")
    equal(observe(fn -> K.df_SelfArgument(input(), f) end),
      {{12, -2, 14}, Enum.map([7, -1, 7, 6, 7, -1, 7], &{:f, &1})},
      "self calls in head remain independent invocations, not redirected accumulator calls")
    equal(observe(fn -> K.df_RecursiveState(input(), 10, f) end),
      {{28, 20, 40}, Enum.map([14, 8, 17, 18, 10, 19, 20], &{:f, &1})},
      "self calls inside updated arguments remain separate traversals with their own state")
    Process.put(:collector_serial, 0)
    opaque = fn value ->
      record(:f, value)
      n = Process.get(:collector_serial) + 1
      Process.put(:collector_serial, n)
      n
    end
    equal(observe(fn -> K.df_Separate(input(), opaque) end),
      {{1, 2, 3, 4, 5, 6, 7}, Enum.map([4, -2, 7, 7, -2, 7, 7], &{:f, &1})},
      "ordinary separate calls do not assume callback purity")
    Process.put(:collector_serial, 0)
    equal(observe(fn -> K.df_LetBefore(input(), opaque) end),
      {{3, 7, 11}, Enum.map([4, -4, -2, 2, 7, -7], &{:f, &1})},
      "extra-work lets retain per-node binding before head effects")
  end

  def repeat(0, _fun, _input, value), do: value
  def repeat(n, fun, input, _value), do: repeat(n - 1, fun, input, fun.(input))

  def sample(fun, input, expected) do
    owner = self()
    token = make_ref()
    {pid, monitor} = spawn_monitor(fn ->
      equal(fun.(input), expected, "direct native ADT scaling warmup value")
      :erlang.garbage_collect()
      {:reductions, before} = Process.info(self(), :reductions)
      value = repeat(16, fun, input, {})
      {:reductions, after_count} = Process.info(self(), :reductions)
      equal(value, expected, "direct native ADT scaling measured value")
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
    [small, large] = for size <- [128, 512] do
      values = Enum.to_list(1..size)
      # Build native tagged inputs before the worker and measured interval.
      node = Enum.reduce(Enum.reverse(values), ending(), fn value, next ->
        if rem(value, 2) == 0, do: alt(next, value), else: link(value, next)
      end)
      expected = List.to_tuple(values)
      for(_ <- 1..9, do: sample(&K.df_Values/1, node, expected)) |> Enum.sort() |> Enum.at(4)
    end
    unless small > 0 and large <= 8 * small,
      do: raise("direct collector reductions scale superlinearly: 128=#{small}, 512=#{large}")
    %{kernel: "direct-native-ADT", small: small, large: large, samples: 9, repetitions: 16}
  end

  def arity do
    ending = {:"DatatypeCollectorArity.Chain.End"}
    node = Enum.reduce([7, -2, 4], ending, fn value, next ->
      {:"DatatypeCollectorArity.Chain.Link", value, next}
    end)
    for arity <- [254, 255] do
      fillers = Enum.to_list(1..(arity - 4))
      arguments = [node, 10, &record(:head, &1), &record(:update, &1)] ++ fillers
      name = String.to_existing_atom("df_Collect" <> Integer.to_string(arity))
      offset = 1 + arity - 4
      equal(observe(fn -> apply(DafnyElixir.M_DatatypeCollectorArity, name, arguments) end),
        {{14 + offset, 9 + offset, 19 + offset},
          [{:head, 14 + offset}, {:update, 11}, {:head, 9 + offset}, {:update, 12},
            {:head, 19 + offset}, {:update, 13}]},
        "#{arity}-argument public ABI and ghost erasure preserve actual returned order")
    end
    IO.puts("datatype-collector-arity-ok")
  end

  def decode(value) when is_integer(value) or is_boolean(value), do: value
  def decode(value) when is_list(value), do: value |> Enum.map(&decode/1) |> List.to_tuple()
  def encode(value) when is_integer(value) or is_boolean(value), do: value
  def encode(value) when is_tuple(value), do: value |> Tuple.to_list() |> Enum.map(&encode/1)

  def values do
    entries = MapSet.new(~w(Numbers Generic Booleans Values Captures Fallback))
    IO.stream(:stdio, :line) |> Enum.each(fn line ->
      request = JSON.decode!(line)
      unless request["module"] == "DatatypeCollectorClients" and MapSet.member?(entries, request["function"]),
        do: raise("unknown datatype collector value entrypoint")
      result = apply(C, String.to_existing_atom("df_" <> request["function"]), Enum.map(request["args"], &decode/1))
      IO.puts(JSON.encode!(%{id: request["id"], value: encode(result)}))
    end)
  end

  def run do
    callbacks()
    captures()
    errors()
    fallback()
    IO.puts(JSON.encode!(%{status: "datatype-collectors-ok", reductions: reductions()}))
  end
end

case System.argv() do
  [] -> DatatypeCollectorChecks.run()
  ["values"] -> DatatypeCollectorChecks.values()
  ["arity"] -> DatatypeCollectorChecks.arity()
end
