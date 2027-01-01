defmodule FilterNative do
  def predicate(value) do
    record(:extern_predicate, value)
    if Process.get(:filter_extern_failure) === {:predicate, value}, do: raise(ArgumentError, "extern-predicate-stop")
    value >= 0
  end

  def head(value) do
    record(:extern_head, value)
    if Process.get(:filter_extern_failure) === {:head, value}, do: raise(ArgumentError, "extern-head-stop")
    value * 3 - 2
  end

  defp record(tag, value) do
    Process.put(:filter_events, [{tag, value} | Process.get(:filter_events, [])])
  end
end
