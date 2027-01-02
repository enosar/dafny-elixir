defmodule Opportunity.Pure do
  @moduledoc false
  alias DafnyElixir.M_OpportunityPureFixtures, as: Generated
  alias DafnyElixir.Runtime

  @big 1267650600228229401496703205376

  # Loading this file only defines the provider; all setup happens in cases/0.
  def cases do
    membership_cases() ++ hoisting_cases() ++ recursive_cse_cases() ++
      update_cases() ++ count_cases() ++ reverse_cases()
  end

  defp probe(id, family, size, measure, baseline, candidate, expected, note) do
    %{id: id, family: family, size: size, measure: measure,
      baseline: baseline, candidate: candidate, expected: expected, note: note}
  end

  defp membership_case(id, xs, members, expected, measure, note) do
    probe(id, "repeated_membership_index", tuple_size(xs), measure,
      fn -> Generated.df_Membership(xs, members) end,
      fn -> membership_index(xs, members) end, expected, note)
  end

  defp membership_index(xs, members) do
    if Runtime.seq_length(xs) == 0 do
      {}
    else
      # Index creation and both tuple conversions are charged on every query run.
      index = members |> Tuple.to_list() |> MapSet.new()
      xs |> Tuple.to_list() |> Enum.map(&MapSet.member?(index, &1)) |> List.to_tuple()
    end
  end

  defp membership_cases do
    golden = [
      membership_case("pure_membership_empty", {}, {@big, -7}, {}, false,
        "Empty queries do not eagerly construct an invariant index."),
      membership_case("pure_membership_empty_index", {-1, @big}, {}, {false, false}, false,
        "Nonempty queries against an empty invariant sequence."),
      membership_case("pure_membership_singleton", {-7}, {-7}, {true}, false,
        "Singleton negative hit."),
      membership_case("pure_membership_strict_ints", {-@big, 0, @big, -7, 13},
        {@big, -7, @big}, {false, false, true, true, false}, false,
        "Mixed hits/misses, duplicates and arbitrary-size signed integers; seq<int> only.")
    ]

    measured = for n <- [128, 512, 2048] do
      members = List.to_tuple(Enum.to_list(1..n))
      xs = List.to_tuple(for i <- 1..n, do: if(rem(i, 2) == 1, do: i, else: -i))
      # The domain is positive 1..n; all negative queries miss by specification.
      expected = List.to_tuple(for i <- 1..n, do: rem(i, 2) == 1)
      membership_case("pure_membership_mixed_#{n}", xs, members, expected, true,
        "#{n} invariant members and #{n} queries: alternating positive hits/negative misses; index build included.")
    end

    golden ++ measured
  end

  defp hoisting_case(id, xs, other, expected, measure, note) do
    probe(id, "pure_loop_invariant_hoisting", tuple_size(xs), measure,
      fn -> Generated.df_AddInvariant(xs, other) end,
      fn -> hoisted_total(xs, other) end, expected, note)
  end

  defp hoisted_total(xs, other) do
    # Do not move a computation out of a branch that the source never enters.
    if Runtime.seq_length(xs) == 0 do
      {}
    else
      # This is the ACTUAL generated sum, once per invocation, not a native sum.
      total = Generated.df_Total(other)
      xs |> Tuple.to_list() |> Enum.map(&(&1 + total)) |> List.to_tuple()
    end
  end

  defp hoisting_cases do
    golden = [
      hoisting_case("pure_hoist_empty", {}, {@big, -@big, -5}, {}, false,
        "Empty xs must not evaluate Total(other). Closed effect-free call graph."),
      hoisting_case("pure_hoist_empty_other", {-7}, {}, {-7}, false,
        "Singleton negative input and empty invariant sum."),
      hoisting_case("pure_hoist_signed_big", {@big, -@big, -5},
        {@big, -@big, 7, -10}, {@big - 3, -@big - 3, -8}, false,
        "Unbounded signed arithmetic; invariant sum is independently -3.")
    ]

    measured = for n <- [128, 512, 2048] do
      offset = div(n, 2)
      xs = List.to_tuple(for i <- 1..n, do: i - offset)
      other = List.to_tuple(Enum.to_list(1..n))
      triangular = div(n * (n + 1), 2)
      expected = List.to_tuple(for i <- 1..n, do: i - offset + triangular)
      hoisting_case("pure_hoist_total_#{n}", xs, other, expected, true,
        "#{n} map elements and #{n}-element invariant sum; triangular-number oracle, generated Total charged once inside candidate.")
    end

    golden ++ measured
  end

  defp cse_case(id, xs, expected, measure, note) do
    probe(id, "pure_recursive_cse", tuple_size(xs), measure,
      fn -> Generated.df_DuplicateTail(xs) end,
      fn -> cse_once(xs, 0, Runtime.seq_length(xs)) end, expected, note)
  end

  defp cse_once(_xs, index, size) when index == size, do: 1
  defp cse_once(xs, index, size) do
    # Retain the recurrence: recurse once, then reuse its value. No power formula.
    tail = cse_once(xs, index + 1, size)
    tail + tail
  end

  defp recursive_cse_cases do
    golden = [
      cse_case("pure_cse_empty", {}, 1, false, "Base result is one, not zero."),
      cse_case("pure_cse_singleton", {-7}, 2, false, "Singleton negative integer."),
      cse_case("pure_cse_big_signed", {@big, -@big, 0}, 8, false,
        "Values are intentionally ignored by the pure recurrence; arbitrary-size integers.")
    ]

    measured = for n <- [12, 16, 20] do
      xs = List.to_tuple(for i <- 1..n, do: if(rem(i, 2) == 0, do: -i, else: i))
      # Independent mathematical solution of T(0)=1, T(n)=2*T(n-1).
      expected = Bitwise.bsl(1, n)
      cse_case("pure_cse_duplicate_tail_#{n}", xs, expected, true,
        "Exponential current recursion bounded at length #{n}; no callback, extern or opaque-purity assumption.")
    end

    golden ++ measured
  end

  defp update_case(id, xs, start, delta, expected, measure, note) do
    probe(id, "batched_sequence_updates", tuple_size(xs), measure,
      fn -> Generated.df_UpdateSuffix(xs, start, delta) end,
      fn -> indexed_updates(xs, start, delta) end, expected, note)
  end

  defp indexed_updates(xs, start, delta) do
    # One indexed native map, rebuilding the public tuple exactly once.
    xs |> Tuple.to_list()
      |> Enum.with_index(fn value, index -> if index < start, do: value, else: value + delta end)
      |> List.to_tuple()
  end

  defp update_cases do
    golden = [
      update_case("pure_update_empty", {}, 0, -9, {}, false, "Valid empty start=0."),
      update_case("pure_update_singleton", {-7}, 0, -5, {-12}, false,
        "Negative singleton and negative delta."),
      update_case("pure_update_end", {@big, -@big}, 2, 11, {@big, -@big}, false,
        "start=length performs no updates."),
      update_case("pure_update_prefix_big", {5, -4, @big, -@big}, 2, 7,
        {5, -4, @big + 7, -@big + 7}, false,
        "Nonzero start preserves prefix; arbitrary-size signed suffix arithmetic.")
    ]

    measured = for n <- [128, 512, 2048], start <- [0, div(n, 3)] do
      xs = List.to_tuple(for i <- 0..(n - 1), do: 3 * i - 2 * n)
      # Oracle is the two arithmetic progressions specified by the untouched
      # prefix and shifted suffix, not an invocation of either implementation.
      prefix = if start == 0, do: [], else: for(i <- 0..(start - 1), do: 3 * i - 2 * n)
      suffix = for i <- start..(n - 1), do: 3 * i - 2 * n - 7
      expected = List.to_tuple(prefix ++ suffix)
      update_case("pure_update_#{n}_from_#{start}", xs, start, -7, expected, true,
        "Length #{n}, valid start #{start}; independent once-only updates, no dependencies on other indices; prefix retained.")
    end

    golden ++ measured
  end

  defp count_case(id, xs, expected, measure, note) do
    probe(id, "closed_form_length_fold", tuple_size(xs), measure,
      fn -> Generated.df_Count(xs) end,
      fn -> Runtime.seq_length(xs) end, expected, note)
  end

  defp count_cases do
    golden = [
      count_case("pure_count_empty", {}, 0, false, "Empty recurrence."),
      count_case("pure_count_negative", {-7}, 1, false, "Singleton negative integer."),
      count_case("pure_count_big_signed", {@big, -@big, 0}, 3, false,
        "Count ignores values; arbitrary-size integers.")
    ]

    measured = for n <- [128, 512, 2048] do
      xs = List.to_tuple(for i <- 1..n, do: -i)
      count_case("pure_count_length_#{n}", xs, n, true,
        "Known construction cardinality #{n}; candidate calls the checked Runtime.seq_length, not unchecked tuple_size.")
    end

    golden ++ measured
  end

  defp reverse_case(id, xs, expected, measure, note) do
    probe(id, "right_append_reverse_builder", tuple_size(xs), measure,
      fn -> Generated.df_Reverse(xs) end,
      fn -> xs |> Tuple.to_list() |> Enum.reverse() |> List.to_tuple() end,
      expected, note)
  end

  defp reverse_cases do
    golden = [
      reverse_case("pure_reverse_empty", {}, {}, false, "Empty tuple ABI."),
      reverse_case("pure_reverse_negative", {-7}, {-7}, false, "Negative singleton."),
      reverse_case("pure_reverse_big_signed", {@big, -7, -@big, -7, 0},
        {0, -7, -@big, -7, @big}, false,
        "Arbitrary-size signed integers, repeated values and zero.")
    ]

    measured = for n <- [128, 512, 2048] do
      xs = List.to_tuple(for i <- 1..n, do: 3 * i - n)
      expected = List.to_tuple(for j <- 1..n, do: 3 * (n - j + 1) - n)
      reverse_case("pure_reverse_append_right_#{n}", xs, expected, true,
        "Arithmetic-sequence reverse oracle; tuple conversion, one native reverse and list-to-tuple all inside invocation.")
    end

    golden ++ measured
  end
end
