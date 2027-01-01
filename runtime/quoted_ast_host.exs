# Trusted compiler input only. This short-lived VM may intern compiler-selected atoms and
# execute macros/native code. It is not a sandbox and is never shipped as runtime code.
defmodule DafnyElixir.QuotedAstHost do
  def main(args) do
    try do
      mode =
        case args do
          [] -> "render"
          [mode] when mode in ["render", "compile"] -> mode
          _ -> raise ArgumentError, "usage: quoted_ast_host.exs [render|compile]"
        end

      envelope = IO.binread(:stdio, :eof) |> decode_json!()
      exact_keys!(envelope, ["ast"], ["runtime_source"])
      ast = decode_term!(Map.fetch!(envelope, "ast"))

      runtime =
        case Map.fetch(envelope, "runtime_source") do
          :error -> ""
          {:ok, source} when is_binary(source) -> source
          _ -> raise ArgumentError, "runtime_source must be a UTF-8 string"
        end

      # Only the handwritten runtime is parsed. Generated algorithms arrive as native terms.
      program =
        if runtime == "" do
          ast
        else
          runtime_ast = Code.string_to_quoted!(runtime, file: "dafny_elixir_runtime.ex")
          {:__block__, [], [runtime_ast, ast]}
        end

      case Macro.validate(program) do
        :ok ->
          :ok

        {:error, term} ->
          raise ArgumentError, "invalid quoted AST term: #{inspect(term, limit: 20)}"
      end

      case mode do
        "render" ->
          source = program |> Code.quoted_to_algebra() |> Inspect.Algebra.format(98)
          IO.binwrite(:stdio, [source, "\n"])

        "compile" ->
          # Top-level probes/macros are real code. Route their ordinary IO to stderr so
          # stdout remains a single JSON value, without hiding compiler warnings.
          original_leader = Process.group_leader()

          modules =
            try do
              Process.group_leader(self(), Process.whereis(:standard_error))
              Code.compile_quoted(program, "quoted_ast_input.ex")
            after
              Process.group_leader(self(), original_leader)
            end

          names = Enum.map(modules, fn {name, _beam} -> Atom.to_string(name) end)
          IO.binwrite(:stdio, [:json.encode(names), "\n"])
      end
    rescue
      error ->
        IO.puts(:stderr, "quoted AST host: " <> Exception.format(:error, error, __STACKTRACE__))
        System.halt(1)
    catch
      kind, value ->
        IO.puts(:stderr, "quoted AST host: " <> Exception.format(kind, value, __STACKTRACE__))
        System.halt(1)
    end
  end

  defp decode_json!(input) when is_binary(input) do
    # Custom object accumulation rejects duplicate keys instead of silently accepting
    # whichever schema tag or payload happened to appear last.
    decoders = %{
      object_start: fn _ -> %{} end,
      object_push: fn key, value, object ->
        if Map.has_key?(object, key),
          do: raise(ArgumentError, "duplicate JSON key: #{inspect(key)}")

        Map.put(object, key, value)
      end,
      object_finish: fn object, outer -> {object, outer} end
    }

    case :json.decode(input, nil, decoders) do
      {value, _, ""} -> value
      _ -> raise ArgumentError, "unexpected data after JSON envelope"
    end
  end

  defp decode_json!(_), do: raise(ArgumentError, "expected a JSON envelope on stdin")

  defp exact_keys!(object, required, optional \\ []) do
    unless is_map(object), do: raise(ArgumentError, "expected a tagged JSON object")
    keys = Map.keys(object)

    unless Enum.all?(required, &Map.has_key?(object, &1)) and
             Enum.all?(keys, &(&1 in required or &1 in optional)) do
      raise ArgumentError,
            "invalid object keys: #{inspect(keys)}; required #{inspect(required)}, optional #{inspect(optional)}"
    end
  end

  defp decode_term!(%{"type" => type} = object)
       when type in ["atom", "integer", "float", "binary"] do
    exact_keys!(object, ["type", "value"])
    value = Map.fetch!(object, "value")
    unless is_binary(value), do: raise(ArgumentError, "#{type} value must be a string")

    case type do
      "atom" ->
        # Compiler-only, VM-local interning. No corresponding operation exists in the
        # generated library's handling of runtime strings.
        String.to_atom(value)

      "integer" ->
        unless Regex.match?(~r/\A-?(?:0|[1-9][0-9]*)\z/, value),
          do: raise(ArgumentError, "invalid integer payload")

        String.to_integer(value)

      "float" ->
        unless Regex.match?(~r/\A-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?\z/, value),
          do: raise(ArgumentError, "invalid finite float payload")

        case Float.parse(value) do
          {number, ""} -> number
          _ -> raise ArgumentError, "invalid finite float payload"
        end

      "binary" ->
        case Base.decode64(value) do
          {:ok, bytes} ->
            unless Base.encode64(bytes) == value,
              do: raise(ArgumentError, "noncanonical base64 payload")

            bytes

          :error ->
            raise ArgumentError, "invalid base64 payload"
        end
    end
  end

  defp decode_term!(%{"type" => type} = object) when type in ["list", "tuple"] do
    exact_keys!(object, ["type", "items"])
    items = Map.fetch!(object, "items")
    unless is_list(items), do: raise(ArgumentError, "#{type} items must be an array")
    terms = Enum.map(items, &decode_term!/1)
    if type == "tuple", do: List.to_tuple(terms), else: terms
  end

  defp decode_term!(_), do: raise(ArgumentError, "unknown or malformed tagged AST term")
end

DafnyElixir.QuotedAstHost.main(System.argv())
