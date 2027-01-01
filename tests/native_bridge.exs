# Only fixture-known atoms are accepted. No input is turned into a new atom.
defmodule NativeBridge do
  @tags MapSet.new([
          :"Matrix.Tree.Leaf",
          :"Matrix.Tree.Branch",
          :"Matrix.Box.Box",
          :"Matrix.Evidence.Evidence",
          :"CheckpointResume.Safety.SafeContinue",
          :"CheckpointResume.Safety.Idempotent",
          :"CheckpointResume.Safety.Ambiguous",
          :"CheckpointResume.Phase.Prepared",
          :"CheckpointResume.Phase.ProviderRecorded",
          :"CheckpointResume.Projection.Committed",
          :"CheckpointResume.Projection.Resumed",
          :"CheckpointResume.Projection.Missing",
          :"CheckpointResume.Projection.Mismatch",
          :"CheckpointResume.Identity.Identity",
          :"CheckpointResume.Request.Request",
          :"CheckpointResume.Record.Record",
          :"CheckpointResume.Claim.Claim",
          :"CheckpointResume.Optional.Absent",
          :"CheckpointResume.Optional.Present",
          :"CheckpointResume.Input.Input",
          :"CheckpointResume.State.State",
          :"CheckpointResume.Reason.ClaimMissing",
          :"CheckpointResume.Reason.StaleOwner",
          :"CheckpointResume.Reason.StaleGeneration",
          :"CheckpointResume.Reason.CheckpointMissing",
          :"CheckpointResume.Reason.CheckpointMismatch",
          :"CheckpointResume.Reason.ClaimMismatch",
          :"CheckpointResume.Reason.StaleCursor",
          :"CheckpointResume.Reason.SafetyMismatch",
          :"CheckpointResume.Reason.ClaimExpired",
          :"CheckpointResume.Reason.PostLockExpired",
          :"CheckpointResume.Reason.AlreadyResumed",
          :"CheckpointResume.Outcome.Accepted",
          :"CheckpointResume.Outcome.Rejected",
          :"CheckpointResume.Outcome.OutOfScope",
          :"CheckpointResume.Result.Result"
        ])

  def decode(%{"tag" => name, "fields" => fields}) do
    tag = String.to_existing_atom(name)
    true = MapSet.member?(@tags, tag)
    List.to_tuple([tag | Enum.map(fields, &decode/1)])
  end

  def decode(%{"seq" => values}), do: values |> Enum.map(&decode/1) |> List.to_tuple()
  def decode(value) when is_integer(value) or is_boolean(value), do: value

  def encode(value) when is_integer(value) or is_boolean(value), do: value

  def encode(value) when is_tuple(value) do
    items = Tuple.to_list(value)

    case items do
      [tag | fields] when is_atom(tag) and tag != true and tag != false ->
        true = MapSet.member?(@tags, tag)
        %{"tag" => Atom.to_string(tag), "fields" => Enum.map(fields, &encode/1)}

      _ ->
        %{"seq" => Enum.map(items, &encode/1)}
    end
  end

  def invoke(%{"kind" => "runtime", "function" => name, "args" => args}) do
    try do
      result =
        apply(DafnyElixir.Runtime, String.to_existing_atom(name), Enum.map(args, &decode/1))

      %{"value" => encode(result)}
    rescue
      exception -> %{"error" => true, "class" => inspect(exception.__struct__)}
    end
  end

  def invoke(%{"kind" => "checkpoint", "args" => [state, input]}) do
    state = decode(state)
    input = decode(input)
    module = String.to_existing_atom("Elixir.DafnyElixir.M_CheckpointResume")
    function = String.to_existing_atom("df_Decide")
    first = apply(module, function, [state, input])
    second = apply(module, function, [elem(first, 1), input])
    %{"steps" => [encode(first), encode(second)]}
  end

  def invoke(%{"module" => path, "function" => name, "args" => args}) do
    module =
      if path == "$default",
        do: "Elixir.DafnyElixir.Default",
        else:
          "Elixir.DafnyElixir." <>
            (path |> String.split(".") |> Enum.map_join(".", &("M_" <> &1)))

    value =
      apply(
        String.to_existing_atom(module),
        String.to_existing_atom("df_" <> name),
        Enum.map(args, &decode/1)
      )

    %{"value" => encode(value)}
  end

  def main do
    Enum.each(System.argv(), &Code.require_file/1)

    IO.stream(:stdio, :line)
    |> Enum.each(fn line ->
      request = JSON.decode!(line)
      receipt = request |> invoke() |> Map.put("id", Map.fetch!(request, "id"))
      IO.puts(JSON.encode!(receipt))
    end)
  end
end

NativeBridge.main()
