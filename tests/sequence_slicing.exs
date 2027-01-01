defmodule SequenceSlicingChecks do
  alias DafnyElixir.M_SliceKernels, as: K
  alias DafnyElixir.Runtime, as: R

  @slice_error "Dafny sequence slice must satisfy 0 <= lo <= hi <= length"

  def equal(actual, expected, label) do
    unless actual === expected do
      raise "#{label}: expected #{inspect(expected)}, got #{inspect(actual)}"
    end

    Process.put(:slice_checks, Process.get(:slice_checks, 0) + 1)
  end

  def raises(fun, message) do
    try do
      fun.()
      raise "expected ArgumentError: #{message}"
    rescue
      error in ArgumentError -> equal(Exception.message(error), message, "exception message")
    end
  end

  def runners, do: [&R.seq_slice/3, &K.df_Window/3]

  def lists(0), do: [[]]
  def lists(size), do: for(head <- [-1, 0, true], tail <- lists(size - 1), do: [head | tail])

  def window(values, first, limit) do
    input = List.to_tuple(values)
    expected = values |> Enum.slice(first, limit - first) |> List.to_tuple()

    for run <- runners() do
      equal(run.(input, first, limit), expected, "window #{first}..#{limit}/#{length(values)}")
    end

    if limit == length(values) do
      equal(K.df_Tail(input, first), expected, "implicit upper bound")
    end

    Process.put(:slice_windows, Process.get(:slice_windows, 0) + 1)
  end

  def exhaustive_small do
    for size <- 0..5, values <- lists(size), first <- 0..size, limit <- first..size do
      window(values, first, limit)
    end
  end

  def shape_boundaries do
    # Both sides of the length/coverage cutovers, prefixes, suffixes and interiors.
    for size <- [63, 64, 65, 66, 127, 128, 129, 130, 255, 256, 257, 1024] do
      values = Enum.map(0..(size - 1), fn index -> if rem(index, 3) == 0, do: true, else: index end)

      for count <- Enum.uniq([0, 1, 2, 31, 63, 64, 65, div(size, 2), div(size, 2) + 1, size - 1, size]),
          count <= size,
          first <- Enum.uniq([0, div(size - count, 2), size - count]) do
        window(values, first, first + count)
      end
    end

    # Narrow windows in a large tuple must retain the same checked semantics.
    values = Enum.to_list(0..99_999)

    for {first, limit} <- [{0, 0}, {100_000, 100_000}, {0, 1}, {50_000, 50_001},
                           {99_999, 100_000}, {49_968, 50_032}, {99_936, 100_000},
                           {0, 100_000}] do
      window(values, first, limit)
    end
  end

  def invalid_boundaries do
    for size <- 0..5 do
      input = List.to_tuple(List.duplicate(:element, size))

      for first <- -2..(size + 2), limit <- -2..(size + 2),
          not (0 <= first and first <= limit and limit <= size), run <- runners() do
        raises(fn -> run.(input, first, limit) end, @slice_error)
      end

      huge = Integer.pow(10, 100)

      for invalid <- [nil, false, true, 0.0, 1.0, -1.0, [], [0], {}, {0}, %{index: 0},
                      "0", fn -> 0 end, huge, -huge], run <- runners() do
        raises(fn -> run.(input, invalid, size) end, @slice_error)
        raises(fn -> run.(input, 0, invalid) end, @slice_error)
      end
    end

    for invalid <- [nil, false, true, 0, 1.0, [], [1], "", "tuple", %{value: 1}, fn -> {} end],
        {first, limit} <- [{0, 0}, {0, 1}, {-1, 0}], run <- runners() do
      raises(fn -> run.(invalid, first, limit) end, @slice_error)
    end
  end

  def nested_and_functions do
    huge = Integer.pow(10, 100)
    captured = {huge, false, {true, {}}}
    closure = fn value -> {captured, value} end
    forbidden = fn _ -> raise ArgumentError, "deferred-slice-error" end
    values = [{}, {{true, 1}, {false, 1.0}}, captured, closure, forbidden, {closure, {forbidden}}]

    for first <- 0..length(values), limit <- first..length(values) do
      window(values, first, limit)
    end

    repeated = Enum.map(0..256, &Enum.at(values, rem(&1, length(values))))
    for {first, limit} <- [{0, 256}, {1, 257}, {64, 200}, {100, 101}, {256, 257}] do
      window(repeated, first, limit)
    end

    functions =
      for index <- 0..159 do
        fn value ->
          Process.put(:slice_events, [{index, value} | Process.get(:slice_events, [])])
          if index == 100, do: raise(ArgumentError, "deferred-slice-error")
          {index, value, captured}
        end
      end
      |> List.to_tuple()

    for run <- runners(), {first, limit} <- [{64, 128}, {1, 160}, {0, 160}, {100, 101}] do
      Process.put(:slice_events, [])
      result = run.(functions, first, limit)
      equal(Process.get(:slice_events), [], "slicing never invokes function values")
      equal(elem(result, 100 - first), elem(functions, 100), "function value retained")
      raises(fn -> elem(result, 100 - first).(7) end, "deferred-slice-error")
      equal(Process.get(:slice_events), [{100, 7}], "deferred exception and callback order")
    end

    for run <- runners() do
      Process.put(:slice_events, [])
      result = run.(functions, 1, 160)
      equal(elem(result, 1).(9), {2, 9, captured}, "closure captures survive slicing")
      equal(elem(result, 0).(8), {1, 8, captured}, "caller chooses invocation order")
      equal(Process.get(:slice_events), [{1, 8}, {2, 9}], "no reordered or duplicated callbacks")
      equal(run.(functions, 80, 80), {}, "empty slice of function values")
    end
  end

  def run do
    exhaustive_small()
    shape_boundaries()
    invalid_boundaries()
    nested_and_functions()
    IO.puts(JSON.encode!(%{status: "sequence-slicing-ok", checks: Process.get(:slice_checks),
                           windows: Process.get(:slice_windows)}))
  end
end

SequenceSlicingChecks.run()
