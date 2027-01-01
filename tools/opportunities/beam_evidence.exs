defmodule Opportunity.BeamEvidence do
  @moduledoc false

  def inspect_targets(targets) do
    Enum.map(targets, fn target ->
      module = String.to_atom("Elixir." <> String.trim_leading(target.module, "Elixir."))
      {:module, ^module} = Code.ensure_loaded(module)
      {:beam_file, ^module, _exports, _attributes, _compile_info, functions} =
        :beam_disasm.file(:code.which(module))
      name = String.to_atom(target.function)
      entry = Enum.find(functions, fn {:function, function, arity, _label, _body} ->
        function == name and arity == target.arity
      end)
      case entry do
        {:function, ^name, arity, _entry, instructions} ->
          reachable = walk(same_module_targets(instructions, module), module, functions,
            MapSet.new([{name, arity}]), [])
          summarize(module, name, arity, instructions)
          |> Map.merge(%{label: target.label, present: true, reachable_same_module: reachable})
        nil ->
          %{label: target.label, module: Atom.to_string(module), function: target.function,
            arity: target.arity, present: false,
            note: "No function entry in compiled BEAM; inspect source/inline settings before interpreting this as elimination."}
      end
    end)
  end

  defp opcode(instruction) when is_tuple(instruction), do: elem(instruction, 0)
  defp opcode(instruction) when is_atom(instruction), do: instruction

  defp summarize(module, name, arity, instructions) do
    opcodes = Enum.frequencies_by(instructions, &opcode/1)
    tests = instructions |> Enum.filter(&(is_tuple(&1) and elem(&1, 0) == :test))
      |> Enum.frequencies_by(&elem(&1, 1))
    calls = Enum.filter(instructions, &String.starts_with?(Atom.to_string(opcode(&1)), "call"))
    closures = for {:make_fun3, function, _index, _uniq, _register, {:list, captures}} <- instructions,
      do: %{target: inspect(function), captured_registers: length(captures)}
    %{module: Atom.to_string(module), function: Atom.to_string(name), arity: arity,
      opcode_counts: opcodes, guard_tests: tests,
      calls: Enum.map(calls, &inspect(&1, limit: :infinity)), closures: closures,
      tuple_allocations: Map.get(opcodes, :put_tuple2, 0),
      instructions: Enum.map(instructions, &inspect(&1, limit: :infinity, printable_limit: :infinity))}
  end

  defp same_module_targets(instructions, module) do
    Enum.flat_map(instructions, fn
      {kind, _, {^module, name, arity}} when kind in [:call, :call_only] -> [{name, arity}]
      {:call_last, _, {^module, name, arity}, _} -> [{name, arity}]
      {kind, _, {:extfunc, ^module, name, arity}} when kind in [:call_ext, :call_ext_only] -> [{name, arity}]
      {:call_ext_last, _, {:extfunc, ^module, name, arity}, _} -> [{name, arity}]
      {:make_fun3, {^module, name, arity}, _, _, _, _} -> [{name, arity}]
      _ -> []
    end)
  end

  defp walk([], _module, _functions, _seen, entries), do: Enum.reverse(entries)
  defp walk([{name, arity} = key | rest], module, functions, seen, entries) do
    if MapSet.member?(seen, key) do
      walk(rest, module, functions, seen, entries)
    else
      case Enum.find(functions, fn {:function, candidate, count, _, _} ->
        candidate == name and count == arity
      end) do
        {:function, ^name, ^arity, _, instructions} ->
          children = same_module_targets(instructions, module)
          walk(children ++ rest, module, functions, MapSet.put(seen, key),
            [summarize(module, name, arity, instructions) | entries])
        nil ->
          raise "static same-module BEAM callee not found: #{inspect({module, name, arity})}"
      end
    end
  end

  def hot_code_observation(versions) do
    module = Opportunity.HotCodeProbe
    first = versions["v1"]
    second = versions["v2"]
    {:module, ^module} = :code.load_binary(module, String.to_charlist(first), File.read!(first))
    remote = apply(module, :capture_remote, [])
    local = apply(module, :capture_local, [])
    before = {remote.(10), local.(10)}
    {:module, ^module} = :code.load_binary(module, String.to_charlist(second), File.read!(second))
    after_load = {remote.(10), local.(10)}
    unless before === {11, 11} and after_load === {12, 11},
      do: raise("unexpected local/remote hot-code observation: #{inspect({before, after_load})}")
    %{id: "local_vs_remote_hot_code", equivalent: false,
      before: Tuple.to_list(before), after: Tuple.to_list(after_load),
      note: "A retained remote-call closure observes the new callee; a retained local-call closure keeps old code. Unconditional remote-to-local rewriting changes this behavior."}
  end
end
