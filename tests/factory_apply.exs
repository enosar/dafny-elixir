defmodule FactoryApplyChecks do
  alias DafnyElixir.M_FactoryKernels, as: K
  alias DafnyElixir.M_FactoryClients, as: C

  def equal(actual, expected, label) do
    unless actual === expected, do: raise("#{label}: expected #{inspect(expected)}, got #{inspect(actual)}")
  end

  def record(tag, value) do
    Process.put(:factory_events, [{tag, value} | Process.get(:factory_events, [])])
    value
  end

  def events, do: Process.get(:factory_events, []) |> Enum.reverse()

  def observe(fun) do
    Process.put(:factory_events, [])
    value = fun.()
    {value, events()}
  end

  def raises(fun, exception, payload \\ nil) do
    try do
      fun.()
      raise "expected #{inspect(exception)}"
    rescue
      error ->
        equal(error.__struct__, exception, "exception class")
        if payload != nil, do: equal(Exception.message(error), payload, "callback error payload")
    end
  end

  def thrown(fun, expected) do
    result = try do
      {:returned, fun.()}
    catch
      :throw, payload -> {:thrown, payload}
    end
    equal(result, {:thrown, expected}, "callback throw payload")
  end

  def ordered do
    p = &record(:p, &1)
    q = &record(:q, &1)
    r = &record(:r, &1)
    s = &record(:s, &1)
    tape = [{:p, 1}, {:q, 2}, {:r, 3}, {:s, 4}]
    equal(observe(fn -> C.df_Invoke(p, q, r, s) end), {1234, tape},
      "cross-module maker captures before application inputs")
    equal(observe(fn -> C.df_InvokeBody(p, q, r, s, fn n -> record(:body, n); -n end) end),
      {-1234, tape ++ [{:body, 1234}]}, "body callback after all creator/application inputs")
    equal(observe(fn -> C.df_InvokeUnused(p, q, r, s, &record(:body, &1)) end),
      {4, tape ++ [{:body, 4}]}, "unused creator/application arguments still evaluated")

    # Each opaque callback returns the next serial, not a pure function of its input.
    Process.put(:factory_serial, 0)
    opaque = fn tag, input ->
      record(tag, input)
      serial = Process.get(:factory_serial) + 1
      Process.put(:factory_serial, serial)
      serial
    end
    result = observe(fn -> C.df_Invoke(&opaque.(:p, &1), &opaque.(:q, &1),
      &opaque.(:r, &1), &opaque.(:s, &1)) end)
    equal(result, {1234, tape}, "opaque values occur once in source order")
    equal(Process.get(:factory_serial), 4, "no duplicated opaque calls")
    Process.put(:factory_serial, 0)
    equal(observe(fn -> C.df_InvokeUnused(&opaque.(:p, &1), &opaque.(:q, &1),
      &opaque.(:r, &1), &opaque.(:s, &1), &record(:body, &1)) end),
      {4, tape ++ [{:body, 4}]}, "unused arguments cannot be elided even when opaque")
    equal(Process.get(:factory_serial), 4, "all unused opaque arguments invoked once")
    result
  end

  def failures do
    for {run, body_value} <- [{&C.df_InvokeBody/5, 1234}, {&C.df_InvokeUnused/5, 4}] do
      tape = [{:p, 1}, {:q, 2}, {:r, 3}, {:s, 4}, {:body, body_value}]
      for stage <- 0..4, kind <- [:error, :throw] do
        {stop, _} = Enum.at(tape, stage)
        callback = fn tag ->
          fn input ->
            record(tag, input)
            if tag == stop do
              case kind do
                :error -> raise ArgumentError, "stop-#{tag}"
                :throw -> throw({:factory_stop, tag, input})
              end
            end
            input
          end
        end
        call = fn -> run.(callback.(:p), callback.(:q), callback.(:r), callback.(:s), callback.(:body)) end
        observe(fn ->
          case kind do
            :error -> raises(call, ArgumentError, "stop-#{stop}")
            :throw -> thrown(call, {:factory_stop, stop, elem(Enum.at(tape, stage), 1)})
          end
        end)
        equal(events(), Enum.take(tape, stage + 1),
          "#{kind} at #{stop} stops all later capture/application/body callbacks")
      end
    end

    # Ordinary native callable errors retain their exception classes.
    observe(fn -> raises(fn -> C.df_InvokeBody(&record(:p, &1), &record(:q, &1),
      &record(:r, &1), &record(:s, &1), nil) end, BadFunctionError) end)
    equal(events(), [{:p, 1}, {:q, 2}, {:r, 3}, {:s, 4}], "bad body called only after all inputs")
    observe(fn -> raises(fn -> C.df_InvokeBody(&record(:p, &1), &record(:q, &1),
      &record(:r, &1), &record(:s, &1), fn _, _ -> 0 end) end, BadArityError) end)
    equal(events(), [{:p, 1}, {:q, 2}, {:r, 3}, {:s, 4}], "bad body arity follows all inputs")
  end

  def adjacent do
    p = &record(:p, &1)
    q = &record(:q, &1)
    r = &record(:r, &1)
    s = &record(:s, &1)
    maker = fn a, b -> record(:maker, {a, b}); K.df_Make(a, b) end
    equal(observe(fn -> C.df_InvokeUnknown(maker, p, q, r, s) end),
      {1234, [{:p, 1}, {:q, 2}, {:maker, {1, 2}}, {:r, 3}, {:s, 4}]},
      "dynamic creator executes between capture and application arguments")
    observe(fn -> raises(fn -> C.df_InvokeUnknown(fn a, b ->
      record(:maker, {a, b}); raise ArgumentError, "maker-stop" end, p, q, r, s) end,
      ArgumentError, "maker-stop") end)
    equal(events(), [{:p, 1}, {:q, 2}, {:maker, {1, 2}}], "dynamic creator failure skips apply inputs")
    observe(fn -> thrown(fn -> C.df_InvokeUnknown(fn a, b ->
      record(:maker, {a, b}); throw(:maker_stop) end, p, q, r, s) end, :maker_stop) end)
    equal(events(), [{:p, 1}, {:q, 2}, {:maker, {1, 2}}], "dynamic creator throw skips apply inputs")
    observe(fn -> raises(fn -> C.df_InvokeUnknown(fn a, b ->
      record(:maker, {a, b}); nil end, p, q, r, s) end, BadFunctionError) end)
    equal(events(), [{:p, 1}, {:q, 2}, {:maker, {1, 2}}, {:r, 3}, {:s, 4}],
      "unknown noncallable result still evaluates application arguments before invocation")

    for {truth, expected} <- [{true, 5}, {:foreign_truthy, 5}, {false, 1}, {nil, 1}] do
      choose = fn n -> record(:choose, n); truth end
      equal(observe(fn -> C.df_InvokeConditional(choose, &record(:creator, &1), &record(:argument, &1)) end),
        {expected, [{:choose, 1}, {:creator, 2}, {:argument, 3}]},
        "nonliteral conditional factory preserves source foreign truthiness and order")
    end
    equal(observe(fn -> C.df_InvokeLet(&record(:creator, &1), &record(:argument, &1)) end),
      {13, [{:creator, 1}, {:argument, 3}]}, "let factory callback before application input")

    for stage <- [:choose, :creator, :argument] do
      callback = fn tag, result ->
        fn input ->
          record(tag, input)
          if tag == stage, do: raise(ArgumentError, "adjacent-#{tag}")
          result
        end
      end
      observe(fn -> raises(fn -> C.df_InvokeConditional(callback.(:choose, true),
        callback.(:creator, 2), callback.(:argument, 3)) end, ArgumentError, "adjacent-#{stage}") end)
      count = %{choose: 1, creator: 2, argument: 3}[stage]
      equal(events(), Enum.take([{:choose, 1}, {:creator, 2}, {:argument, 3}], count),
        "conditional creator failure preserves callback prefix")
    end
    observe(fn -> thrown(fn -> C.df_InvokeLet(fn n -> record(:creator, n); throw(:let_stop) end,
      &record(:argument, &1)) end, :let_stop) end)
    equal(events(), [{:creator, 1}], "let creator throw skips application callback")
  end

  def escaping do
    maker = C.df_EscapedFactory()
    f = maker.(10, 20)
    equal(f.(-3, 4), 11974, "escaping maker reference and native closure stay callable")
    equal(C.df_Escaped(-5, 7).(11, -13), -4203, "escaping closure uses original captures")
    equal(K.df_Ghost(2, 3).(4, 5), -52, "ghost creator formal erased at native boundary")
    equal(C.df_GenericTuple({1, -2}, {3, 4}), {1, -2, 3, 4}, "generic native tuple values")

    old = C.df_Deferred(5)
    newer = C.df_Deferred(-8)
    direct = K.df_Nested(5).(6)
    equal(old === direct, true, "wrapper preserves deferred-lambda identity and environment")
    equal(direct === K.df_Nested(5).(6), true, "repeated same factory application has same native identity")
    equal(direct === K.df_Nested(5).(7), false, "different application captures change native identity")
    equal(old === newer, false, "different creator captures change native identity")
    equal([newer.(-2), old.(-2), newer.(17), old.(17), old.(-2)], [-28, 11, 29, 68, 11],
      "deferred closures retain old captures across reverse/repeated invocation")

    opaque = fn n -> record(:passed, n); n * 9 end
    equal(C.df_Pass(opaque, 99) === opaque, true, "passed-through capture preserves exact native function identity")
    equal(observe(fn -> C.df_Pass(opaque, -99).(7) end), {63, [{:passed, 7}]},
      "passing through a function neither invokes nor replaces it")
    equal(K.df_Pass(opaque).(1) === opaque, true, "escaping pass factory returns same captured function")

    closures = for n <- [5, -8, 11], do: C.df_LambdaDeferred(n)
    equal(Enum.map(Enum.reverse(closures), & &1.(23)), [121, -88, 55],
      "captured and application lambdas keep caller state after their factory returns")
    equal(Enum.map(closures, & &1.(-71)), [55, -88, 121], "passed lambdas survive repeated invocation")

    native = for state <- [5, -8] do
      capture = fn n -> record({:capture, state}, n); state * 10 + n end
      argument = fn n -> record({:argument, state}, n); state - n end
      K.df_Compose(capture).(argument)
    end
    equal(observe(fn -> Enum.map(Enum.reverse(native), & &1.(3)) end),
      {[-88, 55], [{{:capture, -8}, 3}, {{:argument, -8}, 3}, {{:capture, 5}, 3}, {{:argument, 5}, 3}]},
      "deferred captured/application callbacks execute in body order with original captures")
  end

  def cursors do
    huge = Integer.pow(10, 100)
    equal(C.df_Mapped({4, -2, 7}, 10), {214, 109, 19}, "factory-local sequence parameter is not caller cursor")
    equal(C.df_Folded({4, -2, 7}, 10), 319, "factory-local sequence parameter in fold accumulator")
    equal(C.df_Mapped({-huge, 0, huge}, huge), {200, huge + 101, 2 * huge + 2},
      "signed arbitrary-sized creator/application arithmetic in active cursor context")
    closures = K.df_DeferredMap({4, -2, 7}, 10) |> Tuple.to_list()
    values = Enum.map(closures, & &1.(5))
    equal(values, [49, 34, 34], "deferred factory closures capture original suffix/state")
    equal(Enum.map(Enum.reverse(closures), & &1.(-5)), [24, 24, 39], "reverse/repeated suffix captures")
    equal(Enum.map(closures, & &1.(5)), values, "later closure invocations do not mutate captures")
    values
  end

  def decode(value) when is_integer(value) or is_boolean(value), do: value
  def decode(value) when is_list(value), do: value |> Enum.map(&decode/1) |> List.to_tuple()
  def encode(value) when is_integer(value) or is_boolean(value), do: value
  def encode(value) when is_tuple(value), do: value |> Tuple.to_list() |> Enum.map(&encode/1)

  def values do
    entries = MapSet.new(~w(Arithmetic Repeated Shadow GenericInt GenericBool GenericTuple Unknown Adjacent Mapped Folded CursorMap CursorFold DeferredValues RecursiveValue))
    IO.stream(:stdio, :line) |> Enum.each(fn line ->
      request = JSON.decode!(line)
      module = case {request["module"], request["function"]} do
        {"FactoryClients", name} ->
          unless MapSet.member?(entries, name), do: raise("unknown factory value entrypoint")
          C
        {"FactoryDepth", "Values"} -> DafnyElixir.M_FactoryDepth
        {"CallHeavy", "Run"} -> DafnyElixir.M_CallHeavy
        _ -> raise "unknown factory value module"
      end
      result = apply(module, String.to_existing_atom("df_" <> request["function"]), Enum.map(request["args"], &decode/1))
      IO.puts(JSON.encode!(%{id: request["id"], value: encode(result)}))
    end)
  end

  def extern do
    run = fn -> apply(DafnyElixir.M_FactoryExtern, :df_Invoke,
      [&record(:creator, &1), &record(:argument, &1)]) end
    Process.delete(:factory_native_mode)
    equal(observe(run), {98, [{:creator, 1}, {:native_make, 1}, {:argument, 2}, {:native_body, 2}]},
      "explicit native override wins over a literal Dafny lambda body")
    Process.put(:factory_native_mode, :raise)
    observe(fn -> raises(run, ArgumentError, "native-maker-stop") end)
    equal(events(), [{:creator, 1}, {:native_make, 1}],
      "native creator failure precedes application arguments")
    Process.put(:factory_native_mode, :bad)
    observe(fn -> raises(run, BadFunctionError) end)
    equal(events(), [{:creator, 1}, {:native_make, 1}, {:argument, 2}],
      "noncallable native return still evaluates application arguments")
    Process.delete(:factory_native_mode)
  end

  def run do
    {ordered, tape} = ordered()
    failures()
    adjacent()
    escaping()
    deferred = cursors()
    recursive = C.df_RecursiveValue(257)
    equal(recursive, -514, "recursive immediate factory application terminates with original result")
    equal(DafnyElixir.M_FactoryDepth.df_Values(7), {303, 6656}, "deep chain and branching creators terminate")
    IO.puts(JSON.encode!(%{ordered: ordered, tape: Enum.map(tape, fn {tag, n} -> [Atom.to_string(tag), n] end),
      deferred: deferred, recursive: recursive}))
  end
end

case System.argv() do
  [] -> FactoryApplyChecks.run()
  ["values"] -> FactoryApplyChecks.values()
  ["extern"] -> FactoryApplyChecks.extern()
end
