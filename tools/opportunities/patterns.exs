defmodule Opportunity.Patterns do
  @moduledoc false

  # ConstructorTag uses source module.datatype.constructor, not the Elixir module.
  @c0 :"PatternProbes.Choice.C0"
  @c1 :"PatternProbes.Choice.C1"
  @c2 :"PatternProbes.Choice.C2"
  @c3 :"PatternProbes.Choice.C3"
  @c4 :"PatternProbes.Choice.C4"
  @c5 :"PatternProbes.Choice.C5"
  @c6 :"PatternProbes.Choice.C6"
  @c7 :"PatternProbes.Choice.C7"
  @wide :"PatternProbes.Wide.Wide"
  @empty :"PatternProbes.Shape.Empty"
  @leaf :"PatternProbes.Shape.Leaf"
  @pair :"PatternProbes.Shape.Pair"
  @huge 1_267_650_600_228_229_401_496_703_205_376

  def cases do
    dispatch_cases() ++ checksum_cases() ++ nested_cases() ++ binding_cases()
  end

  defp entry(id, family, size, measure, baseline, candidate, expected, note) do
    %{id: "patterns_" <> id, family: family, size: size, measure: measure,
      baseline: baseline, candidate: candidate, expected: expected, note: note}
  end

  defp dispatch_cases do
    goldens = [{@c0, 17}, {@c1, -3}, {@c2, 41}, {@c3, 0},
               {@c4, 99}, {@c5, -27}, {@c6, 8}, {@c7, 63}]

    Enum.with_index(goldens)
    |> Enum.flat_map(fn {{tag, expected}, index} ->
      input = {tag}
      [
        entry("dispatch_body_#{index}", "native_case_dispatch", 8, true,
          fn -> DafnyElixir.M_PatternProbes.df_Dispatch(input) end,
          fn -> native_dispatch_body(input) end, expected,
          "Prepared nullary ADT; native body case. Inspect BEAM before claiming different dispatch work."),
        entry("dispatch_heads_#{index}", "native_case_dispatch", 8, true,
          fn -> DafnyElixir.M_PatternProbes.df_Dispatch(input) end,
          fn -> native_dispatch_heads(input) end, expected,
          "Valid-input equivalence only: unmatched public inputs change CaseClauseError to FunctionClauseError.")
      ]
    end)
  end

  def native_dispatch_body(choice) do
    case choice do
      {@c0} -> 17
      {@c1} -> -3
      {@c2} -> 41
      {@c3} -> 0
      {@c4} -> 99
      {@c5} -> -27
      {@c6} -> 8
      {@c7} -> 63
    end
  end

  def native_dispatch_heads({@c0}), do: 17
  def native_dispatch_heads({@c1}), do: -3
  def native_dispatch_heads({@c2}), do: 41
  def native_dispatch_heads({@c3}), do: 0
  def native_dispatch_heads({@c4}), do: 99
  def native_dispatch_heads({@c5}), do: -27
  def native_dispatch_heads({@c6}), do: 8
  def native_dispatch_heads({@c7}), do: 63

  defp checksum_cases do
    rows = [
      {"zero", {@wide, 0, 0, 0, 0, 0, 0, 0, 0}, 0, false},
      {"ascending", {@wide, 1, 2, 3, 4, 5, 6, 7, 8}, 197, true},
      {"signed", {@wide, -4, -3, -2, -1, 0, 1, 2, 3}, 17, false},
      {"large", {@wide, @huge, @huge, @huge, @huge, @huge, @huge, @huge, @huge}, 36 * @huge, false},
      {"large_signed", {@wide, @huge, 0, 0, 0, 0, 0, 0, -@huge}, -5 * @huge, false}
    ]

    one_hot = Enum.with_index([2, 2, 3, 4, 5, 6, 7, 7])
      |> Enum.map(fn {expected, index} ->
        # Independently specified coefficient vector detects every field-order mistake.
        input = List.to_tuple([@wide | List.replace_at(List.duplicate(0, 8), index, 1)])
        {"one_hot_#{index}", input, expected, false}
      end)

    Enum.map(rows ++ one_hot, fn {id, input, expected, measure} ->
      entry("checksum_" <> id, "record_projection_binding", 8, measure,
        fn -> DafnyElixir.M_PatternProbes.df_Checksum(input) end,
        fn -> native_checksum(input) end, expected,
        "Exact ABI {PatternProbes.Wide.Wide,a,b,c,d,e,f,g,h}; ten source projections versus one body-case binding. BEAM may already share tag/arity tests.")
    end)
  end

  def native_checksum(r) do
    case r do
      {@wide, a, b, c, d, e, f, g, h} ->
        a + 2 * b + 3 * c + 4 * d + 5 * e + 6 * f + 7 * g + 8 * h + a - h
    end
  end

  defp nested_cases do
    empty = {@empty}
    leaf = {@leaf, 5}
    pair = {@pair, {@leaf, -8}, {@leaf, @huge}}
    rows = [
      {"empty", empty, 0, false},
      {"singleton_zero", {@leaf, 0}, -1, false},
      {"singleton_negative", {@leaf, -7}, -22, false},
      {"singleton_large", {@leaf, @huge}, 3 * @huge - 1, false},
      {"empty_empty", {@pair, empty, empty}, 29, true},
      {"empty_leaf", {@pair, empty, leaf}, 118, true},
      {"empty_pair", {@pair, empty, pair}, 31, true},
      {"leaf_empty", {@pair, leaf, empty}, 82, true},
      {"leaf_leaf", {@pair, {@leaf, 2}, {@leaf, 3}}, 234, true},
      {"leaf_pair", {@pair, leaf, pair}, 82, true},
      {"pair_empty", {@pair, pair, empty}, 37, true},
      {"pair_leaf", {@pair, pair, leaf}, 118, true},
      {"pair_pair", {@pair, pair, pair}, 41, true},
      {"two_negative", {@pair, {@leaf, -2}, {@leaf, -3}}, -212, false},
      {"two_large", {@pair, {@leaf, @huge}, {@leaf, @huge}}, 108 * @huge + 11, false},
      {"large_signed", {@pair, {@leaf, @huge}, {@leaf, -@huge}}, 94 * @huge + 11, false},
      {"left_negative", {@pair, {@leaf, -5}, pair}, -48, false},
      {"right_negative", {@pair, pair, {@leaf, -5}}, -72, false},
      {"left_large", {@pair, {@leaf, @huge}, pair}, 13 * @huge + 17, false},
      {"right_large", {@pair, pair, {@leaf, -@huge}}, -19 * @huge + 23, false},
      {"ignored_deep", {@pair, {@pair, pair, pair}, {@pair, empty, pair}}, 41, false}
    ]

    Enum.map(rows, fn {id, input, expected, measure} ->
      entry("nested_" <> id, "nested_constructor_patterns", 3, measure,
        fn -> DafnyElixir.M_PatternProbes.df_Nested(input) end,
        fn -> native_nested(input) end, expected,
        "Nine child-category combinations plus signed/large captures; preserve first-match precedence of overlapping Leaf/wildcard patterns. Ignored subtrees are not traversed.")
    end)
  end

  def native_nested(shape) do
    case shape do
      {@empty} -> 0
      {@leaf, x} -> x * 3 - 1
      {@pair, {@leaf, x}, {@leaf, y}} -> x * 101 + y * 7 + 11
      {@pair, {@leaf, x}, _} -> x * 13 + 17
      {@pair, _, {@leaf, y}} -> y * 19 + 23
      {@pair, {@empty}, {@empty}} -> 29
      {@pair, {@empty}, _} -> 31
      {@pair, _, {@empty}} -> 37
      {@pair, _, _} -> 41
    end
  end

  defp binding_cases do
    # Each expected value is a golden or closed form, never a generated/native call.
    rows = [{"zero", 0, 0, 0, false}, {"small", 7, 9, 55, true},
            {"negative", -7, 9, -1, false}, {"signed", 7, -9, 1, false},
            {"large", @huge, -@huge, @huge, false}]

    scalar = Enum.flat_map(rows, fn {id, x, y, let_expected, measure} ->
      [
        entry("let_" <> id, "let_and_constructor_projection", 2, measure,
          fn -> DafnyElixir.M_PatternProbes.df_SmallLet(x, y) end,
          fn -> native_small_let(x, y) end, let_expected,
          "Local sum captured by a nonescaping lambda; direct native binding preserves the arithmetic order. Inspect whether BEAM already removes singleton let tuples and closure allocation."),
        entry("construct_" <> id, "let_and_constructor_projection", 8, measure,
          fn -> DafnyElixir.M_PatternProbes.df_ConstructRead(x, y) end,
          fn -> native_construct_read(x, y) end, x,
          "Make->ReadFirst uses only total integer arithmetic. Candidate evaluates every original field expression in order; no tuple is required. Not a license to drop opaque producers.")
      ]
    end)

    callbacks = Enum.flat_map([{"zero", 0, 7}, {"negative", -11, -4},
                               {"large", @huge, @huge + 7}], fn {id, x, expected} ->
      first = fn n -> n + 7 end
      unused = fn n -> n * 2 - 1 end
      [
        entry("callback_construct_" <> id, "let_and_constructor_projection", 2, false,
          fn -> DafnyElixir.M_PatternProbes.df_ReadFromCallbacks(first, unused, x) end,
          fn -> native_read_callbacks(first, unused, x) end, expected,
          "Both callbacks run exactly once, first then unused; constructing callbacks is shared input setup, not candidate preparation."),
        entry("callback_let_" <> id, "let_and_constructor_projection", 2, false,
          fn -> DafnyElixir.M_PatternProbes.df_UnusedLet(first, unused, x) end,
          fn -> native_unused_let(first, unused, x) end, expected,
          "Unused runtime let RHS is evaluated, not erased; semantics/0 also exercises effects and raises.")
      ]
    end)
    scalar ++ callbacks
  end

  def native_small_let(x, y) do
    sum = x + y
    captured = sum
    argument = sum
    (captured * 3 + argument) - y
  end

  def native_construct_read(x, y) do
    a = x
    _b = y
    _c = x + 1
    _d = y + 1
    _e = x - 1
    _f = y - 1
    _g = x + y
    _h = x - y
    a
  end

  def native_read_callbacks(first, unused, x) do
    a = first.(x)
    _b = unused.(x)
    a
  end

  def native_unused_let(first, unused, x) do
    keep = first.(x)
    _ignored = unused.(x)
    keep
  end

  def native_read_first(r) do
    case r do
      {@wide, a, _, _, _, _, _, _, _} -> a
    end
  end

  # This alternate head-pattern entry is intentionally not error-compatible.
  def native_first_head({@wide, a, _, _, _, _, _, _, _}), do: a

  def beam_targets do
    generated = "Elixir.DafnyElixir.M_PatternProbes"
    native = "Elixir.Opportunity.Patterns"
    [
      %{module: generated, function: "df_Dispatch", arity: 1, label: "Generated eight-way ADT dispatch: select_val/is_tagged_tuple?"},
      %{module: native, function: "native_dispatch_body", arity: 1, label: "Equivalent native body-case dispatch; no presumed gain"},
      %{module: native, function: "native_dispatch_heads", arity: 1, label: "Native head clauses; compare actual dispatch and failure paths"},
      %{module: generated, function: "df_Checksum", arity: 1, label: "Ten projections: repeated tag/arity tests or BEAM CSE?"},
      %{module: native, function: "native_checksum", arity: 1, label: "One tuple-pattern record binding"},
      %{module: generated, function: "df_Nested", arity: 1, label: "Dafny flattened overlapping nested patterns"},
      %{module: native, function: "native_nested", arity: 1, label: "Native nested body-case preserving clause precedence"},
      %{module: generated, function: "df_SmallLet", arity: 2, label: "Singleton let tuple wrappers and captured nonescaping lambda"},
      %{module: native, function: "native_small_let", arity: 2, label: "Direct local bindings with same evaluation order"},
      %{module: generated, function: "df_ConstructRead", arity: 2, label: "Generated Make->ReadFirst chain; remote calls/tuple elimination?"},
      %{module: generated, function: "df_ReadFirst", arity: 1, label: "Actual generated record-selector endpoint"},
      %{module: native, function: "native_construct_read", arity: 2, label: "Evaluate all total field expressions without constructing discarded tuple"}
    ]
  end

  def semantics do
    differences = Enum.flat_map([
      {"enum", fn input -> DafnyElixir.M_PatternProbes.df_Dispatch(input) end,
       &native_dispatch_body/1, &native_dispatch_heads/1,
       [:not_an_adt, {}, {:wrong_tag}, {@c0, 1}]},
      {"record_selector", fn input -> DafnyElixir.M_PatternProbes.df_ReadFirst(input) end,
       &native_read_first/1, &native_first_head/1,
       [:not_an_adt, {}, {@wide}, {:wrong_tag, 1, 2, 3, 4, 5, 6, 7, 8}]}
    ], fn {subject, generated, body_case, heads, invalids} ->
      Enum.with_index(invalids) |> Enum.map(fn {input, index} ->
        observed = %{generated: exception_name(fn -> generated.(input) end),
          native_body: exception_name(fn -> body_case.(input) end),
          native_heads: exception_name(fn -> heads.(input) end)}
        expected = %{generated: "CaseClauseError", native_body: "CaseClauseError",
          native_heads: "FunctionClauseError"}
        assert_equal!(observed, expected, subject <> " invalid input")
        %{id: "#{subject}_invalid_#{index}", observations: observed, safe_public_rewrite: false,
          limit: "Head-pattern alternative changes unmatched-input exception class; valid-input agreement does not establish public error compatibility."}
      end)
    end)

    operations = [
      {"generated_constructor", fn first, unused, x -> DafnyElixir.M_PatternProbes.df_ReadFromCallbacks(first, unused, x) end},
      {"native_constructor", &native_read_callbacks/3},
      {"generated_let", fn first, unused, x -> DafnyElixir.M_PatternProbes.df_UnusedLet(first, unused, x) end},
      {"native_let", &native_unused_let/3}
    ]
    callbacks = Enum.flat_map(operations, fn {name, operation} ->
      Enum.map([:none, :first, :unused], fn mode ->
        observed = observe_callbacks(operation, mode)
        expected = case mode do
          :none -> %{outcome: "return", value: 71, events: ["first:5", "unused:5"]}
          :first -> %{outcome: "ArgumentError", events: ["first:5"]}
          :unused -> %{outcome: "ArgumentError", events: ["first:5", "unused:5"]}
        end
        assert_equal!(observed, expected, name <> " callback evaluation")
        %{id: name <> "_" <> Atom.to_string(mode), observations: observed,
          preserves_tested_callback_behavior: true,
          limit: "This candidate retains both callback invocations exactly once in order; dropping the unused expression would be unsafe."}
      end)
    end)
    differences ++ callbacks
  end

  defp exception_name(operation) do
    try do
      operation.()
      "no exception"
    rescue
      error -> inspect(error.__struct__)
    end
  end

  defp observe_callbacks(operation, mode) do
    key = make_ref()
    Process.put(key, [])
    callback = fn label, value ->
      fn x ->
        Process.put(key, [Atom.to_string(label) <> ":" <> Integer.to_string(x) | Process.get(key)])
        if mode == label, do: raise(ArgumentError, "observed callback failure")
        value
      end
    end
    try do
      result = try do
        %{outcome: "return", value: operation.(callback.(:first, 71), callback.(:unused, -9), 5)}
      rescue
        error -> %{outcome: inspect(error.__struct__)}
      end
      Map.put(result, :events, Enum.reverse(Process.get(key)))
    after
      Process.delete(key)
    end
  end

  defp assert_equal!(actual, expected, label) do
    unless actual === expected, do: raise("#{label}: expected #{inspect(expected)}, got #{inspect(actual)}")
  end
end
