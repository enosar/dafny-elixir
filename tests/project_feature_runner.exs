[path] = System.argv()

requests =
  path
  |> File.stream!()
  |> Enum.map(fn line ->
    case JSON.decode!(line) do
      %{"id" => id, "input" => input} = request
      when is_binary(id) and map_size(request) == 2 ->
        {id, input}

      invalid ->
        raise ArgumentError, "expected a JSON object with only id and input: #{inspect(invalid)}"
    end
  end)

requests
|> ProjectFeatureStress.run()
|> Enum.each(fn receipt -> IO.puts(JSON.encode!(receipt)) end)
