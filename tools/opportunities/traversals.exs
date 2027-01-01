defmodule Opportunity.Traversals do
  @moduledoc false

  @item :"RankedItems.Item.Item"
  @reserve :"InventoryPolicy.Command.Reserve"
  @release :"InventoryPolicy.Command.Release"
  @ship :"InventoryPolicy.Command.Ship"
  @huge 1_267_650_600_228_229_401_496_703_205_376

  # All data/expectations are prepared here, outside either timed closure.
  # Native cursor initialization, accumulation, reversal and tuple materialization
  # remain inside candidate calls. No generated calls supply expected values.
  def cases do
    eligibility_cases() ++ schedule_cases() ++ decode_cases() ++ builder_cases()
  end

  defp eligibility_cases do
    boundaries = [
      eligible_case("empty", {}, 0, 0, {}, false, "Empty score sequence."),
      eligible_case("singleton_keep", {7}, 7, 3, {{@item, 3, 7}}, false,
        "Threshold equality retains an item with its original index."),
      eligible_case("singleton_reject", {-1}, 0, 0, {}, false,
        "Negative score below threshold is rejected."),
      eligible_case("negative_threshold", {-9, -3, -5, -2}, -4, 11,
        {{@item, 12, -3}, {@item, 14, -2}}, false,
        "Rejected positions still advance the natural-number start cursor."),
      eligible_case("large_integer", {@huge, -@huge, @huge + 1}, @huge, @huge,
        {{@item, @huge, @huge}, {@item, @huge + 2, @huge + 1}}, false,
        "Arbitrary-precision natural indices and signed scores."),
      eligible_case("all_rejected", {-3, -2, -1}, 0, 9, {}, false,
        "No accumulator elements, but every input position is visited.")
    ]

    measured =
      for size <- [128, 512, 2048] do
        # Four known qualifying residues per eight-element block. The expected
        # sequence is assembled directly by blocks, independently of filtering.
        pattern = {-5, 12, 3, 12, -1, 8, 0, 15}
        scores = for index <- 0..(size - 1), do: elem(pattern, rem(index, 8))

        expected =
          for block <- 0..(div(size, 8) - 1),
              {offset, score} <- [{1, 12}, {3, 12}, {5, 8}, {7, 15}] do
            {@item, 7 + block * 8 + offset, score}
          end

        eligible_case("mixed_#{size}", List.to_tuple(scores), 8, 7,
          List.to_tuple(expected), true,
          "Public Eligible helper; half retained, original positions preserved; no size precondition.")
      end

    boundaries ++ measured
  end

  defp eligible_case(name, scores, threshold, start, expected, measure, note) do
    %{
      id: "traversals_eligible_#{name}",
      family: "stateful_sequence_cursor",
      size: tuple_size(scores),
      measure: measure,
      baseline: fn -> DafnyElixir.M_RankedEligibility.df_Eligible(scores, threshold, start) end,
      candidate: fn -> eligible(scores, threshold, start) end,
      expected: expected,
      note: note
    }
  end

  defp schedule_cases do
    boundaries = [
      schedule_case("empty", {}, 0, 0, {}, false, "Empty delays."),
      schedule_case("empty_after_deadline", {}, 5, 4, {}, false,
        "No input is accessed when already past deadline."),
      schedule_case("singleton_exact", {3}, 2, 5, {5}, false,
        "Timestamp exactly equal to deadline is included."),
      schedule_case("singleton_overflow", {4}, 2, 5, {}, false,
        "First timestamp would exceed deadline."),
      schedule_case("elapsed_after_deadline", {0, 1}, 5, 4, {}, false,
        "Existing elapsed time is already invalid; zero delay cannot restore validity."),
      schedule_case("zero_delays", {0, 0, 1, 0}, 0, 0, {0, 0}, false,
        "Zero delays keep equal timestamps; stop at first overflow without examining its suffix."),
      schedule_case("stop_is_not_filter", {1, 9, 0, 0}, 0, 1, {1}, false,
        "An over-deadline delay terminates traversal rather than being skipped."),
      schedule_case("large_integer", {@huge, 0, @huge}, @huge, 2 * @huge,
        {2 * @huge, 2 * @huge}, false,
        "Arbitrary-precision cumulative addition with exact inclusive cutoff.")
    ]

    measured =
      for size <- [128, 512, 2048], mode <- [:all_fit, :half_fit] do
        delays = for index <- 0..(size - 1), do: rem(index, 4) + 1
        accepted = if mode == :all_fit, do: size, else: div(size, 2)
        deadline = 5 + div(accepted, 4) * 10

        # Sum of each complete [1,2,3,4] block is ten; a partial
        # block of length r has sum r*(r+1)/2.
        expected =
          for length <- 1..accepted do
            remainder = rem(length, 4)
            5 + div(length, 4) * 10 + div(remainder * (remainder + 1), 2)
          end

        schedule_case("#{mode}_#{size}", List.to_tuple(delays), 5, deadline,
          List.to_tuple(expected), true,
          "Public Schedule helper, not capped Backoff/whole retry pipeline; #{accepted} of #{size} delays accepted.")
      end

    boundaries ++ measured
  end

  defp schedule_case(name, delays, elapsed, deadline, expected, measure, note) do
    %{
      id: "traversals_schedule_#{name}",
      family: "stateful_sequence_cursor",
      size: tuple_size(delays),
      measure: measure,
      baseline: fn -> DafnyElixir.M_RetryDeadline.df_Schedule(delays, elapsed, deadline) end,
      candidate: fn -> schedule(delays, elapsed, deadline) end,
      expected: expected,
      note: note
    }
  end

  defp decode_cases do
    boundaries = [
      decode_case("empty", {}, {}, {}, false, "Equal empty sequences."),
      decode_case("reserve_zero", {0}, {0}, {{@reserve, 0}}, false,
        "Reserve constructor with zero natural quantity."),
      decode_case("release", {1}, {7}, {{@release, 7}}, false,
        "Release constructor tag and payload."),
      decode_case("ship", {2}, {5}, {{@ship, 5}}, false,
        "Ship constructor tag and payload."),
      decode_case("large_integer", {2, 0, 1}, {@huge, @huge + 1, 0},
        {{@ship, @huge}, {@reserve, @huge + 1}, {@release, 0}}, false,
        "All three constructors, arbitrary-precision natural quantities and original order.")
    ]

    measured =
      for size <- [128, 512, 2048] do
        codes = for index <- 0..(size - 1), do: rem(index, 3)
        quantities = for index <- 0..(size - 1), do: index * index + 1
        tags = {@reserve, @release, @ship}

        expected =
          for index <- 0..(size - 1) do
            {elem(tags, rem(index, 3)), index * index + 1}
          end

        decode_case("cyclic_#{size}", List.to_tuple(codes), List.to_tuple(quantities),
          List.to_tuple(expected), true,
          "Equal-length public Decode inputs; codes cycle through 0,1,2; quantities are natural.")
      end

    boundaries ++ measured
  end

  defp decode_case(name, codes, quantities, expected, measure, note) do
    %{
      id: "traversals_decode_#{name}",
      family: "lockstep_sequence_cursor",
      size: tuple_size(codes),
      measure: measure,
      baseline: fn -> DafnyElixir.M_InventoryCommands.df_Decode(codes, quantities) end,
      candidate: fn -> decode(codes, quantities) end,
      expected: expected,
      note: note
    }
  end

  defp builder_cases do
    zeros =
      for workers <- [0, 1, 4, 8, 16, 128, 512, 2048] do
        scope =
          if workers in 1..16 do
            "Public Zeros helper at a worker count permitted by Measure (1..16); not a full Measure benchmark."
          else
            "Broad public Zeros helper only; worker count is outside Measure's 1..16 domain; no full-pipeline claim."
          end

        %{
          id: "traversals_zeros_#{workers}",
          family: "counted_sequence_builder",
          size: workers,
          measure: workers > 1,
          baseline: fn -> DafnyElixir.M_RoundRobinLoads.df_Zeros(workers) end,
          candidate: fn -> :erlang.make_tuple(workers, 0) end,
          expected: List.to_tuple(List.duplicate(0, workers)),
          note: scope
        }
      end

    backoff_boundaries = [
      backoff_case("empty", 3, 10, 0, {}, false, "Count zero."),
      backoff_case("singleton", 3, 10, 1, {3}, false, "Single uncapped delay."),
      backoff_case("equality", 10, 10, 1, {10}, false, "Base equal to cap."),
      backoff_case("already_capped", 20, 10, 4, {10, 10, 10, 10}, false,
        "Base already exceeds cap; uncapped base still doubles."),
      backoff_case("cap_transition", 3, 10, 5, {3, 6, 10, 10, 10}, false,
        "Cap applies independently to every doubled base."),
      backoff_case("zero_base", 0, 100, 32, List.to_tuple(List.duplicate(0, 32)), false,
        "Zero base remains zero at the maximum valid count."),
      backoff_case("zero_cap", 5, 0, 32, List.to_tuple(List.duplicate(0, 32)), false,
        "Zero cap at the maximum valid count."),
      backoff_case("large_integer", @huge, 5 * @huge, 5,
        {@huge, 2 * @huge, 4 * @huge, 5 * @huge, 5 * @huge}, false,
        "Arbitrary-precision doubling and saturation.")
    ]

    backoff_measured =
      for count <- [8, 16, 32], mode <- [:uncapped, :capped] do
        cap = if mode == :uncapped, do: 1_000_000_000_000, else: 25

        # Closed form is min(base * 2^index, cap), not a call to either
        # implementation or a reused recurrence from the candidate.
        expected =
          for index <- 0..(count - 1) do
            min(3 * Integer.pow(2, index), cap)
          end

        backoff_case("#{mode}_#{count}", 3, cap, count, List.to_tuple(expected), true,
          "Actual Generate domain count<=32, #{mode}; bounded helper, no large-N extrapolation.")
      end

    zeros ++ backoff_boundaries ++ backoff_measured
  end

  defp backoff_case(name, base, cap, count, expected, measure, note) do
    %{
      id: "traversals_backoff_#{name}",
      family: "counted_sequence_builder",
      size: count,
      measure: measure,
      baseline: fn -> DafnyElixir.M_RetryBackoff.df_Generate(base, cap, count) end,
      candidate: fn -> backoff(base, cap, count, []) end,
      expected: expected,
      note: note
    }
  end

  # Native prototypes retain the tuple public ABI. Cursor/length preparation
  # occurs only after the candidate closure starts; no suffix copies or caches.
  defp eligible(scores, threshold, start) do
    eligible_cursor(scores, 0, tuple_size(scores), threshold, start, [])
  end

  defp eligible_cursor(_scores, length, length, _threshold, _start, reversed) do
    finish(reversed)
  end

  defp eligible_cursor(scores, index, length, threshold, start, reversed) do
    score = elem(scores, index)
    next = if score >= threshold, do: [{@item, start, score} | reversed], else: reversed
    eligible_cursor(scores, index + 1, length, threshold, start + 1, next)
  end

  defp schedule(delays, elapsed, deadline) do
    schedule_cursor(delays, 0, tuple_size(delays), elapsed, deadline, [])
  end

  defp schedule_cursor(_delays, length, length, _elapsed, _deadline, reversed) do
    finish(reversed)
  end

  defp schedule_cursor(_delays, _index, _length, elapsed, deadline, reversed)
       when elapsed > deadline do
    finish(reversed)
  end

  defp schedule_cursor(delays, index, length, elapsed, deadline, reversed) do
    timestamp = elapsed + elem(delays, index)

    if timestamp > deadline do
      finish(reversed)
    else
      schedule_cursor(delays, index + 1, length, timestamp, deadline, [timestamp | reversed])
    end
  end

  defp decode(codes, quantities) do
    decode_cursor(codes, quantities, 0, tuple_size(codes), [])
  end

  defp decode_cursor(_codes, _quantities, length, length, reversed) do
    finish(reversed)
  end

  defp decode_cursor(codes, quantities, index, length, reversed) do
    tag = case elem(codes, index) do
      0 -> @reserve
      1 -> @release
      2 -> @ship
    end

    command = {tag, elem(quantities, index)}
    decode_cursor(codes, quantities, index + 1, length, [command | reversed])
  end

  defp backoff(_base, _cap, 0, reversed), do: finish(reversed)

  defp backoff(base, cap, count, reversed) do
    delay = if base < cap, do: base, else: cap
    backoff(base * 2, cap, count - 1, [delay | reversed])
  end

  defp finish(reversed), do: reversed |> Enum.reverse() |> List.to_tuple()
end
