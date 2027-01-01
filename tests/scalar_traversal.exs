defmodule ScalarTraversalChecks do
  alias DafnyElixir.M_ScalarKernels, as: K
  alias DafnyElixir.M_ScalarClients, as: C
  alias DafnyElixir.M_TelemetrySummary, as: S

  def equal(actual, expected, label) do
    unless actual === expected, do: raise("#{label}: expected #{inspect(expected)}, got #{inspect(actual)}")
  end

  def record(tag, value) do
    Process.put(:scalar_events, [{tag, value} | Process.get(:scalar_events, [])])
    value
  end

  def events, do: Enum.reverse(Process.get(:scalar_events, []))

  def observe(fun) do
    Process.put(:scalar_events, [])
    value = fun.()
    {value, events()}
  end

  def raises(fun, exception, message) do
    try do
      fun.()
      raise "expected #{inspect(exception)}"
    rescue
      error ->
        equal(error.__struct__, exception, "exception class")
        if message != nil, do: equal(Exception.message(error), message, "exception message")
    end
  end

  def behavior do
    huge = Integer.pow(10, 100)
    equal(K.df_Subtract({10, 3, 2}), 9, "right-associated subtraction, not a left fold")
    equal(K.df_LetTail({10, 3, 2}), 9, "let-bound tail and explicit slice end")
    equal(K.df_Subtract({huge, -huge, huge}), huge * 3, "unbounded integers")
    equal(S.df_Sum({huge, -huge, 7}), 7, "real telemetry sum")
    equal(S.df_Minimum({8, -3, 5}), -3, "real let-bound minimum")
    equal(S.df_Maximum({8, -3, 5}), 8, "real let-bound maximum")
    equal(S.df_Minimum({huge}), huge, "minimum base one")
    equal(S.df_Maximum({-huge}), -huge, "maximum base one")
    equal(C.df_Generic({true, false, true}), 19, "generic sequence, last argument and erased ghost")
    equal(K.df_LastArgument(&tuple_size/1, {{1, 2}, {}, {3}}), 5, "nested tuple elements")
    equal(K.df_EqualAll({1, 1.0}, 1), false, "strict equality remains strict")
    equal(K.df_All({true, false, true}, & &1), false, "strict boolean traversal")
    equal(K.df_Any({false, true, false}, & &1), true, "strict boolean disjunction")

    before = &record(:before, &1)
    after_call = &record(:after, &1)
    equal(observe(fn -> K.df_Around({4, -2, 7}, before, after_call) end),
      {26, [{:before, 4}, {:before, -2}, {:before, 7}, {:after, 7}, {:after, -2}, {:after, 4}]},
      "opaque calls on both sides of recursive evaluation")
    equal(observe(fn -> K.df_BaseOne({4, -2, 7}, before, after_call) end),
      {8, [{:before, 3}, {:before, 2}, {:after, 7}, {:after, -5}, {:after, 8}]},
      "base-one lets preserve inward/outward order")
    equal(observe(fn -> K.df_HeadFirst({4, -2, 7}, before) end),
      {13, [{:before, 4}, {:before, -2}, {:before, 7}]}, "base-one head first")
    equal(observe(fn -> K.df_All({4, -2, 7}, fn x -> record(:predicate, x); x > 0 end) end),
      {false, [{:predicate, 4}, {:predicate, -2}]}, "and short circuit")
    equal(observe(fn -> K.df_Any({4, -2, 7}, fn x -> record(:predicate, x); x < 0 end) end),
      {true, [{:predicate, 4}, {:predicate, -2}]}, "or short circuit")

    Process.put(:scalar_count, 0)
    counter = fn x ->
      record(:base, x)
      n = Process.get(:scalar_count) + 1
      Process.put(:scalar_count, n)
      n
    end
    equal(observe(fn -> K.df_Twice({1, 2}, counter) end),
      {0, [{:base, 0}, {:base, 0}, {:base, 0}, {:base, 0}]}, "duplicate tail calls are not memoized")
    equal(Process.get(:scalar_count), 4, "each duplicate tail is evaluated")

    Process.put(:scalar_captures, [])
    capture = fn f ->
      Process.put(:scalar_captures, [f | Process.get(:scalar_captures)])
      f.(10)
    end
    equal(K.df_Capture({4, -2, 7}, capture), 25, "closure use during traversal")
    saved = Process.get(:scalar_captures) |> Enum.reverse()
    equal(Enum.map(saved, & &1.(100)), [107, 100, 108], "captured indices survive traversal")
    equal(Enum.map(saved, & &1.(-100)), [-93, -100, -92], "captures remain immutable")
  end

  def nonmatching do
    xs = {4, -2, 7}
    scalar = &record(:scalar, &1)
    suffix = fn ys -> record(:suffix, ys); tuple_size(ys) end
    equal(observe(fn -> K.df_Whole(xs, suffix) end),
      {2, [{:suffix, xs}, {:suffix, {-2, 7}}, {:suffix, {7}}]}, "whole sequence escape")
    equal(observe(fn -> K.df_Changed(xs, 10, scalar) end),
      {24, [{:scalar, 14}, {:scalar, 9}, {:scalar, 19}]}, "changed recursive argument")
    equal(observe(fn -> K.df_OtherIndex(xs, scalar) end),
      {-2, [{:scalar, -2}, {:scalar, 7}, {:scalar, 7}]}, "non-head access")
    equal(observe(fn -> K.df_TailEscape(xs, suffix) end),
      {1, [{:suffix, {-2, 7}}, {:suffix, {7}}, {:suffix, {}}]}, "suffix escape")
    equal(observe(fn -> K.df_SkipTwo({4, -2, 7, 9, 11}, scalar) end),
      {-3, [{:scalar, 4}, {:scalar, 7}]}, "non-unit tail")
    for run <- [&K.df_DeferredSelf/2, &K.df_AlternateGuard/2] do
      equal(observe(fn -> run.(xs, scalar) end),
        {13, [{:scalar, 4}, {:scalar, -2}, {:scalar, 7}]}, "deferred recursion or different guard")
    end
  end

  def errors do
    forbidden = fn _ -> raise "empty callback invoked" end
    for run <- [fn xs -> K.df_Around(xs, forbidden, forbidden) end,
                fn xs -> K.df_LastArgument(forbidden, xs) end,
                fn xs -> K.df_Divide(xs, forbidden) end,
                &K.df_Subtract/1, &K.df_LetTail/1, &S.df_Sum/1] do
      equal(run.({}), 0, "empty base zero")
      for invalid <- [[], [1], nil, false, 3, %{value: 1}] do
        raises(fn -> run.(invalid) end, ArgumentError, "Dafny sequence must be a tuple")
      end
    end
    equal(K.df_All({}, nil), true, "empty all does not apply callback")
    equal(K.df_Any({}, nil), false, "empty any does not apply callback")
    raises(fn -> K.df_All({1}, fn _ -> 1 end) end, BadBooleanError, nil)
    raises(fn -> K.df_Any({1}, fn _ -> nil end) end, BadBooleanError, nil)

    for run <- [&S.df_Minimum/1, &S.df_Maximum/1] do
      raises(fn -> run.({}) end, ArgumentError, "Dafny sequence slice must satisfy 0 <= lo <= hi <= length")
      raises(fn -> run.([]) end, ArgumentError, "Dafny sequence must be a tuple")
    end
    equal(observe(fn ->
      raises(fn -> K.df_BaseOne({}, &record(:before, &1), forbidden) end,
        ArgumentError, "Dafny sequence slice must satisfy 0 <= lo <= hi <= length")
    end) |> elem(1), [{:before, 0}], "invalid-empty executes original effects before slice failure")
    equal(observe(fn ->
      raises(fn -> K.df_HeadFirst({}, &record(:head, &1)) end,
        ArgumentError, "Dafny sequence index must be in bounds")
    end) |> elem(1), [], "invalid-empty head fails before callback")
    raises(fn -> K.df_BaseOne({}, fn _ -> raise "before-empty" end, forbidden) end,
      RuntimeError, "before-empty")

    stop = fn tag, value -> record(tag, value); raise ArgumentError, "scalar-stop" end
    equal(observe(fn ->
      raises(fn -> K.df_Around({4, -2, 7}, fn x -> if x == -2, do: stop.(:before, x), else: record(:before, x) end,
        &record(:after, &1)) end, ArgumentError, "scalar-stop")
    end) |> elem(1), [{:before, 4}, {:before, -2}], "inward exception stops traversal")
    equal(observe(fn ->
      raises(fn -> K.df_Around({4, -2, 7}, &record(:before, &1), &stop.(:after, &1)) end,
        ArgumentError, "scalar-stop")
    end) |> elem(1), [{:before, 4}, {:before, -2}, {:before, 7}, {:after, 7}], "outward exception stops unwinding")
    raises(fn -> K.df_Divide({4}, fn _ -> 1.0 end) end, ArgumentError,
      "Dafny division requires integers and a nonzero divisor")
  end

  def repeat(0, _fun, _input, result), do: result
  def repeat(n, fun, input, _result), do: repeat(n - 1, fun, input, fun.(input))

  def sample(fun, input, expected) do
    owner = self()
    token = make_ref()
    {pid, monitor} = spawn_monitor(fn ->
      repeat(4, fun, input, nil)
      :erlang.garbage_collect()
      {:reductions, before} = Process.info(self(), :reductions)
      value = repeat(16, fun, input, nil)
      {:reductions, after_count} = Process.info(self(), :reductions)
      equal(value, expected, "measured scalar result")
      send(owner, {token, after_count - before})
    end)
    result = receive do
      {^token, count} -> count
      {:DOWN, ^monitor, :process, ^pid, reason} -> raise "scalar worker failed: #{inspect(reason)}"
    end
    receive do
      {:DOWN, ^monitor, :process, ^pid, :normal} -> :ok
      {:DOWN, ^monitor, :process, ^pid, reason} -> raise "scalar worker failed: #{inspect(reason)}"
    end
    result
  end

  def reductions do
    for {name, fun, expected} <- [
          {"Sum", &S.df_Sum/1, fn n -> div(n * (n + 1), 2) end},
          {"Minimum", &S.df_Minimum/1, fn _ -> 1 end},
          {"Maximum", &S.df_Maximum/1, & &1},
          {"Subtract", &K.df_Subtract/1, fn n -> -div(n, 2) end},
          {"LetTail", &K.df_LetTail/1, fn n -> -div(n, 2) end},
          {"All", fn xs -> K.df_All(xs, fn x -> x > 0 end) end, fn _ -> true end}
        ], into: %{} do
      counts = for size <- [128, 512] do
        input = List.to_tuple(Enum.to_list(1..size))
        samples = for _ <- 1..9, do: sample(fun, input, expected.(size))
        Enum.at(Enum.sort(samples), 4)
      end
      [small, large] = counts
      unless small > 0 and large <= 8 * small,
        do: raise("scalar #{name} reductions scale superlinearly: 128=#{small}, 512=#{large}")
      {name, %{small: small, large: large}}
    end
  end

  def decode(value) when is_integer(value) or is_boolean(value), do: value
  def decode(value) when is_list(value), do: value |> Enum.map(&decode/1) |> List.to_tuple()

  def values do
    modules = %{"ScalarKernels" => K, "ScalarClients" => C, "TelemetrySummary" => S,
                "ScalarArity" => DafnyElixir.M_ScalarArity}
    IO.stream(:stdio, :line) |> Enum.each(fn line ->
      request = JSON.decode!(line)
      module = Map.fetch!(modules, request["module"])
      args = Enum.map(request["args"], &decode/1)
      value = apply(module, String.to_existing_atom("df_" <> request["function"]), args)
      IO.puts(JSON.encode!(%{id: request["id"], value: value}))
    end)
  end

  def run do
    behavior()
    nonmatching()
    errors()
    IO.puts(JSON.encode!(%{status: "scalar-traversal-ok", reductions: reductions(), samples: 9, repetitions: 16}))
  end
end

case System.argv() do
  [] -> ScalarTraversalChecks.run()
  ["values"] -> ScalarTraversalChecks.values()
end
