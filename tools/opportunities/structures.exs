defmodule Opportunity.Structures do
  @moduledoc false

  @done :"BatchAdmission.Decision.Done"
  @decision_item :"BatchAdmission.Decision.Item"
  @ranked_item :"RankedItems.Item.Item"
  @huge 1_267_650_600_228_229_401_496_703_205_376

  def cases do
    admission_boundaries() ++
      admission_scaling() ++
      insertion_boundaries() ++
      insertion_scaling() ++
      ranking_boundaries() ++
      ranking_scaling()
  end

  # Both expectations below are supplied independently of generated/native calls.
  # The ADT is already prepared when a Flags closure is captured: neither timed
  # Flags variant invokes Admit or performs any other input construction.
  defp admission_pair(id, budget, costs, expected_decision, expected_flags, measure, note) do
    size = tuple_size(costs)

    [
      %{
        id: "structures_admit_#{id}",
        family: "adt_producing_cursor",
        size: size,
        measure: measure,
        baseline: fn -> DafnyElixir.M_BatchAdmission.df_Admit(budget, costs) end,
        candidate: fn -> native_admit(budget, costs) end,
        expected: expected_decision,
        note: note
      },
      %{
        id: "structures_flags_#{id}",
        family: "adt_sequence_builder",
        size: size,
        measure: measure,
        baseline: fn -> DafnyElixir.M_BatchAdmission.df_Flags(expected_decision) end,
        candidate: fn -> native_flags(expected_decision) end,
        expected: expected_flags,
        note: "Prepared valid Decision chain; Admit excluded from both variants. " <> note
      }
    ]
  end

  defp admission_boundaries do
    [
      {"empty_zero", 0, {}, {@done, 0}, {}},
      {"empty_large", @huge, {}, {@done, @huge}, {}},
      {"zero_at_zero", 0, {0}, {@decision_item, 0, true, {@done, 0}}, {true}},
      {"singleton_equal", 7, {7}, {@decision_item, 7, true, {@done, 0}}, {true}},
      {"singleton_refused", 2, {3}, {@decision_item, 3, false, {@done, 2}}, {false}},
      {"skip_then_equal", 3, {5, 3, 0, 1},
       {@decision_item, 5, false,
        {@decision_item, 3, true,
         {@decision_item, 0, true, {@decision_item, 1, false, {@done, 0}}}}},
       {false, true, true, false}},
      {"unbounded_nat", @huge, {@huge, @huge + 1, 0, 1},
       {@decision_item, @huge, true,
        {@decision_item, @huge + 1, false,
         {@decision_item, 0, true, {@decision_item, 1, false, {@done, 0}}}}},
       {true, false, true, false}}
    ]
    |> Enum.flat_map(fn {id, budget, costs, decision, flags} ->
      admission_pair(id, budget, costs, decision, flags, false,
        "Natural-number costs/budget; explicit golden ADT and flags, including equality and zero-cost acceptance.")
    end)
  end

  defp admission_scaling do
    # Each complete period costs 18. Half the periods exactly exhaust budget;
    # afterwards only zero-cost entries can be accepted. This closed-form oracle
    # does not simulate the budget-transition loop used by either implementation.
    period = {0, 3, 0, 5, 2, 0, 7, 1}

    Enum.flat_map([128, 512, 2048], fn size ->
      half = div(size, 2)
      budget = div(size, 16) * 18
      entries = for index <- 0..(size - 1), do: {index, elem(period, rem(index, 8))}
      costs = entries |> Enum.map(fn {_index, cost} -> cost end) |> List.to_tuple()
      flags = Enum.map(entries, fn {index, cost} -> index < half or cost == 0 end)

      decision =
        entries
        |> Enum.reverse()
        |> Enum.reduce({@done, 0}, fn {index, cost}, tail ->
          {@decision_item, cost, index < half or cost == 0, tail}
        end)

      admission_pair("periodic_#{size}", budget, costs, decision, List.to_tuple(flags), true,
        "Period [0,3,0,5,2,0,7,1]; half-period budget exhaustion, then zero-cost acceptance and positive-cost skips. No pipeline/helper domain extrapolation.")
    end)
  end

  defp native_admit(budget, costs) do
    {remaining, reverse_steps} = admit_scan(costs, 0, tuple_size(costs), budget, [])

    Enum.reduce(reverse_steps, {@done, remaining}, fn {cost, accepted}, tail ->
      {@decision_item, cost, accepted, tail}
    end)
  end

  defp admit_scan(_costs, size, size, budget, reverse_steps), do: {budget, reverse_steps}

  defp admit_scan(costs, index, size, budget, reverse_steps) do
    cost = elem(costs, index)
    accepted = cost <= budget
    remaining = if accepted, do: budget - cost, else: budget
    admit_scan(costs, index + 1, size, remaining, [{cost, accepted} | reverse_steps])
  end

  defp native_flags(decision) do
    decision
    |> collect_flags([])
    |> Enum.reverse()
    |> List.to_tuple()
  end

  defp collect_flags({@done, _remaining}, reverse_flags), do: reverse_flags

  defp collect_flags({@decision_item, _cost, accepted, next}, reverse_flags) do
    collect_flags(next, [accepted | reverse_flags])
  end

  defp insertion_case(id, item, items, expected, measure, note) do
    %{
      id: "structures_insert_#{id}",
      family: "prefix_splice_cursor",
      size: tuple_size(items),
      measure: measure,
      baseline: fn -> DafnyElixir.M_StableRanking.df_Insert(item, items) end,
      candidate: fn -> native_insert(item, items) end,
      expected: expected,
      note: note
    }
  end

  defp insertion_boundaries do
    [
      {"empty", {@ranked_item, 0, -5}, {}, {{@ranked_item, 0, -5}}},
      {"singleton_front", {@ranked_item, 8, 2}, {{@ranked_item, 1, 1}},
       {{@ranked_item, 8, 2}, {@ranked_item, 1, 1}}},
      {"singleton_end", {@ranked_item, 0, -2}, {{@ranked_item, 1, 1}},
       {{@ranked_item, 1, 1}, {@ranked_item, 0, -2}}},
      {"tie_index_between", {@ranked_item, 3, 7},
       {{@ranked_item, 2, 7}, {@ranked_item, 4, 7}, {@ranked_item, 1, 0}},
       {{@ranked_item, 2, 7}, {@ranked_item, 3, 7}, {@ranked_item, 4, 7}, {@ranked_item, 1, 0}}},
      {"tie_index_front", {@ranked_item, 1, 7},
       {{@ranked_item, 2, 7}, {@ranked_item, 4, 7}},
       {{@ranked_item, 1, 7}, {@ranked_item, 2, 7}, {@ranked_item, 4, 7}}},
      {"exact_duplicate", {@ranked_item, 2, 7}, {{@ranked_item, 2, 7}},
       {{@ranked_item, 2, 7}, {@ranked_item, 2, 7}}},
      {"large_integer_front", {@ranked_item, @huge, @huge},
       {{@ranked_item, 0, -@huge}},
       {{@ranked_item, @huge, @huge}, {@ranked_item, 0, -@huge}}}
    ]
    |> Enum.map(fn {id, item, items, expected} ->
      insertion_case(id, item, items, expected, false,
        "Explicit golden insertion into a valid pre-sorted tuple; descending score, ascending index on ties.")
    end)
  end

  defp insertion_scaling do
    Enum.flat_map([128, 512, 2048], fn size ->
      ordered = for index <- 0..(size - 1), do: {@ranked_item, 2 * index, size - div(index, 4)}
      items = List.to_tuple(ordered)
      last = {@ranked_item, 2 * size + 1, -1}
      middle = div(size, 2)
      tied = {@ranked_item, 2 * middle + 1, size - div(middle, 4)}
      position = middle + 1
      {prefix, suffix} = Enum.split(ordered, position)

      [
        insertion_case("end_#{size}", last, items, List.to_tuple(ordered ++ [last]), true,
          "Pre-sorted groups of four equal scores; lowest-score insertion visits the entire nonempty input."),
        insertion_case("middle_tie_#{size}", tied, items,
          List.to_tuple(prefix ++ [tied | suffix]), true,
          "Pre-sorted groups of four equal scores; new odd index falls between adjacent even indices halfway through input.")
      ]
    end)
  end

  defp native_insert(item, items) do
    # Candidate-specific representation preparation is deliberately timed.
    item
    |> insert_cursor(Tuple.to_list(items), [])
    |> List.to_tuple()
  end

  defp insert_cursor(item, [], reverse_prefix), do: Enum.reverse(reverse_prefix, [item])

  defp insert_cursor(item, [head | tail] = rest, reverse_prefix) do
    if DafnyElixir.M_RankedItems.df_Before(item, head) do
      Enum.reverse(reverse_prefix, [item | rest])
    else
      insert_cursor(item, tail, [head | reverse_prefix])
    end
  end

  defp ranking_case(id, items, expected, measure, note) do
    %{
      id: "structures_rank_#{id}",
      family: "pure_sort_recognition",
      size: tuple_size(items),
      measure: measure,
      baseline: fn -> DafnyElixir.M_StableRanking.df_Rank(items) end,
      candidate: fn -> native_rank(items) end,
      expected: expected,
      note: "Algorithm-recognition prototype only; not a generic compiler lowering. " <> note
    }
  end

  defp ranking_boundaries do
    [
      {"empty", {}, {}},
      {"singleton", {{@ranked_item, 0, -3}}, {{@ranked_item, 0, -3}}},
      {"score_index_and_duplicate_ties",
       {{@ranked_item, 9, 4}, {@ranked_item, 2, 4}, {@ranked_item, 1, 5},
        {@ranked_item, 0, -3}, {@ranked_item, 2, 4}},
       {{@ranked_item, 1, 5}, {@ranked_item, 2, 4}, {@ranked_item, 2, 4},
        {@ranked_item, 9, 4}, {@ranked_item, 0, -3}}},
      {"large_signed_scores",
       {{@ranked_item, @huge, -@huge}, {@ranked_item, @huge + 1, @huge},
        {@ranked_item, 0, @huge}, {@ranked_item, 1, 0}},
       {{@ranked_item, 0, @huge}, {@ranked_item, @huge + 1, @huge},
        {@ranked_item, 1, 0}, {@ranked_item, @huge, -@huge}}}
    ]
    |> Enum.map(fn {id, items, expected} ->
      ranking_case(id, items, expected, false,
        "Explicit golden order; actual generated pure Before comparator, including its non-strict index tie rule.")
    end)
  end

  defp ranking_scaling do
    distributions = [
      {"dense_ties", -15, 15, fn index -> rem(index * 73 + 19, 31) - 15 end},
      {"irregular_ties", -63, 63, fn index -> rem(index * 29 + div(index, 7) * 11 + 3, 127) - 63 end}
    ]

    for {name, low, high, score_at} <- distributions,
        size <- [64, 128, 256, 512] do
      input = for index <- 0..(size - 1), do: {@ranked_item, index, score_at.(index)}

      # Bucket enumeration is an independent specification of descending score
      # and ascending index, not an invocation of Rank, Before, or native_rank.
      expected =
        for score <- high..low//-1,
            index <- 0..(size - 1),
            score_at.(index) == score do
          {@ranked_item, index, score}
        end

      ranking_case("#{name}_#{size}", List.to_tuple(input), List.to_tuple(expected), true,
        "Deterministic #{name} distribution with negative scores and repeated scores. Native stable sort calls actual generated RankedItems.Before; baseline source insertion-sort algorithm is unchanged. No callback/extern reordering claim.")
    end
  end

  defp native_rank(items) do
    items
    |> Tuple.to_list()
    |> Enum.sort(&DafnyElixir.M_RankedItems.df_Before/2)
    |> List.to_tuple()
  end
end
