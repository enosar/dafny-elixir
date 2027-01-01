defmodule Opportunity.CallChains do
  @moduledoc false
  alias DafnyElixir.M_OpportunityCallDispatchFixtures, as: Dispatch
  alias DafnyElixir.M_OpportunityStaticChainFixtures, as: Static
  alias DafnyElixir.M_OpportunityHigherOrderCallFixtures, as: Higher
  alias DafnyElixir.Runtime

  @big 1_267_650_600_228_229_401_496_703_205_376

  # Dispatch intentionally has NO inline attribute. Both counters invoke a leaf
  # once per iteration and perform exactly one +1 after the same n-1 operation.
  def local_leaf(x), do: x + 1
  def local_wrapper(x), do: local_leaf(x)
  def local_direct_counter(0, value), do: value
  def local_direct_counter(remaining, value) do
    local_direct_counter(remaining - 1, local_leaf(value))
  end
  def local_wrapper_counter(0, value), do: value
  def local_wrapper_counter(remaining, value) do
    local_wrapper_counter(remaining - 1, local_wrapper(value))
  end

  # This is a separate static-chain experiment, not the dispatch control above.
  # All additions remain in bottom-up order; there is no x+depth shortcut here.
  @compile {:inline, [step01: 1, step02: 1, step03: 1, step04: 1, step05: 1, step06: 1, step07: 1, step08: 1, step09: 1, step10: 1, step11: 1, step12: 1, step13: 1, step14: 1, step15: 1, step16: 1, step17: 1, step18: 1, step19: 1, step20: 1, step21: 1, step22: 1, step23: 1, step24: 1, step25: 1, step26: 1, step27: 1, step28: 1, step29: 1, step30: 1, step31: 1, step32: 1]}
  defp step01(x), do: x + 1
  defp step02(x), do: step01(x) + 1
  defp step03(x), do: step02(x) + 1
  defp step04(x), do: step03(x) + 1
  defp step05(x), do: step04(x) + 1
  defp step06(x), do: step05(x) + 1
  defp step07(x), do: step06(x) + 1
  defp step08(x), do: step07(x) + 1
  defp step09(x), do: step08(x) + 1
  defp step10(x), do: step09(x) + 1
  defp step11(x), do: step10(x) + 1
  defp step12(x), do: step11(x) + 1
  defp step13(x), do: step12(x) + 1
  defp step14(x), do: step13(x) + 1
  defp step15(x), do: step14(x) + 1
  defp step16(x), do: step15(x) + 1
  defp step17(x), do: step16(x) + 1
  defp step18(x), do: step17(x) + 1
  defp step19(x), do: step18(x) + 1
  defp step20(x), do: step19(x) + 1
  defp step21(x), do: step20(x) + 1
  defp step22(x), do: step21(x) + 1
  defp step23(x), do: step22(x) + 1
  defp step24(x), do: step23(x) + 1
  defp step25(x), do: step24(x) + 1
  defp step26(x), do: step25(x) + 1
  defp step27(x), do: step26(x) + 1
  defp step28(x), do: step27(x) + 1
  defp step29(x), do: step28(x) + 1
  defp step30(x), do: step29(x) + 1
  defp step31(x), do: step30(x) + 1
  defp step32(x), do: step31(x) + 1
  def chain04(x), do: step04(x)
  def chain16(x), do: step16(x)
  def chain32(x), do: step32(x)

  def known_direct(x), do: local_leaf(x)
  def captured_specialized(x, offset), do: x + offset

  # Keep arbitrary supplied callbacks opaque. No callback body is specialized,
  # skipped, duplicated, or reordered, including callbacks with native effects.
  def map_beta(xs, f, g) do
    map_beta_cursor(xs, f, g, 0, Runtime.seq_length(xs), [])
  end
  defp map_beta_cursor(_xs, _f, _g, size, size, acc) do
    acc |> :lists.reverse() |> List.to_tuple()
  end
  defp map_beta_cursor(xs, f, g, index, size, acc) do
    first = f.(Runtime.seq_index(xs, index))
    second = g.(first)
    map_beta_cursor(xs, f, g, index + 1, size, [second | acc])
  end

  # Safe beta reduction must evaluate even the ignored second argument.
  def bound_ignored(f, g) do
    first = f.(1)
    _second = g.(2)
    first
  end

  def cases do
    dispatch_cases() ++ static_cases() ++ higher_order_cases() ++ compose_cases()
  end

  defp probe(id, family, size, measure, baseline, candidate, expected, note) do
    %{id: id, family: family, size: size, measure: measure,
      baseline: baseline, candidate: candidate, expected: expected, note: note}
  end

  defp dispatch_cases do
    endpoints =
      for {name, baseline, candidate} <- [
            {"leaf", &Dispatch.df_Leaf/1, &local_leaf/1},
            {"wrapper", &Dispatch.df_Wrapper/1, &local_wrapper/1}],
          {suffix, x, measure} <- [{"zero", 0, false}, {"negative", -19, false},
            {"big", @big, false}, {"negative_big", -@big, false}, {"scalar", 37, true}] do
        probe("calls_dispatch_#{name}_#{suffix}", "same_module_dispatch", 1, measure,
          fn -> baseline.(x) end, fn -> candidate.(x) end, x + 1,
          "One +1 only. Generated wrapper uses same-module remote leaf; native wrapper uses a local call. Remote/local hot-code replacement semantics differ.")
      end

    counters =
      for {name, baseline, candidate} <- [
            {"direct", &Dispatch.df_DirectCounter/2, &local_direct_counter/2},
            {"wrapper", &Dispatch.df_WrapperCounter/2, &local_wrapper_counter/2}],
          {suffix, n, x, measure} <- [
            {"zero", 0, -@big, false}, {"singleton", 1, -1, false},
            {"signed", 7, -11, false}, {"big", 3, @big, false},
            {"negative_big", 3, -@big, false},
            {"128", 128, -17, true}, {"512", 512, -17, true}, {"2048", 2048, -17, true}] do
        probe("calls_dispatch_#{name}_counter_#{suffix}", "same_module_dispatch", n, measure,
          fn -> baseline.(n, x) end, fn -> candidate.(n, x) end, x + n,
          "Exactly n leaf calls, n decrements, n +1 additions; no closed form. Native recursion and leaf/wrapper calls are local; generated calls are remote. Hot-code semantics differ.")
      end

    endpoints ++ counters
  end

  defp static_cases do
    for {depth, baseline, candidate} <- [
          {4, &Static.df_Step04/1, &chain04/1},
          {16, &Static.df_Step16/1, &chain16/1},
          {32, &Static.df_Step32/1, &chain32/1}],
        {suffix, x, measure} <- [{"zero", 0, false}, {"negative", -19, false},
          {"big", @big, false}, {"negative_big", -@big, false}, {"scalar", 37, true}] do
      probe("calls_static_#{depth}_#{suffix}", "static_wrapper_chains", depth, measure,
        fn -> baseline.(x) end, fn -> candidate.(x) end, x + depth,
        "Representative depth #{depth}: exactly #{depth} ordered +1 operations. Native local chain requests BEAM inlining; not a golden constant or dispatch-only result. Hot-code semantics differ.")
    end
  end

  defp higher_order_cases do
    known =
      for {variant, candidate} <- [
            {"generated_direct", &Higher.df_DirectKnown/1}, {"native_direct", &known_direct/1}],
          {suffix, x, measure} <- [{"zero", 0, false}, {"negative", -7, false},
            {"big", @big, false}, {"negative_big", -@big, false}, {"scalar", 23, true}] do
        probe("calls_known_#{variant}_#{suffix}", "known_higher_order", 1, measure,
          fn -> Higher.df_KnownApply(x) end, fn -> candidate.(x) end, x + 1,
          "KnownApply supplies the literal external capture &Generated.Increment/1 to generated Apply. Candidate is #{variant}; no captured environment is being removed in this variant.")
      end

    captured =
      for {suffix, x, offset, measure} <- [
            {"zero", 0, 0, false}, {"negative_offset", 5, -9, false},
            {"negative_input", -7, 4, false}, {"big", @big, @big + 1, false},
            {"negative_big", -@big, -@big, false}, {"scalar", 23, -7, true}] do
        probe("calls_captured_#{suffix}", "known_higher_order", 1, measure,
          fn -> Higher.df_CapturedApply(x, offset) end,
          fn -> captured_specialized(x, offset) end, x + offset,
          "Make(offset) returns a genuine capturing lambda; generated Apply invokes it. Native specializes only this statically known maker/call pair, binding caller arguments once; not arbitrary callback inlining.")
      end

    known ++ captured
  end

  defp compose_cases do
    edges = [
      compose_case("empty", {}, 3, 2, {}, false),
      compose_case("singleton", {5}, 3, 2, {16}, false),
      compose_case("signed", {-5, 0, 4}, 3, 2, {-4, 6, 14}, false),
      compose_case("captured_offsets", {2, -3}, -5, -2, {6, 16}, false),
      compose_case("big", {@big, -@big}, @big, 2, {4 * @big, 0}, false)
    ]

    measured =
      for size <- [128, 512, 2048] do
        values = for index <- 0..(size - 1), do: rem(index, 17) - 8
        expected = for index <- 0..(size - 1), do: 2 * (rem(index, 17) - 5)
        compose_case("#{size}", List.to_tuple(values), 3, 2, List.to_tuple(expected), true)
      end
    edges ++ measured
  end

  defp compose_case(suffix, xs, offset, factor, expected, measure) do
    # These inputs genuinely capture offset/factor. Compose additionally captures
    # both opaque callback values once per element in the source fixture.
    f = fn x -> x + offset end
    g = fn x -> x * factor end
    probe("calls_compose_#{suffix}", "per_element_composed_closure", tuple_size(xs), measure,
      fn -> Higher.df_MapCompose(xs, f, g) end,
      fn -> map_beta(xs, f, g) end, expected,
      "Generated source constructs Compose(f,g) and immediately applies it per head. Candidate removes only that wrapper, preserving f then g once per element and tuple materialization. Native effects/order/throws are checked separately.")
  end

  def beam_targets do
    [
      %{module: "DafnyElixir.M_OpportunityCallDispatchFixtures", function: "df_Leaf", arity: 1, label: "generated one-add leaf"},
      %{module: "DafnyElixir.M_OpportunityCallDispatchFixtures", function: "df_Wrapper", arity: 1, label: "generated same-module remote wrapper"},
      %{module: "Opportunity.CallChains", function: "local_leaf", arity: 1, label: "native equal-work leaf"},
      %{module: "Opportunity.CallChains", function: "local_wrapper", arity: 1, label: "native local wrapper without inline request"},
      %{module: "DafnyElixir.M_OpportunityStaticChainFixtures", function: "df_Step32", arity: 1, label: "generated depth-32 remote chain entry"},
      %{module: "Opportunity.CallChains", function: "chain32", arity: 1, label: "native depth-32 local inline-request chain entry"},
      %{module: "DafnyElixir.M_OpportunityHigherOrderCallFixtures", function: "df_KnownApply", arity: 1, label: "literal external capture passed to generated Apply"},
      %{module: "DafnyElixir.M_OpportunityHigherOrderCallFixtures", function: "df_Apply", arity: 2, label: "generated dynamic ApplyExpr invocation"},
      %{module: "DafnyElixir.M_OpportunityHigherOrderCallFixtures", function: "df_Make", arity: 1, label: "real offset-capturing lambda creation"},
      %{module: "DafnyElixir.M_OpportunityHigherOrderCallFixtures", function: "df_Compose", arity: 2, label: "closure captures f and g; inspect actual BEAM before allocation claims"},
      %{module: "DafnyElixir.M_OpportunityHigherOrderCallFixtures", function: "df_MapCompose", arity: 3, label: "generated public map entry; follow private cursor kernel in BEAM"},
      %{module: "Opportunity.CallChains", function: "map_beta_cursor", arity: 6, label: "native cursor with opaque f-then-g applications and no Compose wrapper"}
    ]
  end

  # These checks intentionally use foreign/native callbacks at the public ABI.
  # No observation is inferred from source text, and no purity assumption is made.
  def semantics do
    map_scenarios = [
      {"empty", {}, :normal, {:returned, {}}, []},
      {"ordered_count", {1, -2, 4}, :normal, {:returned, {8, 2, 14}},
        [{:f, 1}, {:g, 4}, {:f, -2}, {:g, 1}, {:f, 4}, {:g, 7}]},
      {"f_throw_stops_before_g", {1, 2, 3}, {:f_throw, 2}, {:thrown, {:callback, :f, 2}},
        [{:f, 1}, {:g, 4}, {:f, 2}]},
      {"g_throw_stops_before_next_element", {1, 2, 3}, {:g_throw, 5}, {:thrown, {:callback, :g, 5}},
        [{:f, 1}, {:g, 4}, {:f, 2}, {:g, 5}]}
    ]

    map_results =
      for {name, xs, mode, outcome, events} <- map_scenarios,
          {variant, operation} <- [
            {"generated", fn f, g -> Higher.df_MapCompose(xs, f, g) end},
            {"native_beta", fn f, g -> map_beta(xs, f, g) end}] do
        check_observation!("compose_#{name}_#{variant}", observe(operation, mode), {outcome, events})
      end

    argument_scenarios = [
      {"unused_still_evaluated", :normal, {:returned, 4}, [{:f, 1}, {:g, 2}]},
      {"unused_argument_throw", {:g_throw, 2}, {:thrown, {:callback, :g, 2}}, [{:f, 1}, {:g, 2}]},
      {"unused_argument_exception", {:g_raise, 2}, {:raised, ArgumentError, "ignored g failure"}, [{:f, 1}, {:g, 2}]},
      {"first_throw_skips_second", {:f_throw, 1}, {:thrown, {:callback, :f, 1}}, [{:f, 1}]}
    ]

    argument_results =
      for {name, mode, outcome, events} <- argument_scenarios,
          {variant, operation} <- [
            {"generated", &Higher.df_EvaluateIgnored/2}, {"native_bound", &bound_ignored/2}] do
        check_observation!("arguments_#{name}_#{variant}", observe(operation, mode), {outcome, events})
      end

    map_results ++ argument_results
  end

  defp observe(operation, mode) do
    key = make_ref()
    Process.put(key, [])
    f = fn value ->
      Process.put(key, [{:f, value} | Process.get(key)])
      if mode == {:f_throw, value}, do: throw({:callback, :f, value})
      value + 3
    end
    g = fn value ->
      Process.put(key, [{:g, value} | Process.get(key)])
      if mode == {:g_throw, value}, do: throw({:callback, :g, value})
      if mode == {:g_raise, value}, do: raise(ArgumentError, "ignored g failure")
      value * 2
    end
    try do
      outcome =
        try do
          {:returned, operation.(f, g)}
        rescue
          error -> {:raised, error.__struct__, Exception.message(error)}
        catch
          :throw, reason -> {:thrown, reason}
        end
      {outcome, Enum.reverse(Process.get(key))}
    after
      Process.delete(key)
    end
  end

  defp check_observation!(id, actual, expected) do
    unless actual === expected do
      raise "#{id}: expected #{inspect(expected)}, got #{inspect(actual)}"
    end
    {outcome, events} = actual
    %{id: id, status: "passed", outcome: inspect(outcome),
      f_calls: Enum.count(events, fn {callback, _} -> callback == :f end),
      g_calls: Enum.count(events, fn {callback, _} -> callback == :g end),
      events: Enum.map(events, fn {callback, value} -> %{callback: Atom.to_string(callback), argument: value} end)}
  end
end
