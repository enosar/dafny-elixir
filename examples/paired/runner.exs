# Run from any paired Mix project: mix run --no-compile ../../runner.exs
# JSON transport is shared; every domain decision lives in the selected project.
IO.stream(:stdio, :line)
|> Enum.each(fn line ->
  %{"id" => id, "input" => input} = JSON.decode!(line)
  IO.puts(JSON.encode!(%{"id" => id, "value" => Sample.evaluate(input)}))
end)
